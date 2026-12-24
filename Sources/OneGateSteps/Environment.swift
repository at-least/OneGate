import Foundation

/// The environment the gate was started in, which every program it starts inherits.
package var environmentOfTheGate: [String: String] { ProcessInfo.processInfo.environment }

/// Whether the gate runs on a machine of GitHub's, which has no file git ignores and keeps nothing after the run.
package var isOnGitHub: Bool { environmentOfTheGate["GITHUB_ACTIONS"] == "true" }

/// `env` with the words that take away each variable of the gate's environment that starts with a prefix, but those kept:
/// a tool's own variables change what it reports, and the repository does not hold them.
package func withoutVariables(startingWith prefix: String, but kept: [String] = []) -> [String] {
  let left = environmentOfTheGate.keys.filter { $0.hasPrefix(prefix) && !kept.contains($0) }
  return ["env"] + left.sorted().flatMap { ["-u", $0] }
}
