import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Node, as a program that prints what the file `version` beside the repository holds, which no step reads.
private func node(in folder: String) -> ToolOfAStep {
  ToolOfAStep(.node, for: .nodeTest, askedBy: ["cat", "../version"], environment: [:], in: nil)
}

private func run(in folder: String, node version: String, _ run: Run = .changed) throws -> [Line] {
  try version.write(
    toFile: "\(folderHolding(folder))/version", atomically: true, encoding: .utf8)
  return OneGateTests.run(in: folder, with: node(in: folder), run)
}

/// The step `web`, for which OneGate starts `tool`, and `other`, for which it starts none.
private func run(
  in folder: String, with tool: ToolOfAStep, _ run: Run = .changed, failing: Bool = false
) -> [Line] {
  let part = Part("p", kinds: [.nodeTest, .run], tools: [tool]) { (steps) throws(PartStopped) in
    try steps.step("web", of: [.nodeTest], with: [tool], reads: ["a"]) {
      if failing { throw Refused("no node") }
    }
    try steps.step("other", of: [.run], with: [], reads: ["a"]) {}
  }
  var said: [Line] = []
  _ = runGate([part], repository: folder, run: run) { said.append(withoutTheMachine($0)) }
  return said
}

/// As the line is told: its description would have each ' escaped.
private func words(of line: Line) -> String {
  switch line {
  case .passed(let text), .failed(let text): text
  }
}

private let runsWithAnother =
  "p: web runs again, though nothing it reads changed since it passed by OneGate \(oneGateVersion), as it ran with "
  + "node-test's node v22.1.0, and node-test's node v24.0.0 runs here (said of the first step alone that runs for it)"

@Test func aStepRunsAgainWithAnotherVersionOfTheToolOneGateStartsForIt() throws {
  try inRepository(["a": "1"]) { folder in
    _ = try run(in: folder, node: "v22.1.0\n")
    let skipped = Line.passed("p: skipped web other")
    #expect(try run(in: folder, node: "v22.1.0\n").contains(skipped))
    let again = try run(in: folder, node: "v24.0.0\n")
    #expect(again.contains(.passed(runsWithAnother)), "\(again)")
    #expect(again.contains(.passed("p: passed web; skipped other")), "\(again)")
    // the pass by the one before is kept, as a machine may go back to it
    #expect(try run(in: folder, node: "v22.1.0\n").contains(skipped))
  }
}

/// Where the image of a whole run has another than the machine, each run after says so, its steps skipped by their own
/// passes or not.
@Test func aRunNamesTheToolForWhichNoCommitsPassServesEachStep() throws {
  try inRepository(["a": "1"]) { folder in
    _ = try run(in: folder, node: "v22.1.0\n", .all)
    let commit = try gitAnswer(["rev-parse", "HEAD"], in: folder).prefix(12)
    try write(["b": "1"], in: folder)
    let noCommit =
      " by the tools of now, the last one before being \(commit), by OneGate \(oneGateVersion) (it ran with "
      + "node-test's node v22.1.0, and node-test's node v24.0.0 runs here)"
    for ran in ["p: passed web; skipped other", "p: skipped web other"] {
      let said = try run(in: folder, node: "v24.0.0\n")
      #expect(said.contains(.passed(ran)), "\(said)")
      #expect(
        words(of: try #require(said.first)).contains("on this system\(noCommit): a step goes"),
        "\(said)")
      #expect(words(of: try #require(said.last)).contains(noCommit), "\(said)")
    }
  }
}

