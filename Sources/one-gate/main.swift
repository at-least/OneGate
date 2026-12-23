import Foundation
import OneGate
import OneGateBackground

// first, so that whatever it starts inherits it
do { try raiseOpenFiles() } catch { say(.failed("one-gate: \(error)")) }
let folder = FileManager.default.currentDirectoryPath
let given = ProcessInfo.processInfo.environment
let home = given["HOME"] ?? NSHomeDirectory()
let words = Array(CommandLine.arguments.dropFirst())
// a hook's git variables taken away, and swiftly's folder put on a PATH with no swift: for this process and all it starts
let (environment, swift) = preparedEnvironment(given, home: home, currentDirectory: folder)
for name in given.keys where environment[name] == nil { unsafe unsetenv(name) }
for (name, value) in environment where given[name] != value { unsafe setenv(name, value, 1) }
// a gate that runs steps and is traced names itself to all it starts, by which one started inside it tells that it is
// (tracerOfThisGate); where whether it is traced cannot be told, a gate is refused with why once it asks that before it
// records
if let name = tracedGateToName(
  running: words, as: getpid(), tracedBy: try? tracerOfThisProcess(),
  given: given[tracedGateVariable])
{
  unsafe setenv(tracedGateVariable, name, 1)
}
if swift == nil, !asksForItsUsage(words),
  subcommands.contains(where: { $0.name == words.first && $0.place == .checkout })
{
  say(
    .failed(
      "one-gate: no swift on the PATH: install a Swift toolchain (swiftly on Linux, Xcode on macOS)"
    )
  )
  exit(statusWhereNothingRan(words))
}
exit(oneGate(words, in: folder, home: home) { testMain($0, home: home) })
