import Dispatch
import DynoCore
import Foundation

// Waits for one copy of Dyno to end, however it ends, and gives Spotlight its shortcut back. Dyno stops it after a normal quit.
// Arguments: the process number and start time of that copy.

guard CommandLine.arguments.count == 3, let process = Int32(CommandLine.arguments[1]), let started = UInt64(CommandLine.arguments[2]),
      let system = WindowServerHotkeys() else { exit(2) }
let copy = RunningCopy(process: process, started: started)

func finish() -> Never {
    _ = try? SpotlightClaims(system: system).update(copy, needs: [])
    exit(0)
}
let source = DispatchSource.makeProcessSource(identifier: process, eventMask: .exit, queue: .main)
source.setEventHandler { finish() }
source.setRegistrationHandler { if !copy.isRunning { finish() } }
source.activate()
dispatchMain()
