import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

@Test func theRunIsAllWhenAskedForAndTheTestsOwnWordsAreGivenBackInTheirOrder() throws {
  let changed = try Run.askedWithWords(by: [], gate: "Gate")
  #expect(changed.asked.run == .changed(gate: "Gate"))
  #expect(changed.words == [])
  let all = try Run.askedWithWords(by: ["android", "--all", "server"], gate: "Gate")
  #expect(all.asked.run == .all)
  #expect(all.words == ["android", "server"])
  #expect(all.asked == Asked(run: .all))
  #expect(try Run.askedWithWords(by: ["--all", "--give-way"], gate: "Gate").asked.givesWay)
  // a run of the changed steps is an agent's, who waits for it
  #expect(throws: Refused.self) { try Run.askedWithWords(by: ["--give-way"], gate: "Gate") }
  let refused = #expect(throws: Refused.self) { try Run.askedWithWords(by: ["--al"], gate: "Gate") }
  #expect(
    refused?.description
      == "gate test takes no --al: --all runs every step (gate test --all), and with none the steps that read a "
      + "change run (gate test)")
}

private final class Said {
  var lines: [Line] = []
  var ran: [String] = []
}

private func gate(_ arguments: [String], test: TestCommand = TestCommand { _ in [] }, _ said: Said)
  -> Int32
{
  let commands = [
    Command("generate") { _, _ in said.ran.append("generate") },
    Command("server-test", words: ["<filter>"]) { words, _ in
      said.ran.append("server-test \(words[0])")
    },
    Command("release-smoke", flags: ["--in-debian"]) { _, flags in
      said.ran.append("release-smoke \(flags["--in-debian"])")
    },
    Command("broken") { _, _ in throw Refused("it broke") },
  ]
  return gateRun(arguments, on: [.linux, .macOS], test: test, commands: commands) {
    said.lines.append($0)
  }
}

private let usage =
  "the gate's commands are gate test [--all [--give-way] [--note]], gate format, gate gradle <folder> <Gradle's words>, gate passed [<commit>], gate reads [--give-way], "
  + "gate shipped <folder>, gate simulator <device> <newest|version> -- <program> <words, one holding {udid}>, gate standard, gate systems, gate times, gate generate, gate server-test <filter>, gate release-smoke [--in-debian], gate broken"

/// gate with no word lists the commands: each of OneGate's own, which a gate's may not be named as, and no other,
/// before the gate's own.
@Test func theUsageNamesEachOfOneGatesCommandsFirst() {
  let said = Said()
  #expect(gate([], said) == 1)
  let line =
    said.lines.map { line in
      switch line {
      case .passed(let text), .failed(let text): text
      }
    }.last ?? ""
  let named =
    line.components(separatedBy: "the gate's commands are gate ").last?
    .components(separatedBy: ", gate ").map { String($0.prefix { $0 != " " }) } ?? []
  #expect(Array(named.prefix(ownCommands.count)).sorted() == ownCommands, "\(line)")
  #expect(
    Array(named.dropFirst(ownCommands.count)) == [
      "generate", "server-test", "release-smoke", "broken",
    ])
}

@Test func aCommandRunsWithTheWordsAndFlagsItTakes() {
  let said = Said()
  #expect(gate(["generate"], said) == 0)
  #expect(gate(["server-test", "Store"], said) == 0)
  #expect(gate(["release-smoke"], said) == 0)
  #expect(gate(["release-smoke", "--in-debian"], said) == 0)
  #expect(
    said.ran == [
      "generate", "server-test Store", "release-smoke false", "release-smoke true",
    ])
  #expect(said.lines.isEmpty)
}

