import Foundation
import ObjectiveC
#if DYNO_HOSTED
import DynoCore

// These tests write and clear Dyno's data. Without a folder of their own that would be the data of whoever runs them.
guard DynoFolders.override != nil else {
    fputs("Set DYNO_DATA_DIR to a folder for the tests, or run scripts/test.sh.\n", stderr)
    exit(2)
}
#endif

// Finds every `test…` method of every `…Tests` class in this executable, so no test can be left out of a list.
var names: [(AnyClass, Selector)] = []
var classCount: UInt32 = 0
if let image = Bundle.main.executablePath, let classes = objc_copyClassNamesForImage(image, &classCount) {
    defer { free(classes) }
    for index in 0..<Int(classCount) {
        guard let type = objc_getClass(classes[index]) as? AnyClass, NSStringFromClass(type).hasSuffix("Tests") else { continue }
        var methodCount: UInt32 = 0
        guard let methods = class_copyMethodList(type, &methodCount) else { continue }
        defer { free(methods) }
        for method in 0..<Int(methodCount) {
            let selector = method_getName(methods[method])
            if NSStringFromSelector(selector).hasPrefix("test") { names.append((type, selector)) }
        }
    }
}
names.sort { (NSStringFromClass($0.0), NSStringFromSelector($0.1)) < (NSStringFromClass($1.0), NSStringFromSelector($1.1)) }

/// Synchronous tests may throw. Asynchronous tests are declared `async throws`, which gives them an error completion handler.
func run(_ type: AnyClass, _ selector: Selector) -> Error? {
    guard let instance = (type as? NSObject.Type)?.init(), let method = class_getMethodImplementation(type, selector) else { return CocoaError(.featureUnsupported) }
    let name = NSStringFromSelector(selector)
    var failure: NSError?
    if name.hasSuffix("WithCompletionHandler:") {
        typealias Asynchronous = @convention(c) (AnyObject, Selector, @escaping @convention(block) (NSError?) -> Void) -> Void
        var finished = false
        unsafeBitCast(method, to: Asynchronous.self)(instance, selector) { error in DispatchQueue.main.async { failure = error; finished = true } }
        let deadline = Date().addingTimeInterval(30)
        while !finished, Date() < deadline { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
        if !finished { return CocoaError(.userCancelled) }
    } else if name.hasSuffix("AndReturnError:") {
        typealias Throwing = @convention(c) (AnyObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>) -> Bool
        if unsafeBitCast(method, to: Throwing.self)(instance, selector, &failure) { failure = nil }
    } else {
        typealias Plain = @convention(c) (AnyObject, Selector) -> Void
        unsafeBitCast(method, to: Plain.self)(instance, selector)
    }
    return failure
}

let filter = CommandLine.arguments.dropFirst().first
var executed = 0
for (type, selector): (AnyClass, Selector) in names {
    let name = NSStringFromSelector(selector).replacingOccurrences(of: "AndReturnError:", with: "").replacingOccurrences(of: "WithCompletionHandler:", with: "")
    if let filter, !"\(type).\(name)".contains(filter) { continue }
    let previous = RegressionAssertions.failures
    if let error = run(type, selector) { RegressionAssertions.record("Unexpected error in \(name): \(error)", file: #filePath, line: #line) }
    executed += 1
    print("\(previous == RegressionAssertions.failures ? "PASS" : "FAIL") \(name)")
}
print("Executed \(executed) regression cases; \(RegressionAssertions.failures) assertion failures.")
exit(RegressionAssertions.failures == 0 && executed > 0 ? 0 : 1)
