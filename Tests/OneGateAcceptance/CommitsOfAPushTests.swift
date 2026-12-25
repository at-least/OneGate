import Foundation
import OneGate
import OneGateFixtures
import Testing

/// Makes `count` commits behind HEAD, each writing the one file anew, by one program of git's, and answers all but HEAD's, the
/// oldest first. The first holds `first` and the last `last`.
private func addCommits(
  _ count: Int, first: String = "a", last: String = "a", in folder: String
) throws -> [String] {
  var told = ""
  for at in 1...count {
    let text = at == 1 ? first : at == count ? last : "line \(at)"
    told += "commit refs/heads/main\ncommitter a <a@example.com> \(1_700_000_000 + at) +0000\n"
    told += "data 5\nnext\n" + (at == 1 ? "from refs/heads/main^0\n" : "")
    told += "M 100644 inline src/a.txt\ndata \(text.utf8.count)\n\(text)\n"
  }
  try write(["../told": told], in: folder)
  let ran = try attempt(
    ["sh", "-c", "git fast-import --quiet --force <../told && git reset --quiet --hard main"],
    in: folder)
  try #require(ran.end == .exited(0), "\(ran.text.asOneLog)")
  return try gitAnswer(["rev-list", "--reverse", "-\(count)", "main"], in: folder)
    .split(separator: "\n").map(String.init)
}

/// What a hook does: `one-gate private-names --commit --stdin` with the commits on its standard input, its two outputs
/// apart, gh a program that counts its calls and gives two private repositories, and git one that counts them too.
private func looked(
  at commits: [String], in folder: String
) throws -> (end: End, output: [String], errors: String, calls: (gh: Int, git: Int)) {
  let beside = "\(folder)/../beside"
  try write(
    [
      "ids": commits.map { "\($0)\n" }.joined(), "gh-calls": "", "git-calls": "",
      "bin/gh": """
      #!/bin/sh
      echo "$*" >>'\(beside)/gh-calls'
      printf 'owner/kite\\t\\nowner/reed\\t\\n'

      """,
      "bin/git": """
      #!/bin/sh
      echo "$*" >>'\(beside)/git-calls'
      exec \(try programOnPath("git")) "$@"

      """,
    ], in: beside)
  try makeExecutable("\(beside)/bin/gh")
  try makeExecutable("\(beside)/bin/git")
  let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
  let ran = try attemptWithErrorsApart(
    [
      "sh", "-c", "exec \"$@\" <'\(beside)/ids'", "sh", "env", "PATH=\(beside)/bin:\(path)",
      "\(try folderOfOneGate())/one-gate", "private-names", "--commit", "--stdin",
    ], in: folder)
  func calls(_ file: String) throws -> Int {
    try String(contentsOfFile: "\(beside)/\(file)", encoding: .utf8).split(separator: "\n").count
  }
  return (
    ran.end, ran.output.split(separator: "\n").map(String.init), ran.errors,
    (try calls("gh-calls"), try calls("git-calls"))
  )
}

/// A push of many commits is one call, which asks GitHub once and starts as many programs of git's as for two, but for
/// the four that ask of each further 500 whether a .gitattributes names git-crypt.
@Test func aPushOfManyCommitsIsReadInOneCallThatAsksGitHubOnce() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["remote", "add", "origin", "git@github.com:owner/tool.git"], in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let commits = try addCommits(
      600, first: "let key = \"\(madeUpToken)\"", last: "a\nas kite says", in: folder)
    let short = { (at: Int) in try gitAnswer(["rev-parse", "--short", commits[at]], in: folder) }

    let read = try looked(at: commits, in: folder)
    #expect(read.end == .exited(66), "\(read)")
    #expect(read.calls.gh == 1)
    #expect(
      read.output.dropLast() == [
        "\(try short(0)) key: src/a.txt:1: a GitHub token",
        "\(try short(599)) name: src/a.txt:2: kite",
      ])
    #expect(
      read.output.last?.hasPrefix(
        "one-gate private-names: each of the 598 commits left holds none of the ") == true)
    #expect(read.output.last?.contains(" names none of the 2 private repositories") == true)
    #expect(
      read.errors.hasPrefix("one-gate private-names: 2 of the 600 commits given are refused, "),
      "\(read.errors)")
    #expect(read.errors.contains("\nkey: each place above holds a key"), "\(read.errors)")
    #expect(read.errors.contains("\nname: each place above names a private"), "\(read.errors)")
    #expect(!showsAnyOfTheToken("\(read)"))

    let two = try looked(at: [commits[0], commits[599]], in: folder)
    #expect(two.end == .exited(66), "\(two)")
    #expect(two.calls.gh == 1)
    #expect(
      (two.calls.git...two.calls.git + 4).contains(read.calls.git), "\(two.calls), \(read.calls)")
    let none = try looked(at: Array(commits[1..<599]), in: folder)
    #expect(none.end == .exited(0), "\(none)")
    #expect(none.output.count == 1)
    #expect(none.errors == "")
  }
}