@Test func aWordTheGateDoesNotTakeIsRefusedWithEveryCommandsUsage() {
  let said = Said()
  #expect(gate([], said) == 1)
  #expect(gate(["fomat"], said) == 1)
  #expect(gate(["generate", "x"], said) == 1)
  #expect(gate(["format", "x"], said) == 1)
  #expect(gate(["server-test"], said) == 1)
  #expect(gate(["release-smoke", "--in-debain"], said) == 1)
  #expect(gate(["test", "x"], said) == 1)
  #expect(gate(["server-test", ""], said) == 1)
  #expect(gate(["server-test", "--x"], said) == 1)
  #expect(gate(["release-smoke", "--in-debian", "--in-debian"], said) == 1)
  #expect(gate(["broken"], said) == 1)
  #expect(gate(["shipped"], said) == 1)
  #expect(gate(["shipped", "out"], said) == 1)
  #expect(said.ran.isEmpty)
  #expect(
    said.lines == [
      .failed("gate: \(usage)"),
      .failed(
        "gate: the gate has no command fomat with the OneGate it pins, \(oneGateVersion); one a later OneGate has needs that "
          + "version in Gate/Package.swift: \(usage)"),
      .failed("gate: gate generate takes no word: \(usage)"),
      .failed("gate: gate format takes no x: \(usage)"),
      .failed("gate: gate server-test takes <filter>: \(usage)"),
      .failed("gate: gate release-smoke takes [--in-debian]: \(usage)"),
      .failed("gate: gate test takes no x: \(usage)"),
      .failed("gate: gate server-test takes no empty word: \(usage)"),
      // a word that starts with -- is a flag, so a value cannot
      .failed("gate: gate server-test takes <filter>: \(usage)"),
      .failed("gate: gate release-smoke takes [--in-debian]: \(usage)"),
      .failed("gate: it broke"),
      .failed("gate: gate shipped takes the folder to copy the shipped files into: \(usage)"),
      // the gate runs from the repository's root, so a folder of the caller's is written whole
      .failed(
        "gate: gate shipped takes the folder as an absolute path, as the gate runs from the repository's root: "
          + "gate shipped \"$PWD/out\""),
    ])
}

private let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux

@Test func aTestOnASystemTheGateDoesNotNameIsRefused() {
  for (systems, part, says) in [
    ([], Part("p") { _ in }, "gateMain(on:) names no system"),
    ([other], Part("p") { _ in }, "the gate runs on \(other.rawValue) alone"),
    // else a commit would pass with the part run nowhere
    ([.current], Part("p", on: other) { _ in }, "the part p is left to \(other.rawValue), where"),
  ] {
    var said: [Line] = []
    let test = TestCommand { _ in [part] }
    #expect(gateRun(["test"], on: systems, test: test, commands: []) { said.append($0) } == 1)
    #expect(said.last.map { "\($0)".contains(says) } == true, "\(said)")
  }
}

/// A note tells of the whole gate, so a word that picks among its parts has no place beside it; one it needs has.
@Test func aNoteOfPickedPartsIsRefused() {
  let picks = TestCommand(words: ["<mac host>", "[server|android]…"]) { _ in
    throw Refused("the parts were asked")
  }
  for (words, says) in [
    (["mini"], "the parts were asked"), (["mini", "server"], "takes no server"),
  ] {
    let said = Said()
    #expect(gate(["test", "--all", "--note"] + words, test: picks, said) == 1)
    #expect(said.lines.last.map { "\($0)".contains(says) } == true, "\(said.lines)")
  }
}

@Test func aTestWithWordsOfItsOwnIsGivenThemAndItsUsageNamesThem() {
  let said = Said()
  let test = TestCommand(words: ["<mac host>"]) { words in
    guard words.count == 1 else { throw Refused("want one Mac") }
    said.ran.append("test \(words[0])")
    throw Refused("stopped before the run")
  }
  #expect(gate(["test", "--all", "mini"], test: test, said) == 1)
  #expect(said.ran == ["test mini"])
  #expect(gate(["test", "mini", "air"], test: test, said) == 1)
  let usage =
    "the gate's commands are gate test [--all [--give-way] [--note]] <mac host>, gate format, gate gradle <folder> <Gradle's words>, gate passed [<commit>], gate reads [--give-way] <mac host>, "
    + "gate shipped <folder>, gate simulator <device> <newest|version> -- <program> <words, one holding {udid}>, gate standard, gate systems, gate times, gate generate, gate server-test <filter>, gate release-smoke [--in-debian], "
    + "gate broken"
  #expect(
    said.lines == [
      .failed("gate: stopped before the run: \(usage)"), .failed("gate: want one Mac: \(usage)"),
    ])
}

@Test func aFlagReadThatTheCommandDoesNotDeclareStopsTheGate() async {
  await #expect(processExitsWith: .failure) {
    let flags = Flags(given: [], declared: ["--in-debian"])
    _ = flags["--in-debain"]
  }
}