/// Gradle starts the Java of `JAVA_HOME` and detekt the one of the PATH. Once Gradle's is the one that detekt had, a pass that
/// names the two alike would have the Gradle step skipped, which never passed with it.
@Test func aCommitsPassServesAStepByTheToolOfItsOwnKindOfStepAlone() throws {
  try inRepository(["a": "1"]) { folder in
    let kinds: [(step: String, kind: KindOfAStep)] = [("unit", .gradleTest), ("lint", .detekt)]
    func run(_ run: Run, gradleOn version: String) throws -> [Line] {
      for (kind, java) in [(KindOfAStep.gradleTest, version), (.detekt, "21.0.9")] {
        try write(
          ["\(kind)": "openjdk version \"\(java)\" 2025-10-21\n"], in: folderHolding(folder))
      }
      @Sendable func java(_ kind: KindOfAStep) -> ToolOfAStep {
        ToolOfAStep(.java, for: kind, askedBy: ["cat", "../\(kind)"], environment: [:], in: nil)
      }
      let part = Part("p", kinds: Set(kinds.map(\.kind)), tools: Set(kinds.map { java($0.kind) })) {
        (steps) throws(PartStopped) in
        for (step, kind) in kinds {
          try steps.step(step, of: [kind], with: [java(kind)], reads: ["a"]) {}
        }
      }
      var said: [Line] = []
      _ = runGate([part], repository: folder, run: run) { said.append(withoutTheMachine($0)) }
      return said
    }
    _ = try run(.all, gradleOn: "17.0.9")
    try FileManager.default.removeItem(atPath: "\(folder)/.git/gate-records/steps")
    try write(["b": "1"], in: folder)
    try commit("what no step reads", in: folder)
    let said = try run(.changed, gradleOn: "21.0.9")
    #expect(said.contains(.passed("p: passed unit; skipped lint")), "\(said)")
    #expect(
      said.map(words(of:)).joined().contains(
        "it ran with gradle-test's java 17.0.9, and gradle-test's java 21.0.9 runs here"), "\(said)"
    )
  }
}

/// Two steps of one kind may start two, each by a `JAVA_HOME` of its own: what a pass names of theirs is told, one that runs
/// here among it.
@Test func aPassThatNamesOneOfTheTwoToolsOfAKindIsToldByTheOneItNames() {
  let here = ToolsHere(known: ["gradle-test's java 17.0.9", "gradle-test's java 21.0.9"])
  #expect(
    here.differences(from: ["gradle-test's java 21.0.9", "detekt's java 17.0.9"]) == [
      "it ran with gradle-test's java 21.0.9 alone, and gradle-test's java 17.0.9 runs here too"
    ])
  #expect(
    here.differences(from: ["detekt's java 17.0.9"]) == [
      "it names no gradle-test's java, and gradle-test's java 17.0.9 and gradle-test's java 21.0.9 run here"
    ])
}

@Test func theToolThatTwoKindsOfStepsStartIsAskedOnceAndNamedForEach() throws {
  try inFolder { folder in
    let words = ["sh", "-c", #"echo asked >>asked; echo 'openjdk version "21.0.9"'"#]
    let tools = [KindOfAStep.gradleTest, .gradleDetekt].map {
      ToolOfAStep(.java, for: $0, askedBy: words, environment: [:], in: nil)
    }
    let here = try VersionsOfTools(root: folder).here(Set(tools))
    #expect(here.written == ["gradle-detekt's java 21.0.9", "gradle-test's java 21.0.9"])
    #expect(try String(contentsOfFile: "\(folder)/asked", encoding: .utf8) == "asked\n")
  }
}

/// A whole run's pass, by which a step with no end of its own kept is skipped, names the tools too.
@Test func aCommitsPassServesAStepWithTheToolsItNamesAlone() throws {
  try inRepository(["a": "1"]) { folder in
    _ = try run(in: folder, node: "v22.1.0\n", .all)
    let records = "\(folder)/.git/gate-records"
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let line = try #require(try linesOfARecord("\(records)/\(tree)").last)
    #expect(line.hasSuffix(": p; run by node-test's node v22.1.0"), "\(line)")
    // the files are a run's of all already, whatever the machine's tools are by now
    #expect(
      try run(in: folder, node: "v24.0.0\n").contains { "\($0)".contains("already passed") })
    try FileManager.default.removeItem(atPath: "\(records)/steps")
    try write(["b": "1"], in: folder)
    try commit("what no step reads", in: folder)
    let again = try run(in: folder, node: "v24.0.0\n")
    #expect(again.contains(.passed(runsWithAnother)), "\(again)")
    #expect(again.contains(.passed("p: passed web; skipped other")), "\(again)")
    try FileManager.default.removeItem(atPath: "\(records)/steps")
    #expect(
      try run(in: folder, node: "v22.1.0\n").contains(.passed("p: skipped web other")))
  }
}

