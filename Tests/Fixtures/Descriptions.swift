import Foundation
public import OneGate

/// A `one-gate.json` of one part, laid out as the standard has it, whose checks and steps are written by
/// `describedCheck` and `describedStep`.
public func describedGate(
  _ steps: String..., part: String = "src", systems: [String] = ["linux", "macOS"],
  checks: [String] = []
) -> String {
  func list(_ entries: [String]) -> String { entries.joined(separator: ",\n") }
  let checks = checks.isEmpty ? "" : "\n      \"checks\": [\n\(list(checks))\n      ],"
  return """
    {
      "systems": [\(systems.map(written).joined(separator: ", "))],
      "parts": [
        {
          "part": \(written(part)),\(checks)
          "steps": [
    \(list(steps))
          ]
        }
      ]
    }

    """
}

/// A step that runs `script` in a shell.
public func describedStep(_ name: String, _ script: String, reads: String = "src") -> String {
  """
          {
            "step": \(written(name)),
            "run": \(shell(script)),
            "reads": [\(written(reads))],
            "fix": "mend \(name)"
          }
  """
}

/// A check that runs `script` in a shell.
public func describedCheck(_ name: String, _ script: String) -> String {
  """
          {
            "check": \(written(name)),
            "run": \(shell(script)),
            "fix": "mend \(name)"
          }
  """
}

/// The words that run `script`, on one line where the layout has them there: ten spaces, the key and the comma with them
/// in 120 characters.
private func shell(_ script: String) -> String {
  let words = ["sh", "-c", script].map(written)
  let line = "[\(words.joined(separator: ", "))]"
  if 10 + "\"run\": ,".count + line.count <= 120 { return line }
  return "[\n\(words.map { "            \($0)" }.joined(separator: ",\n"))\n          ]"
}

private func written(_ text: String) -> String {
  let escaped = text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
  return "\"\(escaped.replacing("\n", with: "\\n"))\""
}

/// Runs the program `one-gate` these tests were built with, by its name, as it is called: it then has no path of its own
/// among its words. It takes itself to be on the machine, whatever runs the tests, unless `environment` says otherwise.
/// `openFiles` are the words of the shell's `ulimit` it is started under, `-Sn 128`.
public func oneGate(
  _ words: String..., in folder: String, environment: [String: String] = [:],
  openFiles: String? = nil
) throws -> (end: End, text: String) {
  let path = environment["PATH"] ?? ProcessInfo.processInfo.environment["PATH"] ?? ""
  let limited = openFiles.map { ["sh", "-c", "ulimit \($0) && exec \"$@\"", "sh"] } ?? []
  return try attempt(
    limited + ["env"] + onThisMachine(environment) + [
      "PATH=\(try folderOfOneGate()):\(path)", "one-gate",
    ]
      + words, in: folder, environment: .ofThisProcess(adding: environment))
}

public func folderOfOneGate() throws -> String {
  (try besideTheTests("one-gate") as NSString).deletingLastPathComponent
}

/// `env`'s words that have a program take itself to be on the machine, where a whole gate in a container runs the tests.
public func onThisMachine(_ environment: [String: String] = [:]) -> [String] {
  environment["ONE_GATE_CONTAINER"] == nil ? ["-u", "ONE_GATE_CONTAINER"] : []
}