@Test func commandsNamedAsOneGatesTwiceOrWithAFlagWithoutDashesAreRefused() {
  let reserved =
    "which is OneGate's own (gate format, gate gradle, gate passed, gate reads, gate shipped, gate simulator, gate standard, "
    + "gate systems, gate test, gate times), a flag's or none: name it another way; gate passed asks whether a commit passed on every system, and "
    + "recordedPass(of:repository:commit:) whether parts passed on this one; gate format lays out "
    + "every language the standard checks, so a command that did that alone goes"
  for (commands, refusal) in [
    (
      [Command("test-main") { _, _ in }],
      "a command of the gate is named \"test-main\", which the gate launcher owns and handles before any repository's "
        + "gate runs, so it would never be reached: name it another way"
    ),
    (
      [Command("test") { _, _ in }],
      "a command of the gate is named \"test\", \(reserved)"
    ),
    (
      [Command("format") { _, _ in }],
      "a command of the gate is named \"format\", \(reserved)"
    ),
    (
      [Command("a") { _, _ in }, Command("a") { _, _ in }],
      "two commands of the gate are named a: name each once"
    ),
    (
      [Command("-a") { _, _ in }],
      "a command of the gate is named \"-a\", \(reserved)"
    ),
    (
      [Command("") { _, _ in }],
      "a command of the gate is named \"\", \(reserved)"
    ),
    (
      [Command("a", flags: ["x"]) { _, _ in }],
      "the flag x of a command of the gate does not start with --: write it --x"
    ),
  ] {
    var lines: [Line] = []
    #expect(
      gateRun(["a"], on: [.linux], test: TestCommand { _ in [] }, commands: commands) {
        lines.append($0)
      } == 1)
    #expect(lines == [.failed("gate: \(refusal)")])
  }
}

