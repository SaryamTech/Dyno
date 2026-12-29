import DynoCore
import Foundation
import JavaScriptCore

/// What an extension stores: small values in one private file per extension.
final class ExtensionStorage {
    static func folder(_ name: String) -> URL { DynoFolders.support.appendingPathComponent("Extensions/\(name)", isDirectory: true) }
    private let file: URL
    private(set) var values: [String: Any]
    init(_ name: String) {
        file = Self.folder(name).appendingPathComponent("storage.json")
        values = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }
    func set(_ key: String, _ value: Any?) throws {
        var next = values
        next[key] = value
        let data = try JSONSerialization.data(withJSONObject: next)
        guard data.count < 5_000_000 else { throw DynoError("The extension’s storage is full (5 MB).") }
        values = next
        try DynoFolders.writePrivate(data, to: file)
    }
    func clear(where matches: (String) -> Bool) throws {
        values = values.filter { !matches($0.key) }
        try DynoFolders.writePrivate(JSONSerialization.data(withJSONObject: values), to: file)
    }
}

/// Runs one command of an extension in its own JavaScript context on its own queue, so it can never hold up the app.
final class ExtensionRunner: @unchecked Sendable {
    typealias Reply = @Sendable (Result<Any?, Error>) -> Void
    /// Calls that need the app: pages, messages, clipboard and so on. Delivered on the main thread.
    var ask: @MainActor (_ name: String, _ arguments: [String: Any], _ reply: @escaping Reply) -> Void = { _, _, _ in }
    /// The command has ended: nil when it finished, or what went wrong.
    var ended: @MainActor (String?) -> Void = { _ in }

