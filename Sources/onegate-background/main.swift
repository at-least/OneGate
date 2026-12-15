import Foundation
import OneGate
import OneGateBackground

// Started by a machine's timer. Each look at each repository is a line: what it ran, or why it ran nothing.
exitOnError {
  // one started by hand beside the timer's would reset the worktree it runs in
  try holdTheGateLock(named: "onegate-background")
  try Background(
    words: Array(CommandLine.arguments.dropFirst()),
    folder: "\(NSHomeDirectory())/.cache/onegate/background"
  ).run()
}