/// The look of `one-gate test` at what is not pushed is the same one.
@Test func theGateReadsTheCommitsOfAPushByAsManyProgramsHoweverManyTheyAre() throws {
  let gate = describedGate(describedStep("unit", "true"))
  func gitCalls(_ count: Int) throws -> Int {
    try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
      try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
      _ = try addCommits(count, last: madeUpToken, in: folder)
      let bin = "\(folder)/../bin"
      try write(
        [
          "git": """
          #!/bin/sh
          echo "$*" >>'\(bin)/calls'
          exec \(try programOnPath("git")) "$@"

          """
        ], in: bin)
      try makeExecutable("\(bin)/git")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      let ran = try oneGate("test", in: folder, environment: ["PATH": "\(bin):\(path)"])
      #expect(ran.end == .exited(1), "\(ran.text.asOneLog)")
      #expect(
        ran.text.asOneLog.contains(", src/a.txt:1: a GitHub token\n"),
        "\(ran.text.asOneLog)")
      return try String(contentsOfFile: "\(bin)/calls", encoding: .utf8)
        .split(separator: "\n").count
    }
  }
  #expect(try gitCalls(40) == gitCalls(2))
}

/// The most memory held, in bytes, by a look at `count` commits, whose last adds a text of `megabytes`.
private func memoryHeld(by count: Int, endingInATextOf megabytes: Int) throws -> Int {
  try inRepository(["README.md": "a tool\n"]) { folder in
    var commits = try addCommits(count, in: folder)
    let block = String(
      repeating: String(repeating: "one two ", count: 127) + "a, b, c\n", count: 1024)
    let path = "\(folder)/data.txt"
    try Data().write(to: URL(fileURLWithPath: path))
    let file = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
    for _ in 0..<megabytes { try file.write(contentsOf: Data(block.utf8)) }
    try file.write(contentsOf: Data("\(madeUpToken)\n".utf8))
    try file.close()
    try commit("Data", in: folder)
    commits.append(try gitAnswer(["rev-parse", "HEAD"], in: folder))
    try write(["../ids": commits.map { "\($0)\n" }.joined()], in: folder)
    let ran = try attempt(
      [
        "sh", "-c", "exec \"$@\" <../ids", "sh", try besideTheTests("interrupted-gate"),
        "memory-of-one-gate", "private-names", "--commit", "--stdin",
      ], in: folder)
    let text = ran.text.asOneLog
    try #require(ran.end == .exited(66), "\(text)")
    try #require(
      text.contains(" key: data.txt:\(megabytes * 1024 + 1): a GitHub token\n"), "\(text)")
    let held = try #require(text.components(separatedBy: "held at most ").last)
    return try #require(Int(held.trimmingCharacters(in: .newlines)), "\(text)")
  }
}

/// Of each commit its id is held, and of what it adds nothing: 40 MB more in one, or 9000 commits more, cost less than a
/// quarter of 40 MB.
@Test func theMemoryOfALookAtManyCommitsFollowsNeitherTheirNumberNorTheirSize() throws {
  let few = try memoryHeld(by: 1000, endingInATextOf: 1)
  let long = try memoryHeld(by: 1000, endingInATextOf: 41)
  let many = try memoryHeld(by: 10_000, endingInATextOf: 1)
  #expect(long - few < 10_000_000, "\(few) bytes, then \(long)")
  #expect(many - few < 10_000_000, "\(few) bytes, then \(many)")
}