    private let package: ExtensionPackage
    private let queue: DispatchQueue
    private var context: JSContext?
    private var runtime: JSValue?
    private var storage: ExtensionStorage
    private var timers: [Int: DispatchSourceTimer] = [:]
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration)
    }()
    /// One run of JavaScript may take this long before it is stopped.
    private let timeLimit: Double

    init(package: ExtensionPackage, timeLimit: Double = 10) {
        self.package = package
        self.timeLimit = timeLimit
        queue = DispatchQueue(label: "extension.\(package.manifest.name)", qos: .userInitiated)
        storage = ExtensionStorage(package.manifest.name)
    }

    static func runtimeSource() throws -> String {
        #if DYNO_RELEASE
        let folder = Bundle.main.resourceURL
        #else
        let folder = ProcessInfo.processInfo.environment["DYNO_RESOURCES"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? Bundle.main.resourceURL
        #endif
        guard let file = folder?.appendingPathComponent("extension-runtime.js"), let source = try? String(contentsOf: file, encoding: .utf8) else { throw DynoError("Dyno’s extension runtime is missing from the app.") }
        return source
    }

    func start(_ command: ExtensionManifest.Command, settings: [String: Any], arguments: [String: String], appearance: String) {
        queue.async { [self] in
            do {
                guard let file = package.code(for: command.name) else { throw DynoError("The built code of “\(command.title)” is missing.") }
                guard let context = JSContext(virtualMachine: JSVirtualMachine()) else { throw DynoError("JavaScript could not be started.") }
                self.context = context
                limitTime(context)
                let environment: [String: Any] = ["extension": package.manifest.name, "command": command.name, "mode": command.showsPage ? "view" : "no-view", "appearance": appearance, "preferences": settings]
                let factory = context.evaluateScript(try Self.runtimeSource(), withSourceURL: URL(string: "dyno-runtime.js"))
                runtime = factory?.call(withArguments: [context.globalObject as Any, bridge(context), environment])
                if let problem = context.exception?.toString() { throw DynoError(problem) }
                let launch: [String: Any] = ["arguments": arguments, "launchType": "userInitiated"]
                let done: @convention(block) () -> Void = { [weak self] in if !command.showsPage { self?.end(nil) } }
                let failed: @convention(block) (JSValue) -> Void = { [weak self] in self?.end($0.forProperty("message")?.toString() ?? $0.toString()) }
                let started = runtime?.invokeMethod("start", withArguments: [file, launch])
                if context.exception != nil { checkForTimeout(); return }
                started?.invokeMethod("then", withArguments: [unsafeBitCast(done, to: AnyObject.self), unsafeBitCast(failed, to: AnyObject.self)])
                checkForTimeout()
            } catch { end(error.localizedDescription) }
        }
    }
    func invoke(root: Int, function: Int, arguments: [Any] = []) {
        guard let data = try? JSONSerialization.data(withJSONObject: arguments) else { return }
        send("invoke", [root, function, String(decoding: data, as: UTF8.self)])
    }
    func popped(root: Int) { send("popped", [root]) }
    func stop() {
        queue.async { [self] in
            runtime?.invokeMethod("stop", withArguments: [])
            timers.values.forEach { $0.cancel() }
            timers = [:]
            session.invalidateAndCancel()
            runtime = nil
            context = nil
        }
    }

    private func send(_ method: String, _ arguments: [Any]) { queue.async { [self] in runtime?.invokeMethod(method, withArguments: arguments); checkForTimeout() } }
    private func end(_ problem: String?) { Task { @MainActor in ended(problem) } }
    private func checkForTimeout() {
        guard let problem = context?.exception?.toString() else { return }
        context?.exception = nil
        end(problem.contains("terminated") ? "The extension was stopped because it did not respond." : problem)
    }
    /// JavaScriptCore has this limit but does not list it in its headers. Without it, an endless loop would keep one core busy.
    private func limitTime(_ context: JSContext) {
        typealias Limit = @convention(c) (JSContextGroupRef?, Double, (@convention(c) (JSContextRef?, UnsafeMutableRawPointer?) -> Bool)?, UnsafeMutableRawPointer?) -> Void
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit") else { return }
        unsafeBitCast(symbol, to: Limit.self)(JSContextGetGroup(context.jsGlobalContextRef), timeLimit, { _, _ in true }, nil)
    }

    // MARK: The bridge

    private func bridge(_ context: JSContext) -> JSValue {
        let native = JSValue(newObjectIn: context)!
        let call: @convention(block) (String, String, Int) -> Void = { [weak self] name, json, id in self?.call(name, Self.object(json), id) }
        let callSync: @convention(block) (String, String) -> String = { [weak self] name, json in
            guard let self else { return "{}" }
            do { return Self.answer(.success(try answerNow(name, Self.object(json)))) } catch { return Self.answer(.failure(error)) }
        }
        let timer: @convention(block) (Int, Double, Bool) -> Void = { [weak self] id, delay, repeats in self?.addTimer(id, delay, repeats) }
        let clearTimer: @convention(block) (Int) -> Void = { [weak self] id in self?.timers.removeValue(forKey: id)?.cancel() }
        let compile: @convention(block) (String, String) -> JSValue? = { source, file in
            JSContext.current()?.evaluateScript("(function (module, exports, require, __dirname, __filename) {" + source + "\n})", withSourceURL: URL(string: file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "extension.js"))
        }
        for (name, block) in [("call", unsafeBitCast(call, to: AnyObject.self)), ("callSync", unsafeBitCast(callSync, to: AnyObject.self)), ("timer", unsafeBitCast(timer, to: AnyObject.self)), ("clearTimer", unsafeBitCast(clearTimer, to: AnyObject.self)), ("compile", unsafeBitCast(compile, to: AnyObject.self))] {
            native.setObject(block, forKeyedSubscript: name as NSString)
        }
        return native
    }
    private static func object(_ json: String) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:] }
    private static func answer(_ result: Result<Any?, Error>) -> String {
        var body: [String: Any] = [:]
        switch result {
        case .success(let value): body["value"] = value ?? NSNull()
        case .failure(let error): body["error"] = error.localizedDescription
        }
        return (try? JSONSerialization.data(withJSONObject: body)).map { String(decoding: $0, as: UTF8.self) } ?? #"{"error":"The answer could not be passed on."}"#
    }
    private func settle(_ id: Int, _ result: Result<Any?, Error>) { if id != 0 { send("settle", [id, Self.answer(result)]) } }

    private func addTimer(_ id: Int, _ delay: Double, _ repeats: Bool) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let wait = DispatchTimeInterval.milliseconds(Int(min(delay, 86_400_000)))
        timer.schedule(deadline: .now() + wait, repeating: repeats ? wait : .never, leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if !repeats { timers.removeValue(forKey: id)?.cancel() }
            runtime?.invokeMethod("timer", withArguments: [id])
            checkForTimeout()
        }
        timers[id] = timer
        timer.resume()
    }
    private func call(_ name: String, _ arguments: [String: Any], _ id: Int) {
        let key = arguments["key"] as? String ?? ""
        do {
            switch name {
            case "storageGet": settle(id, .success(storage.values["item:" + key]))
            case "storageSet": try storage.set("item:" + key, arguments["value"]); settle(id, .success(nil))
            case "storageRemove": try storage.set("item:" + key, nil); settle(id, .success(nil))
            case "storageClear": try storage.clear { $0.hasPrefix("item:") }; settle(id, .success(nil))
            case "storageAll": settle(id, .success(Dictionary(uniqueKeysWithValues: storage.values.filter { $0.key.hasPrefix("item:") }.map { (String($0.key.dropFirst(5)), $0.value) })))
            case "fetch": fetch(arguments, id)
            default: Task { @MainActor in ask(name, arguments) { [weak self] in self?.settle(id, $0) } }
            }
        } catch { settle(id, .failure(error)) }
    }
    private func answerNow(_ name: String, _ arguments: [String: Any]) throws -> Any? {
        switch name {
        case "uuid": return UUID().uuidString.lowercased()
        case "module":
            guard let source = package.files[arguments["path"] as? String ?? ""] else { throw DynoError("A file of the extension is missing.") }
            return source
        case "resolve":
            guard let path = package.resolve(arguments["path"] as? String ?? "") else { throw DynoError("The extension has no file “\(arguments["path"] as? String ?? "")”.") }
            return path
        case "cacheGet": return storage.values[arguments["key"] as? String ?? ""]
        case "cacheSet": try storage.set(arguments["key"] as? String ?? "", arguments["value"] as? String); return nil
        case "cacheClear": let prefix = arguments["prefix"] as? String ?? "cache:"; try storage.clear { $0.hasPrefix(prefix) }; return nil
        case "cacheIsEmpty": let prefix = arguments["prefix"] as? String ?? "cache:"; return !storage.values.keys.contains { $0.hasPrefix(prefix) }
        case "url":
            let base = (arguments["base"] as? String).flatMap { URL(string: $0) }
            guard let url = URL(string: arguments["address"] as? String ?? "", relativeTo: base)?.absoluteURL, let scheme = url.scheme, let parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
            let path = parts.percentEncodedPath, query = parts.percentEncodedQuery ?? "", fragment = parts.percentEncodedFragment ?? ""
            var pieces: [String: String] = ["protocol": scheme + ":", "hostname": parts.host ?? "", "port": parts.port.map { String($0) } ?? ""]
            pieces["pathname"] = path.isEmpty && parts.host != nil ? "/" : path
            pieces["search"] = query.isEmpty ? "" : "?" + query
            pieces["hash"] = fragment.isEmpty ? "" : "#" + fragment
            pieces["username"] = parts.percentEncodedUser ?? ""
            pieces["password"] = parts.percentEncodedPassword ?? ""
            return pieces
        default: throw DynoError("“\(name)” is not available in Dyno.")
        }
    }
    private func fetch(_ arguments: [String: Any], _ id: Int) {
        guard let url = URL(string: arguments["url"] as? String ?? ""), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { settle(id, .failure(DynoError("Only http and https addresses can be loaded."))); return }
        var request = URLRequest(url: url)
        request.httpMethod = arguments["method"] as? String ?? "GET"
        for (name, value) in arguments["headers"] as? [String: String] ?? [:] { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = (arguments["body"] as? String).flatMap { Data(base64Encoded: $0) }
        session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            if let error { settle(id, .failure(error)); return }
            guard let response = response as? HTTPURLResponse, let data, data.count < 20_000_000 else { settle(id, .failure(DynoError("The answer was empty or too large."))); return }
            let headers = Dictionary(response.allHeaderFields.map { ("\($0.key)", "\($0.value)") }) { first, _ in first }
            settle(id, .success(["status": response.statusCode, "statusText": HTTPURLResponse.localizedString(forStatusCode: response.statusCode), "url": response.url?.absoluteString ?? url.absoluteString, "headers": headers, "body": data.base64EncodedString()]))
        }.resume()
    }
}
