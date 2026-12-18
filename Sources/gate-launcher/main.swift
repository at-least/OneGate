import Foundation
import GateLauncher

let environment = ProcessInfo.processInfo.environment
let status = launchGate(
  words: Array(CommandLine.arguments.dropFirst()),
  environment: environment,
  home: environment["HOME"] ?? NSHomeDirectory(),
  currentDirectory: FileManager.default.currentDirectoryPath)
exit(status)
