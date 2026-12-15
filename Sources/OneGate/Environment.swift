import Foundation

/// The environment the gate was started in, which every program it starts inherits.
var environmentOfTheGate: [String: String] { ProcessInfo.processInfo.environment }

/// `env` with the words that take away each variable of the gate's environment that starts with a prefix, but those kept:
/// a tool's own variables change what it reports, and the repository does not hold them.
func withoutVariables(startingWith prefix: String, but kept: [String] = []) -> [String] {
  let left = environmentOfTheGate.keys.filter { $0.hasPrefix(prefix) && !kept.contains($0) }
  return ["env"] + left.sorted().flatMap { ["-u", $0] }
}