@Test func gateTestBuildsAndRunsTheGatesOwnTestsFirstInEveryRun() throws {
  try inRepository([
    "Gate/Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let strict: [SwiftSetting] = [
      .treatAllWarnings(as: .error), .enableUpcomingFeature("ExistentialAny"),
      .enableUpcomingFeature("MemberImportVisibility"),
      .enableUpcomingFeature("InternalImportsByDefault"), .strictMemorySafety(),
    ]

    let package = Package(
      name: "Gate", platforms: [.macOS(.v26)],
      targets: [.testTarget(name: "GateTests", swiftSettings: strict)])

    """,
    "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
    ".gitignore": ".build/\n",
  ]) { folder in
    let part = Part("p") { (steps) throws(PartStopped) in try steps.step("a", reads: ["Gate"]) {} }
    func gate(
      _ words: [String], on systems: [GateSystem] = [.linux, .macOS], inAContainer: Bool = true
    ) -> (status: Int32, lines: [Line]) {
      var lines: [Line] = []
      let status = gateRun(
        words, on: systems, test: TestCommand { _ in [part] }, commands: [],
        repository: folder, inAContainer: inAContainer
      ) {
        lines.append($0)
      }
      return (status, lines)
    }
    // after the standard, which is met before anything is built
    func testsRanFirst(_ lines: [Line]) -> Bool {
      guard lines.count > 1, case .passed(let first) = lines[1] else { return false }
      return first.hasPrefix("gate: its own tests passed")
    }
    // built by the gate, as gate builds the program alone; on a changed run, on --all, and on a tree that passed
    for words in [["test"], ["test", "--all"], ["test", "--all"]] {
      let (status, lines) = gate(words)
      #expect(status == 0)
      #expect(testsRanFirst(lines), "\(words): \(lines)")
    }
    let again = gate(["test", "--all"]).lines
    #expect(again.last.map { "\($0)".contains("so nothing ran") } == true)
    // their pass is recorded for the gate folder's tree, which nothing changed
    #expect(
      again.prefix(2) == [
        .passed("gate: the files met the standard as they are, so it was not checked again"),
        .passed("gate: its own tests passed for Gate/ as it is, so they did not run again"),
      ])

    // noted on origin, which gate passed asks
    let origin = "\(folder)/../origin"
    try git(["init", "--quiet", "--bare", origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    // the commit stands on origin: a first push would publish it, and its message has no trailers
    try git(["push", "--quiet", "origin", "main"], in: folder)
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: folder)
    }
    #expect(gate(["passed"], on: [.current]).status == 1)
    let noted = gate(["test", "--all", "--note"], on: [.current])
    #expect(noted.status == 0, "\(noted.lines)")
    #expect(gate(["passed"], on: [.current]).status == 0)
    #expect(gate(["passed", "HEAD"]).status == 1)
    #expect(gate(["systems"]).lines == [.passed("Linux macOS")])
    try FileManager.default.removeItem(atPath: origin)
    #expect(gate(["test", "--all", "--note"], on: [.current]).status == passedWithNoNote)

    // a commit a push would publish is refused a message whose trailers git does not read
    try git(["init", "--quiet", "--bare", origin], in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try write(["notes.md": "a\n"], in: folder)
    try commit("Notes\n\nA body run into them.\nGate: none\nUntested: none", in: folder)
    let untrailed = gate(["test"])
    #expect(untrailed.status == 1)
    #expect(
      untrailed.lines.contains {
        guard case .failed(let said) = $0 else { return false }
        return said.contains("Notes: git reads no Gate: and Untested: trailer in its message")
      }, "\(untrailed.lines)")
    try git(["reset", "--quiet", "--hard", "HEAD~1"], in: folder)

    // work beside a plan not reviewed is refused outside a container, and looked for by the gate that starts one
    try write(["plans/20261218-a.md": "# A\n"], in: folder)
    try commit("Plan\n\nGate: none\nUntested: none", in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try write(["src.txt": "a\n"], in: folder)
    let held = gate(["test"], inAContainer: false)
    #expect(held.status == 1)
    #expect(
      held.lines.contains {
        guard case .failed(let said) = $0 else { return false }
        return said.contains("plans/20261218-a.md, added by commit ")
      }, "\(held.lines)")
    #expect(
      gate(["test"]).lines.contains(
        .passed("gate: the plans' reviews were looked for by the gate that started this container"))
    )
    try FileManager.default.removeItem(atPath: "\(folder)/src.txt")
    try git(["rm", "--quiet", "plans/20261218-a.md"], in: folder)
    try commit("Done\n\nGate: none\nUntested: none", in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["update-ref", "-d", "refs/remotes/origin/main"], in: folder)
    try FileManager.default.removeItem(atPath: origin)

    // a test changed since the last build is built again, not run as it was
    try write(
      [
        "Gate/Tests/GateTests/GateTests.swift":
          "import Testing\n\n@Test func checks() { #expect(Bool(false)) }\n"
      ], in: folder)
    let (status, lines) = gate(["test", "--all"])
    #expect(status == 1)
    guard case .failed(let refusal) = lines.last else {
      Issue.record("the gate's tests passed: \(lines)")
      return
    }
    #expect(refusal.hasSuffix("the gate's own tests failed, so no part ran: mend the gate first"))
    #expect(lines.count == 2)
  }
}

/// The files held to the standard with the gate's own settings, and nothing else run: a mend's next look in seconds.
@Test func gateStandardHoldsTheFilesToTheStandardAloneWithTheGatesSettings() throws {
  try inRepository(["old.sh": "echo  'laid out otherwise'\n"]) { folder in
    let kept = try sha256(of: "\(folder)/old.sh")
    var partsMade = 0
    func gate(_ words: [String], frozen: [String: String]) -> (status: Int32, lines: [Line]) {
      var lines: [Line] = []
      let status = gateRun(
        words, on: [.linux, .macOS], frozen: frozen,
        test: TestCommand { _ in
          partsMade += 1
          return []
        }, commands: [], repository: folder
      ) { lines.append($0) }
      return (status, lines)
    }
    let off = gate(["standard"], frozen: [:])
    #expect(off.status == 1)
    guard case .failed(let refusal)? = off.lines.last else {
      Issue.record("gate standard refused nothing: \(off.lines)")
      return
    }
    #expect(refusal.contains("old.sh"), "\(refusal)")
    // the file frozen, as gateMain(frozen:) gives it, the standard holds it to nothing else
    let met = gate(["standard"], frozen: ["old.sh": kept])
    #expect(met.status == 0, "\(met.lines)")
    guard met.lines.count == 1, case .passed(let passed)? = met.lines.first else {
      Issue.record("gate standard said other than its pass: \(met.lines)")
      return
    }
    #expect(passed.hasPrefix("gate: the files meet the standard ("), "\(passed)")
    #expect(partsMade == 0)
    let word = gate(["standard", "old.sh"], frozen: [:])
    #expect(word.status == 1)
    guard case .failed(let usage)? = word.lines.first else {
      Issue.record("gate standard took a word: \(word.lines)")
      return
    }
    #expect(
      usage.hasPrefix("gate: gate standard takes no old.sh: the gate's commands are"), "\(usage)")
  }
}
