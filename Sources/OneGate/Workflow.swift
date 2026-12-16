import Foundation

/// The file by which GitHub's machines run a repository's gate. `onegate-background` runs no gate of a repository that
/// has it, so one that calls another workflow would leave the repository with no full run at all.
package let gateWorkflow = ".github/workflows/gate.yml"

/// What gate-on-github.yml takes under `with:`. GitHub refuses a call that names another before it begins a job, so no
/// note of a failure is left either.
let inputsOfGateOnGitHub = [
  "systems", "linux-machine", "brew", "xcode", "java", "node", "logs", "minutes",
]

/// What gate-on-github.yml takes under `secrets:`, held to it as the inputs are.
let secretsOfGateOnGitHub = ["package-key"]

/// A line of YAML as it counts: its comment, from a # at its start or after a space and in no quotes, and the spaces
/// around it left out.
private func withoutComment(_ line: Substring) -> String {
  var quote: Character?
  var before: Character = " "
  var kept = ""
  for character in line {
    if let open = quote {
      if character == open { quote = nil }
    } else if character == "#", before.isWhitespace {
      break
    } else if character == "'" || character == "\"", !before.isLetter {
      quote = character
    }
    kept.append(character)
    before = character
  }
  return kept.trimmingCharacters(in: .whitespaces)
}

/// The names directly under each `key:` of a workflow, its `with:` or its `secrets:`.
func namesGivenToTheWorkflow(under key: String, _ text: String) -> [String] {
  var names: [String] = []
  /// How deep the `key:` stands that is being read, and the first name under it.
  var with: Int?
  var first: Int?
  for line in text.split(separator: "\n") {
    let written = withoutComment(line)
    if written.isEmpty { continue }
    let depth = line.prefix { $0 == " " }.count
    if let above = with, depth > above {
      if depth == first ?? depth, let colon = written.firstIndex(of: ":") {
        first = depth
        names.append(String(written[..<colon]))
      }
      continue
    }
    with = written == "\(key):" ? depth : nil
    first = nil
  }
  return names
}

/// Refuses a `gateWorkflow` that does not call OneGate's of the version the gate pins for the systems the gate names,
/// that gives it what it does not take, or that a stranger's pull request starts.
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
  let lines = text.split(separator: "\n").map(withoutComment)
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
  for (key, taken) in [("with", inputsOfGateOnGitHub), ("secrets", secretsOfGateOnGitHub)] {
    let unknown = namesGivenToTheWorkflow(under: key, text).filter { !taken.contains($0) }
    if unknown.isEmpty { continue }
    refused.append(
      "\(gateWorkflow) gives \(unknown.joined(separator: ", ")) under \(key):, which gate-on-github.yml of OneGate "
        + "\(oneGateVersion) does not take, so GitHub would begin no run: it takes "
        + taken.joined(separator: ", "))
  }
  if systems.contains(.linux), !(try readsNamed(repository: repository)).isEmpty {
    refused.append(
      "\(gateWorkflow) runs the gate on Linux on GitHub's machines, which have no file git ignores, and \(containerFile) "
        + "has LABEL \(labelOfReads), whose files a full run needs: drop the workflow, so onegate-background runs it on "
        + "the machines that hold them (on every system the gate names, as the workflow names them all), or the label"
    )
  }
  if lines.contains("secrets: inherit") {
    refused.append(
      "\(gateWorkflow) gives every secret of the repository by secrets: inherit: name the one that is needed, as "
        + "secrets: and under it package-key: ${{ secrets.<its name in the repository> }}")
  }
  if !refused.isEmpty { throw Refused(refused.joined(separator: "\n")) }
}