@Test func theLineOfAWholeRunsPassIsReadWithItsToolsAndWithWhatItLeft() throws {
  let on = "Linux, Swift 6.4.3, OneGate 0.1.2 (0123456789ab)"
  let tools: Set = [
    "detekt's java 21.0.9", "node-test's node v22.1.0", "xcodebuild-test's Xcode 26.0 17A324",
  ]
  for left in ["", "; left to macOS: app"] {
    let line = entry(of: ["a", "b"], on: on) + saidOfTools(tools) + left
    let read = try #require(LineOfAPass(line))
    #expect(read.tools == tools)
    #expect(read.names == "a b")
    #expect(isPass(line, of: entry(of: ["a", "b"], on: on)))
    #expect(!isPass(line, of: entry(of: ["a"], on: on)))
    #expect(leftToTheOther(in: line) == (left.isEmpty ? [] : ["app"]))
  }
  #expect(LineOfAPass(entry(of: ["a"], on: on))?.tools == [])
}

/// Each tool's own words, a Java's options told before them.
@Test func theVersionOfEachToolIsReadFromWhatItPrints() {
  let java = """
    Picked up JAVA_TOOL_OPTIONS: -Dx=1
    openjdk version "21.0.9" 2025-10-21
    OpenJDK Runtime Environment (build 21.0.9+10-1)
    """
  #expect(ToolOfAStep.version(of: .java, in: java) == "21.0.9")
  #expect(ToolOfAStep.version(of: .node, in: "v22.1.0\n") == "v22.1.0")
  let xcode = "Xcode 26.0\nBuild version 17A324\n"
  #expect(ToolOfAStep.version(of: .xcode, in: xcode) == "26.0 17A324")
  for name in [ToolOfAStep.Name.java, .node, .xcode] {
    #expect(ToolOfAStep.version(of: name, in: "The operation couldn't be completed.") == nil)
  }
}

private let notFound = ToolOfAStep(
  .node, for: .nodeTest, askedBy: ["no-such-node"], environment: [:], in: nil)

/// A shell that no login's file set up has no node on its PATH: nothing of the step changed, and it cannot run there.
@Test func aPassStandsWhereTheProgramOfItsToolIsNotFoundAndTheLineSaysBy() throws {
  try inRepository(["a": "1"]) { folder in
    _ = try run(in: folder, node: "v22.1.0\n", .all)
    try write(["b": "1"], in: folder)
    try commit("what no step reads", in: folder)
    let commit = String(try gitAnswer(["rev-parse", "HEAD~1"], in: folder).prefix(12))
    let goesBy =
      "; node-test's node is not found here, so it goes by the pass of node-test's node v22.1.0"
    let byItsOwn = run(in: folder, with: notFound)
    #expect(
      byItsOwn.contains(
        .passed(
          "p: web skipped: it passed for the files it reads, by OneGate \(oneGateVersion)\(goesBy)")
      ),
      "\(byItsOwn)")
    #expect("\(try #require(byItsOwn.last))".contains("1 commits since \(commit)"), "\(byItsOwn)")
    try FileManager.default.removeItem(atPath: "\(folder)/.git/gate-records/steps")
    let byTheCommits = run(in: folder, with: notFound)
    #expect(
      byTheCommits.contains(
        .passed(
          "p: web skipped: nothing it reads changed since \(commit), the last commit every step passed for, by OneGate "
            + "\(oneGateVersion)\(goesBy)")), "\(byTheCommits)")

    // one that has to run fails as ever, and until it passed, or a node is found that it passed with
    try write(["a": "2"], in: folder)
    for _ in 1...2 {
      let failed = run(in: folder, with: notFound, failing: true)
      #expect("\(failed)".contains("failed at p/web"), "\(failed)")
      #expect(!"\(failed)".contains("web skipped"), "\(failed)")
    }
  }
}

