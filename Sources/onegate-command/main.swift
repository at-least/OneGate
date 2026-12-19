import Foundation
import GateLauncher
import OneGate

let folder = FileManager.default.currentDirectoryPath
let given = ProcessInfo.processInfo.environment
// a hook's git variables taken away, and swiftly's folder put on a PATH with no swift: for this process and all it starts
let (environment, swift) = preparedEnvironment(
  given, home: given["HOME"] ?? NSHomeDirectory(), currentDirectory: folder)
for name in given.keys where environment[name] == nil { unsafe unsetenv(name) }
for (name, value) in environment where given[name] != value { unsafe setenv(name, value, 1) }
guard swift != nil else {
  writeStandardError(
    "onegate: no swift on the PATH: install a Swift toolchain (swiftly on Linux, Xcode on macOS)\n")
  exit(1)
}
exit(onegate(Array(CommandLine.arguments.dropFirst()), in: folder))
