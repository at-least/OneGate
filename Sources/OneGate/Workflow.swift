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

/// A line of YAML with its comment left out: from a # at its start or after a blank, in no quotes. Its indent is kept.
/// A quote opens where a value can begin (the line's start, or after `:`, `-`, `{`, `[` or `,`, and past a tag `!…` or an
/// anchor `&…` written there), not inside a plain value (`6.7"`, `My '26`, `6''`); in double quotes a backslash escapes
/// the next character, in single ones `''` is a quote. A tag's or an anchor's name ends at a blank or a flow indicator
/// (`,`, `[`, `]`, `{`, `}`) and may hold `-`, `:` or a quote, which opens none there; a verbatim tag `!<…>` runs to its
/// `>`, with any of them inside.
func yamlCode(_ line: Substring) -> String {
  var quote: Character?
  var escaped = false
  /// A single-quoted value closed at the character before, which a `'` right after opens again.
  var closedSingle = false
  var before: Character = " "
  /// A value can begin here: at the line's start, after an indicator, with blanks, a tag or an anchor since.
  var valueCanBegin = true
  /// In a tag or an anchor written where a value can begin.
  var inProperty = false
  /// In a verbatim tag's `<…>`.
  var inVerbatimTag = false
  var kept = ""
  for character in line {
    let reopened = closedSingle && character == "'"
    closedSingle = false
    if reopened {
      // '' in single quotes: a quote of the value, which goes on
      quote = "'"
    } else if let open = quote {
      if escaped {
        escaped = false
      } else if open == "\"", character == "\\" {
        escaped = true
      } else if character == open {
        quote = nil
        closedSingle = open == "'"
        valueCanBegin = false
      }
    } else if character == "#", before.isWhitespace {
      break
    } else if character.isWhitespace {
      (inProperty, inVerbatimTag) = (false, false)
    } else if inVerbatimTag {
      // !<tag:yaml.org,2002:str>: any indicator or quote, to the >
      inVerbatimTag = character != ">"
    } else if inProperty, before == "!", character == "<" {
      inVerbatimTag = true
    } else if inProperty, !",[]{}".contains(character) {
      // the tag's or anchor's name, which may hold - or : or a quote (&my-anchor, !my:tag, !a'b)
    } else if character == "'" || character == "\"", valueCanBegin {
      quote = character
    } else if ":-{[,".contains(character) {
      (valueCanBegin, inProperty) = (true, false)
    } else if valueCanBegin, character == "!" || character == "&",
      before.isWhitespace || ":-{[,".contains(before)
    {
      inProperty = true
    } else {
      (valueCanBegin, inProperty) = (false, false)
    }
    kept.append(character)
    before = character
  }
  return kept
}

/// A line of YAML as it counts: its comment and the blanks around it left out.
private func withoutComment(_ line: Substring) -> String {
  yamlCode(line).trimmingCharacters(in: .whitespaces)
}

/// The lines of the job that calls gate-on-github.yml: its `uses:` line and those around it as deep or deeper, up to the
/// lines less deep on either side. Another job's `with:` (an action's) is no input of OneGate's workflow.
func linesOfTheGateCall(_ text: String) -> [Substring] {
  let lines = text.split(separator: "\n")
  func depth(_ line: Substring) -> Int { line.prefix { $0 == " " }.count }
  guard
    let at = lines.firstIndex(where: {
      withoutComment($0).hasPrefix("uses: at-least/OneGate/.github/workflows/gate-on-github.yml")
    })
  else { return [] }
  let job = depth(lines[at])
  func inTheJob(_ line: Substring) -> Bool { withoutComment(line).isEmpty || depth(line) >= job }
  let first = lines[..<at].lastIndex { !inTheJob($0) }.map { $0 + 1 } ?? lines.startIndex
  let last = lines[at...].firstIndex { !inTheJob($0) } ?? lines.endIndex
  return Array(lines[first..<last])
}

/// The systems the gate's call gives, `systems: '["Linux", "macOS"]'`, in a block or a flow mapping, its comments left
/// out: none where the workflow gives no systems.
package func systemsOfTheGateCall(_ workflow: String) -> [GateSystem] {
  // the call's own lines where it is written in blocks, as another `systems:` (a dispatch's input) may come first
  let call = linesOfTheGateCall(workflow)
  let code = (call.isEmpty ? workflow.split(separator: "\n") : call).map(yamlCode).joined(
    separator: "\n")
  let given = code.components(separatedBy: "systems:").dropFirst().map { $0.prefix { $0 != "]" } }
  return GateSystem.allCases.filter { system in
    given.contains { $0.contains("\"\(system.rawValue)\"") }
  }
}

/// What the gate's call gives `key:` (its `with:` or its `secrets:`) on the key's own line, `inherit` or `{…}`; nil where
/// the names are written under it, a line for each, or the call has no such key.
func givenOnTheLine(of key: String, _ call: [Substring]) -> String? {
  let job = call.first { !withoutComment($0).isEmpty }.map { $0.prefix { $0 == " " }.count }
  for line in call where line.prefix(while: { $0 == " " }).count == job {
    let written = withoutComment(line)
    guard written.hasPrefix("\(key):") else { continue }
    let value = written.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
    return value.isEmpty ? nil : value
  }
  return nil
}

/// The names directly under each `key:` of the gate's call, its `with:` or its `secrets:`.
func namesGivenToTheWorkflow(under key: String, _ call: [Substring]) -> [String] {
  var names: [String] = []
  /// How deep the `key:` stands that is being read, and the first name under it.
  var with: Int?
  var first: Int?
  for line in call {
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
  let call = linesOfTheGateCall(text)
  for (key, taken) in [("with", inputsOfGateOnGitHub), ("secrets", secretsOfGateOnGitHub)] {
    // `inherit`, in quotes or not, and a flow mapping (`{…}`), whose names no line of their own holds
    if let given = givenOnTheLine(of: key, call) {
      let bare = given.trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
      refused.append(
        key == "secrets" && bare == "inherit"
          ? "\(gateWorkflow) gives every secret of the repository by secrets: inherit: name the one that is needed, "
            + "as secrets: and under it package-key: ${{ secrets.<its name in the repository> }}"
          : "\(gateWorkflow) gives \(key): \(given) on one line, whose names OneGate does not read: write \(key): "
            + "alone, and under it each name on a line of its own")
      continue
    }
    let unknown = namesGivenToTheWorkflow(under: key, call).filter { !taken.contains($0) }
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
  if !refused.isEmpty { throw Refused(refused.joined(separator: "\n")) }
}
