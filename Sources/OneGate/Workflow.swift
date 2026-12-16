import Foundation

/// The file by which GitHub's machines run a repository's gate. `onegate-background` runs no gate of a repository that
/// has it, so one that calls another workflow would leave the repository with no full run at all.
package let gateWorkflow = ".github/workflows/gate.yml"

/// Refuses a `gateWorkflow` that does not call OneGate's of the version the gate pins for the systems the gate names,
/// or that a stranger's pull request starts.
func refuseAGateWorkflowOffTheStandard(repository: String, systems: [GateSystem]) throws {
  guard let text = try? String(contentsOfFile: "\(repository)/\(gateWorkflow)", encoding: .utf8)
  else { return }
  let named = GateSystem.allCases.filter(systems.contains).map { "\"\($0.rawValue)\"" }
    .joined(separator: ", ")
  let wanted = [
    "uses: at-least/OneGate/.github/workflows/gate-on-github.yml@v\(oneGateVersion)",
    "systems: '[\(named)]'",
    "contents: write",
  ]
  let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    .filter { !$0.hasPrefix("#") }
  let missing = wanted.filter { !lines.contains($0) }
  var refused =
    missing.isEmpty
    ? []
    : [
      "\(gateWorkflow) lacks a line it is to have, for GitHub to run this gate with the OneGate it pins on the systems "
        + "gateMain(on:) names: write \(missing.joined(separator: " and "))"
    ]
  if lines.contains(where: { $0.contains("pull_request") }) {
    refused.append(
      "\(gateWorkflow) names pull_request, so a stranger's code would run with a token that writes to the repository: "
        + "start it by push to main or by a schedule alone")
  }
  if !refused.isEmpty { throw Refused(refused.joined(separator: "\n")) }
}