/// A run of the changed steps skips it by its pass all the same, and that says nothing of its reads.
@Test func aStepThatFailsWhereItsToolIsNotFoundIsNotSaidToReadTooFew() throws {
  try inRepository(["a": "1"]) { folder in
    _ = try run(in: folder, node: "v22.1.0\n", .all)
    try write(["b": "1"], in: folder)
    try commit("what no step reads", in: folder)
    let tooFew = "web reads none of the files changed since"
    let failed = run(in: folder, with: notFound, .all, failing: true)
    #expect("\(failed)".contains("failed at p/web"), "\(failed)")
    #expect(!"\(failed)".contains(tooFew), "\(failed)")
    // where it is found, the hint stands
    let found = run(in: folder, with: node(in: folder), .all, failing: true)
    #expect("\(found)".contains(tooFew), "\(found)")
  }
}

/// As where the program a step is `"under"` brings a node that the question does not find.
@Test func aStepThatPassesWithAToolThatIsNotFoundSaysThatItsPassServesNoLaterRun() throws {
  try inRepository(["a": "1"]) { folder in
    for _ in 1...2 {
      let said = run(in: folder, with: notFound)
      #expect(
        said.contains(
          .passed(
            "p: web: its pass serves no later run, as node-test's node is not found here, so with which version it passed is not known "
              + "(said of the first step alone)")), "\(said)")
      #expect("\(said)".contains("p: passed web"), "\(said)")
    }
  }
}

@Test(
  arguments: [
    (
      ["sh", "-c", "echo no such; echo version; exit 3"], [:],
      "ended with exit status 3, and printed: no such version"
    ),
    (["sh", "-c", "echo words"], [:], "ended well and named no version, and printed: words"),
    (["true"], [:], "ended well and named no version, and printed nothing"),
    (["node", "--version"], ["PATH": "{folder}/bin"], "the step gives it {folder} by a variable"),
    (["{udid}/java", "-version"], [:], "the step gives it {udid} by a variable"),
  ] as [([String], [String: String], String)])
func aPassWithAToolOfNoKnownVersionServesNoLaterRunAndTheLineSaysWhy(
  words: [String], environment: [String: String], why: String
) throws {
  try inRepository(["a": "1"]) { folder in
    let unknown = ToolOfAStep(
      .node, for: .nodeTest, askedBy: words, environment: environment, in: nil)
    for each in [Run.all, .changed, .changed] {
      // a run of all for the same files is asked for nothing twice
      try write(["b": "\(UUID())"], in: folder)
      let said = run(in: folder, with: unknown, each)
      let lines = said.map(words(of:)).filter {
        $0.contains("the version of node-test's node is not known: ")
      }
      #expect(lines.count == 1, "\(said)")
      #expect(lines.first?.contains(why) == true, "\(lines)")
      #expect("\(said)".contains("p: web passed"), "\(said)")
    }
    let record = try String(
      contentsOfFile: "\(folder)/.git/gate-records/steps/p/web", encoding: .utf8)
    #expect(record.contains(", node-test's node unknown, "), "\(record)")
    // and none once a version is known
    let known = try run(in: folder, node: "v24.0.0\n")
    #expect(
      known.map(words(of:)).joined().contains(
        "it ran with node-test's node, whose version was not known, and node-test's node v24.0.0 runs here"
      ),
      "\(known)")
    #expect("\(known)".contains("p: web passed"), "\(known)")
  }
}

@Test func whatIsFoundByItsPathAloneIsNotFoundWhereNoFileIs() throws {
  let java = ToolOfAStep(
    .java, for: .detekt, askedBy: ["/no/bin/java", "-version"], environment: [:], in: nil)
  let here = try VersionsOfTools(root: "/").here([java, notFound])
  #expect(here.notFound == ["detekt's java", "node-test's node"])
  #expect(here.written == ["detekt's java unknown", "node-test's node unknown"])
}
