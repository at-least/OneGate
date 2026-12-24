import Foundation
import OneGate
import OneGateBackground

let folder = FileManager.default.currentDirectoryPath
let given = ProcessInfo.processInfo.environment
let home = given["HOME"] ?? NSHomeDirectory()
let words = Array(CommandLine.arguments.dropFirst())
// first, so that whatever it starts inherits it
let swift = prepareThisProcess(given: given, home: home, in: folder) { say($0) }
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
// before a second thread, as the folder is given to all this process starts by variables of its own
exit(
  inAFolderOfItsOwn(words) { oneGate(words, in: folder, home: home) { testMain($0, home: home) } })
