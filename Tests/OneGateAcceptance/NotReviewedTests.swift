import Foundation
import OneGate
import OneGateFixtures
import Testing

/// A `one-gate.json` whose entries of "not-reviewed" are `entries`, each a path and why; none where it is empty.
func describedGate(notReviewing entries: [(path: String, why: String)]) -> String {
  let list = entries.map {
    "    {\n      \"path\": \"\($0.path)\",\n      \"why\": \"\($0.why)\"\n    }"
  }.joined(separator: ",\n")
  let key = entries.isEmpty ? "" : "  \"not-reviewed\": [\n\(list)\n  ],\n"
  return """
    {
      "systems": ["linux", "macOS"],
    \(key)  "parts": [
        {
          "part": "app",
          "steps": [
            {
              "step": "unit",
              "run": ["true"],
              "always-runs": true,
              "fix": "mend it"
            }
          ]
        }
      ]
    }

    """
}

private let files = [
  "README.md": "kite\n", "port/a.txt": "a\n", "port/deep/b.txt": "b\n", "app/c.txt": "c\n",
]

/// What `one-gate standard` says of a repository with `entries`.
private func standard(_ entries: [(path: String, why: String)]) throws -> (end: End, text: String) {
  let gate = describedGate(notReviewing: entries)
  return try inRepository(files.merging(["one-gate.json": gate]) { given, _ in given }) { folder in
    let (end, text) = try oneGate("standard", in: folder)
    return (end, text.asOneLog)
  }
}

/// A file, a folder with its /, and the whole repository are what an entry names.
@Test(arguments: [["port/", "app/c.txt"], ["./"]])
func anEntryOfAFileAFolderOrEverythingMeetsTheStandard(paths: [String]) throws {
  let (end, text) = try standard(paths.map { ($0, "it stands still") })
  #expect(end == .exited(0), "\(text)")
}

/// Entries, each a path and why, and what the refusal of them says.
private let mistakenEntries: [(KeyValuePairs<String, String>, String)] = [
  (
    ["port/": ""],
    "one-gate.json:6: \"why\" of an entry of \"not-reviewed\" is the string \"\", empty"
  ),
  (["port/": "  "], "one-gate.json:6: \"why\" of an entry of \"not-reviewed\" is blank: write why"),
  (["part/": "x"], "names \"part/\", which names no file that git lists: write \"port/\""),
  (["port/*": "x"], "names \"port/*\", which names no file that git lists: "),
  (["port": "x"], "names \"port\", which is a folder: write it with its /, \"port/\""),
  (["README.md/": "x"], "names \"README.md/\", which is a file: write \"README.md\""),
  (["./port/": "x"], "write it from the root with nothing before it, \"port/\""),
  (["one-gate.json": "x"], "names \"one-gate.json\", which is always reviewed"),
  (
    ["port/": "x", "port/deep/": "y"],
    "one-gate.json:9: \"port/deep/\" of \"not-reviewed\" is inside \"port/\", another entry"
  ),
  (
    ["port/deep/b.txt": "x", "./": "y"],
    "one-gate.json:5: \"port/deep/b.txt\" of \"not-reviewed\" is inside \"./\""
  ),
  (["port/": "x", "port/": "y"], "one-gate.json:9: \"not-reviewed\" names \"port/\" twice"),
]

/// Each mistake in an entry is refused with its line and what to write, as an entry that holds nothing would leave a session
/// to believe that its path is not reviewed.
@Test(arguments: mistakenEntries)
func aMistakenEntryIsRefusedByTheStandard(
  entries: KeyValuePairs<String, String>, refusal: String
) throws {
  let (end, text) = try standard(entries.map { ($0.key, $0.value) })
  #expect(end == .exited(1), "\(text)")
  #expect(text.contains(refusal), "\(text)")
}

/// An entry that lacks one of its two keys is told which.
@Test func anEntryWithoutItsPathOrItsReasonIsRefused() throws {
  let gate = describedGate(notReviewing: [("port/", "x")]).replacing(
    "\"path\": \"port/\",\n      \"why\"", with: "\"path\": \"port/\" }, { \"why\"")
  try inRepository(files.merging(["one-gate.json": gate]) { given, _ in given }) { folder in
    let (end, text) = try oneGate("standard", in: folder)
    #expect(end == .exited(1), "\(text.asOneLog)")
    for (line, key) in [(4, "why"), (5, "path")] {
      #expect(
        text.asOneLog.contains(
          "one-gate.json:\(line): an entry of \"not-reviewed\" has no \"\(key)\": add \"\(key)\": "),
        "\(text.asOneLog)")
    }
  }
}
