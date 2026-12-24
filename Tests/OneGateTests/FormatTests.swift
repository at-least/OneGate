import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// What `one-gate format` leaves of the files it lays out, whatever comes while it does.

/// Runs `one-gate format` in a repository of `files` and a gate's description, with a stand-in for Biome, by its path
/// under a home of the run's own. The stand-in runs `script` in the folder of the copies, `$repository` the repository,
/// and reports no finding; one for shfmt, where `shfmt` is given, runs that in the repository, once Biome's files are
/// written. `first` is a command of the shell that starts the run, run before it in the repository.
private func format<Seen>(
  _ files: [String: String], withBiomeAs script: String, shfmt: String? = nil, first: String? = nil,
  _ look: (_ folder: String, _ ended: (end: End, text: String)) throws -> Seen
) throws -> Seen {
  let gate = ["src/a": "", "one-gate.json": describedGate(describedStep("unit", "true"))]
  return try inRepository(gate.merging(files) { $1 }) { folder in
    let home = "\(folder)/../home"
    func stand(inFor tool: PinnedTool, by text: String) throws {
      let program =
        "\(home)/\(toolsFolderInHome)/\(tool.name)-\(tool.version)/unpacked/\(tool.program)"
      try write([program: text], in: "")
      try makeExecutable(program)
    }
    let biome = """
      #!/bin/sh
      for word; do case $word in --reporter-file=*) report=${word#*=} ;; esac; done
      repository=\(quotedForTheShell(folder))
      \(script)
      echo '{"diagnostics": []}' >"$report"

      """
    try stand(inFor: .biome, by: biome)
    if let shfmt { try stand(inFor: .shfmt, by: "#!/bin/sh\n\(shfmt)\n") }
    let ended = try oneGate(
      "format", in: folder, environment: ["HOME": home, "CFFIXED_USER_HOME": home], first: first)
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

// MARK: a file written whole or not at all

/// Files that end up longer than a shell's bound on what one program writes, 64 kB, which ends the write in its middle:
/// by a signal, as a kill does, and where the signal is ignored by an error of the system's, as a full disk does.
private let boundOfAFile = "ulimit -Sf 128"
private let long = 100_000

/// What stands in a file cut short in the middle of its write is lost where no commit holds it.
@Test(arguments: [boundOfAFile, "trap '' XFSZ && \(boundOfAFile)"])
func aStylesheetWhoseWriteIsCutShortIsLeftWhole(bound: String) throws {
  let (left, ended) = try format(
    ["a.css": "a{}\n"],
    withBiomeAs: """
      ulimit -Sf unlimited
      head -c \(long) /dev/zero | tr '\\0' '\\n' >>a.css
      """, first: bound
  ) { (try texts(["a.css"], in: $0), $1) }
  #expect(left == ["a{}\n"])
  #expect(ended.end != .exited(0), "\(ended.text)")
  if bound != boundOfAFile {
    #expect(
      ended.text.contains("a.css cannot be written: File too large: mend that"), "\(ended.text)")
  }
}

@Test(arguments: [boundOfAFile, "trap '' XFSZ && \(boundOfAFile)"])
func aDescriptionWhoseWriteIsCutShortIsLeftWhole(bound: String) throws {
  let comment = String(repeating: "a", count: long)
  let description = describedGate(describedStep("unit", "true # \(comment)")) + "\n"
  try inRepository(["src/a": "", "one-gate.json": description]) { folder in
    let ended = try oneGate("format", in: folder, first: bound)
    let left = try String(contentsOfFile: "\(folder)/one-gate.json", encoding: .utf8)
    #expect(left == description, "\(left.utf8.count) of \(description.utf8.count) bytes")
    #expect(ended.end != .exited(0), "\(ended.text)")
    if bound != boundOfAFile {
      #expect(
        ended.text.contains("one-gate.json cannot be written: File too large: mend that"),
        "\(ended.text)")
    }
  }
}

/// A script stays one that can be run, and a link the link it is.
@Test func aFileWrittenAnewKeepsItsModeAndALinkIsLeftALink() throws {
  let description = describedGate(describedStep("unit", "true"))
  try format(
    ["a.css": "a{}\n", "b.css": "b{}\n", "gate/described.json": "\(description)\n"],
    withBiomeAs: "for file in a b; do echo \"$file {}\" >$file.css; done",
    first: """
      chmod 750 a.css && chmod 440 b.css && chmod 600 gate/described.json &&
      ln -sf gate/described.json one-gate.json
      """
  ) { folder, ended in
    #expect(ended.end == .exited(0), "\(ended.text)")
    let files = ["a.css", "b.css", "gate/described.json"]
    let left = try texts(files, in: folder)
    #expect(left == ["a {}\n", "b {}\n", description])
    let modes = try files.map {
      try FileManager.default.attributesOfItem(atPath: "\(folder)/\($0)")[.posixPermissions] as? Int
    }
    #expect(modes == [0o750, 0o440, 0o600])
    let link = try? FileManager.default.destinationOfSymbolicLink(
      atPath: "\(folder)/one-gate.json")
    #expect(link == "gate/described.json")
  }
}

/// Nothing else would tell that this file is not laid out.
@Test func aCopyThatBiomeTookAwayIsToldAndItsFileLeft() throws {
  let (left, ended) = try format(
    ["a.css": "a{}\n", "b.css": "b{}\n"], withBiomeAs: "rm a.css; echo 'b {}' >b.css"
  ) { (try texts(["a.css", "b.css"], in: $0), $1) }
  #expect(left == ["a{}\n", "b {}\n"])
  #expect(ended.end == .exited(1), "\(ended.text)")
  #expect(
    ended.text.contains(
      "a.css: its copy, which Biome laid out, was not read back, as the system answered No such file"
    ),
    "\(ended.text)")
}

// MARK: what a run that is refused did

/// The files of the other languages are laid out then, which nothing else of the run says.
@Test func aRunThatRefusesAFileNamesFirstThoseItChanged() throws {
  let ended = try format(
    ["a.css": "a{}\n", "b.css": "b {}\n", "c.swift": "let c = (\n"],
    withBiomeAs: "echo 'a {}' >a.css"
  ) { $1 }
  #expect(ended.end == .exited(1), "\(ended.text)")
  let said = ended.text.split(separator: "\n").map(String.init)
  #expect(
    said.first == "gate: changed during this run, by the layout or by another's save: a.css",
    "\(ended.text)")
  #expect(ended.text.contains("c.swift:"), "\(ended.text)")
}

#if os(Linux)
  /// The bytes of every file held to the end would grow with the repository.
  @Test func theFilesLaidOutAreNotHeldInMemory() throws {
    let (count, megabytes) = (64, 2)
    let sheet = String(repeating: "\n", count: megabytes << 20)
    var files = Dictionary(uniqueKeysWithValues: (1...count).map { ("a\($0).css", sheet) })
    files["a.sh"] = "#!/bin/sh\n"
    let peak = try format(
      files, withBiomeAs: "for file in *.css; do echo >>\"$file\"; done",
      shfmt: "grep VmHWM /proc/$PPID/status >.git/peak"
    ) { folder, ended in
      #expect(ended.end == .exited(0), "\(ended.text)")
      #expect(ended.text.contains(" a\(count).css"), "\(ended.text)")
      return try String(contentsOfFile: "\(folder)/.git/peak", encoding: .utf8)
    }
    let kilobytes = try #require(
      peak.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }.first)
    #expect(
      kilobytes < count * megabytes << 10, "\(kilobytes) kB, of files of \(count * megabytes) MB")
  }
#endif
