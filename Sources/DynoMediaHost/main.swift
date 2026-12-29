import DynoCore
import Foundation

let override = ProcessInfo.processInfo.environment["DYNO_BRIDGE_DIRECTORY"].map { URL(fileURLWithPath: $0, isDirectory: true) }
let mailbox = BrowserMediaMailbox(directory: override)
let decoder = JSONDecoder()
let encoder = JSONEncoder()
encoder.dateEncodingStrategy = .secondsSince1970
do {
    while let data = try NativeMessageFraming.read(from: .standardInput) {
        let poll = try decoder.decode(BrowserMediaPoll.self, from: data)
        let reply = try mailbox.receive(poll)
        try NativeMessageFraming.write(encoder.encode(reply), to: .standardOutput)
    }
} catch {
    FileHandle.standardError.write(Data("Dyno browser bridge: invalid message or unavailable local storage.\n".utf8))
    exit(1)
}
