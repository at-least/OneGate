import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// What `one-gate format` leaves of the files it lays out, whatever comes while it does.

/// Runs `one-gate format` in a repository of `files` and a gate's description, with a stand-in for Biome, by its path
/// under a home of the run's own. The stand-in runs `script` in the folder of the copies, `$repository` the repository,
/// and reports no finding. `prepare` is given the repository's folder before the run.
private func format<Seen>(
  _ files: [String: String], withBiomeAs script: String,
  prepare: (_ folder: String) throws -> Void = { _ in },
  _ look: (_ folder: String, _ ended: (end: End, text: String)) throws -> Seen
) throws -> Seen {
  let gate = ["src/a": "", "one-gate.json": describedGate(describedStep("unit", "true"))]
  return try inRepository(gate.merging(files) { $1 }) { folder in
    let home = "\(folder)/../home"
    let biome = PinnedTool.biome
    let program =
      "\(home)/\(toolsFolderInHome)/\(biome.name)-\(biome.version)/unpacked/\(biome.program)"
    let text = """
      #!/bin/sh
      for word; do case $word in --reporter-file=*) report=${word#*=} ;; esac; done
      repository=\(quotedForTheShell(folder))
      \(script)
      echo '{"diagnostics": []}' >"$report"

      """
    try write([program: text], in: "")
    try makeExecutable(program)
    try prepare(folder)
    let ended = try oneGate(
      "format", in: folder, environment: ["HOME": home, "CFFIXED_USER_HOME": home])
    return try look(folder, ended)
  }
}

/// Each file as it stands, nil for one that is not there.
private func texts(_ files: [String], in folder: String) throws -> [String?] {
  try files.map { file in
    let path = "\(folder)/\(file)"
    return FileManager.default.fileExists(atPath: path)
      ? try String(contentsOfFile: path, encoding: .utf8) : nil
  }
}

// MARK: a file saved while the others are laid out

/// An editor or another agent may save a file while Biome lays out its copy: whether Biome changed the copy or not, what
/// was saved stays, and the run says that this file is not laid out. The files beside it are.
@Test(arguments: ["for file in a b c", "for file in a c"])
func aStylesheetSavedWhileBiomeRunsIsLeftAsItWasSaved(filesLaidOut: String) throws {
  let (left, ended) = try format(
    ["a.css": "a{}\n", "b.css": "b{}\n", "c.css": "c{}\n"],
    withBiomeAs: """
      echo 'late{}' >>"$repository/b.css"
      \(filesLaidOut); do echo "$file {}" >"$file.css"; done
      """
  ) { (try texts(["a.css", "b.css", "c.css"], in: $0), $1) }
  #expect(left == ["a {}\n", "b{}\nlate{}\n", "c {}\n"])
  #expect(ended.end == .exited(1), "\(ended.text)")
  #expect(
    ended.text.contains(
      "b.css was changed or taken away while Biome ran, and is left so: run one-gate format again"),
    "\(ended.text)")
}

@Test func aStylesheetTakenAwayWhileBiomeRunsIsNotPutBack() throws {
  let (left, ended) = try format(
    ["a.css": "a{}\n", "b.css": "b{}\n"],
    withBiomeAs: """
      rm "$repository/a.css"
      for file in a b; do echo "$file {}" >"$file.css"; done
      """
  ) { (try texts(["a.css", "b.css"], in: $0), $1) }
  #expect(left == [nil, "b {}\n"])
  #expect(ended.end == .exited(1), "\(ended.text)")
  #expect(ended.text.contains("a.css was changed or taken away while Biome ran"), "\(ended.text)")
}
