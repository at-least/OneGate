import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Node, as a program that prints what the file `version` beside the repository holds, which no step reads.
private func node(in folder: String) -> ToolOfAStep {
  ToolOfAStep(.node, for: "p/web", askedBy: ["cat", "../version"], environment: [:], in: nil)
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
  + "p/web's node v22.1.0, and v24.0.0 runs here (said of the first step alone that runs for it)"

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
      + "p/web's node v22.1.0, and v24.0.0 runs here)"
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

/// Two steps of one kind may start two, as each by a folder or a `JAVA_HOME` of its own. Once the first one's is the one that
/// the second had, a pass that names the two alike would have the first skipped, which never passed with it.
@Test func aCommitsPassServesAStepByTheToolThatWasStartedForItAlone() throws {
  try inRepository(["a": "1"]) { folder in
    func run(_ run: Run, siteOn version: String) throws -> [Line] {
      try write(["site": "\(version)\n", "docs": "v24.0.0\n"], in: folderHolding(folder))
      @Sendable func node(_ step: String) -> ToolOfAStep {
        ToolOfAStep(
          .node, for: "p/\(step)", askedBy: ["cat", "../\(step)"], environment: [:], in: nil)
      }
      let part = Part("p", kinds: [.nodeTest], tools: [node("site"), node("docs")]) {
        (steps) throws(PartStopped) in
        for step in ["site", "docs"] {
          try steps.step(step, of: [.nodeTest], with: [node(step)], reads: ["a"]) {}
        }
      }
      var said: [Line] = []
      _ = runGate([part], repository: folder, run: run) { said.append(withoutTheMachine($0)) }
      return said
    }
    _ = try run(.all, siteOn: "v22.1.0")
    try FileManager.default.removeItem(atPath: "\(folder)/.git/gate-records/steps")
    try write(["b": "1"], in: folder)
    try commit("what no step reads", in: folder)
    let said = try run(.changed, siteOn: "v24.0.0")
    #expect(said.contains(.passed("p: passed site; skipped docs")), "\(said)")
    #expect(
      said.map(words(of:)).joined().contains(
        "it ran with p/site's node v22.1.0, and v24.0.0 runs here"), "\(said)")
  }
}

@Test func whatDiffersOfAPassIsToldOfEachToolByWhatThePassNames() {
  let here = ToolsHere(
    known: ["p/a's java": "21.0.9", "p/b's Xcode": "26.0 17A324", "p/c's node": "v24.0.0"],
    notFound: ["p/d's node", "p/e's node"])
  #expect(
    here.differences(from: [
      "p/a's java 21.0.9", "p/b's Xcode 26.0 17A300", "p/c's node unknown", "p/d's node v22.1.0",
    ]) == [
      "it ran with p/b's Xcode 26.0 17A300, and 26.0 17A324 runs here",
      "it ran with p/c's node of a version not known, and v24.0.0 runs here",
      "it names no version of p/e's node, and none is found here",
    ])
}

@Test func theToolThatTwoStepsStartAlikeIsAskedOnceAndNamedForEach() throws {
  try inFolder { folder in
    let words = ["sh", "-c", #"echo asked >>asked; echo 'openjdk version "21.0.9"'"#]
    let tools = ["p/unit", "p/lint"].map {
      ToolOfAStep(.java, for: $0, askedBy: words, environment: [:], in: nil)
    }
    let here = try VersionsOfTools(root: folder).here(Set(tools))
    #expect(here.written == ["p/lint's java 21.0.9", "p/unit's java 21.0.9"])
    #expect(try String(contentsOfFile: "\(folder)/asked", encoding: .utf8) == "asked\n")
  }
}

@Test func whyTheVersionOfEachOfTwoUnknownToolsIsNotKnownIsKept() throws {
  let tools = ["one", "two"].map {
    ToolOfAStep(.node, for: "p/\($0)", askedBy: ["echo", $0], environment: [:], in: nil)
  }
  let unknown = try VersionsOfTools(root: "/").here(Set(tools)).unknown
  for name in ["one", "two"] {
    #expect(
      unknown["p/\(name)'s node"]?.hasSuffix("named no version, and printed: \(name)") == true,
      "\(unknown)")
  }
}

/// The line is one word given to git as it notes the pass, and is read of each of many commits.
@Test func theLineOfAPassNamesNoMoreToolsThanItsBoundAndOneLeftOutServesNoStep() throws {
  try inRepository(["a": "1"]) { folder in
    func node(_ step: String) -> ToolOfAStep {
      ToolOfAStep(
        .node, for: "p/\(step)", askedBy: ["echo", "v22.1.0"], environment: [:], in: nil)
    }
    let (first, last) = (node("a"), node("z"))
    let part = Part(
      "p", kinds: [.nodeTest], tools: Set((1...2000).map { node("m\($0)") } + [first, last])
    ) { (steps) throws(PartStopped) in
      try steps.step("a", of: [.nodeTest], with: [first], reads: ["a"]) {}
      try steps.step("z", of: [.nodeTest], with: [last], reads: ["a"]) {}
    }
    func run(_ run: Run) -> [Line] {
      var said: [Line] = []
      _ = runGate([part], repository: folder, run: run) { said.append(withoutTheMachine($0)) }
      return said
    }
    let all = run(.all)
    #expect(
      all.map(words(of:)).contains { $0.contains(" of the 2002 tools its steps ran with, as") },
      "\(all)")
    let records = "\(folder)/.git/gate-records"
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let line = try #require(try linesOfARecord("\(records)/\(tree)").last)
    #expect(line.utf8.count < bytesOfToolsAtMost + 1000)
    #expect(line.utf8.count > bytesOfToolsAtMost)
    try FileManager.default.removeItem(atPath: "\(records)/steps")
    try write(["b": "1"], in: folder)
    try commit("what no step reads", in: folder)
    let changed = run(.changed)
    #expect(changed.contains(.passed("p: passed z; skipped a")), "\(changed)")
    // of which the first line tells the first alone
    let said = words(of: try #require(changed.first))
    #expect(
      said.contains(#/\(it names no version of [^;]*; [^;]*; [^;]*; and so of \d+ more\)/#),
      "\(said)")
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
    #expect(line.hasSuffix(": p; run by p/web's node v22.1.0"), "\(line)")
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
    "a/lint's java 21.0.9", "a/web's node v22.1.0", "b/app's Xcode 26.0 17A324",
  ]
  for left in ["", "; left to macOS: app"] {
    let line = entry(of: ["a", "b"], on: on) + saidOfTools(tools).said + left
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
  .node, for: "p/web", askedBy: ["no-such-node"], environment: [:], in: nil)

/// A shell that no login's file set up has no node on its PATH: nothing of the step changed, and it cannot run there.
@Test func aPassStandsWhereTheProgramOfItsToolIsNotFoundAndTheLineSaysBy() throws {
  try inRepository(["a": "1"]) { folder in
    _ = try run(in: folder, node: "v22.1.0\n", .all)
    try write(["b": "1"], in: folder)
    try commit("what no step reads", in: folder)
    let commit = String(try gitAnswer(["rev-parse", "HEAD~1"], in: folder).prefix(12))
    let goesBy =
      "; p/web's node is not found here, so it goes by the pass with v22.1.0"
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
            "p: web: its pass serves no later run, as p/web's node is not found here, so with which version it passed is not known "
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
      .node, for: "p/web", askedBy: words, environment: environment, in: nil)
    for each in [Run.all, .changed, .changed] {
      // a run of all for the same files is asked for nothing twice
      try write(["b": "\(UUID())"], in: folder)
      let said = run(in: folder, with: unknown, each)
      let lines = said.map(words(of:)).filter {
        $0.contains("the version of p/web's node is not known: ")
      }
      #expect(lines.count == 1, "\(said)")
      #expect(lines.first?.contains(why) == true, "\(lines)")
      #expect("\(said)".contains("p: web passed"), "\(said)")
    }
    let record = try String(
      contentsOfFile: "\(folder)/.git/gate-records/steps/p/web", encoding: .utf8)
    #expect(record.contains(", p/web's node unknown, "), "\(record)")
    // and none once a version is known
    let known = try run(in: folder, node: "v24.0.0\n")
    #expect(
      known.map(words(of:)).joined().contains(
        "it ran with p/web's node of a version not known, and v24.0.0 runs here"
      ),
      "\(known)")
    #expect("\(known)".contains("p: web passed"), "\(known)")
  }
}

@Test func whatIsFoundByItsPathAloneIsNotFoundWhereNoFileIs() throws {
  let java = ToolOfAStep(
    .java, for: "p/lint", askedBy: ["/no/bin/java", "-version"], environment: [:], in: nil)
  let here = try VersionsOfTools(root: "/").here([java, notFound])
  #expect(here.notFound == ["p/lint's java", "p/web's node"])
  #expect(here.written == ["p/lint's java unknown", "p/web's node unknown"])
}

/// The container of a whole run has a Swift and a Java of its own, by whose versions no pass there serves a step here.
@Test(arguments: [
  ("Linux, Swift 6.4.4", "21.0.9"), ("Linux, Swift 6.4.3", "25.0.1"),
  ("Linux, Swift 6.4.4", "25.0.1"),
])
func aStepThatFailedInTheContainerRunsHereWhateverSwiftAndJavaItHadThereUntilItPassed(
  on: String, java: String
) throws {
  let step = StepOfARecord(
    name: "p/unit", isACheck: false, kinds: [.gradleTest],
    tools: [
      ToolOfAStep(.java, for: "p/unit", askedBy: ["cat", "../java"], environment: [:], in: nil)
    ], paths: ["a"], says: "its words")
  func passes(in folder: String, on: String, java: String) throws -> StepPasses {
    try write(["java": "openjdk version \"\(java)\"\n"], in: folderHolding(folder))
    let repository = try Repository(holding: folder)
    return try StepPasses(
      of: try repository.writeTree().id, in: repository, on: on,
      asking: VersionsOfTools(root: folder), program: "0123456789ab", recordingPasses: true)
  }
  func ends(passed: Bool, in folder: String, on: String, java: String) throws {
    let its = try passes(in: folder, on: on, java: java)
    try its.note(step, passed: passed)
    _ = try its.record()
  }
  try inRepository(["a": "1"]) { here in
    func lastEndHere() throws -> Bool? {
      try passes(in: here, on: "Linux, Swift 6.4.3", java: "21.0.9").lastEnd(of: step)?.passed
    }
    try ends(passed: true, in: here, on: "Linux, Swift 6.4.3", java: "21.0.9")
    #expect(try lastEndHere() == true)
    try inRepository(["a": "1"]) { copy in
      try ends(passed: false, in: copy, on: on, java: java)
      let taken = try takeFailures(
        from: try Repository(holding: copy), into: try Repository(holding: here))
      #expect(taken == ["p/unit"])
    }
    #expect(try lastEndHere() == false)
    // a pass with neither these nor those it failed with ends nothing
    try ends(passed: true, in: here, on: "Linux, Swift 6.4.5", java: java)
    try ends(passed: true, in: here, on: on, java: "26.0.1")
    #expect(try lastEndHere() == false)
    try ends(passed: true, in: here, on: "Linux, Swift 6.4.3", java: "21.0.9")
    #expect(try lastEndHere() == true)
  }
}

private typealias VersionsOfAMachine = (swift: String, java: String)

/// A step that failed in the container for a service that was away would else run here for ever, where it passes in the
/// container alone. `none` is a Java that is not found.
@Test func aFailureIsEndedByALaterPassOfTheContainerWithTheToolsItCameWith() throws {
  let step = StepOfARecord(
    name: "p/unit", isACheck: false, kinds: [.gradleTest],
    tools: [
      ToolOfAStep(.java, for: "p/unit", askedBy: ["../java"], environment: [:], in: nil)
    ], paths: ["a"], says: "its words")
  func passes(in folder: String, with tools: VersionsOfAMachine) throws -> StepPasses {
    let java = "\(folderHolding(folder))/java"
    if tools.java == "none" {
      try? FileManager.default.removeItem(atPath: java)
    } else {
      try write(
        ["java": "#!/bin/sh\necho 'openjdk version \"\(tools.java)\"'\n"], in: folderHolding(folder)
      )
      try makeExecutable(java)
    }
    let repository = try Repository(holding: folder)
    return try StepPasses(
      of: try repository.writeTree().id, in: repository, on: "Linux, Swift \(tools.swift)",
      asking: VersionsOfTools(root: folder), program: "0123456789ab", recordingPasses: true)
  }
  func ends(passed: Bool, in folder: String, with tools: VersionsOfAMachine) throws {
    let its = try passes(in: folder, with: tools)
    try its.note(step, passed: passed)
    _ = try its.record()
  }

  func lastEnd(in here: String, with machine: VersionsOfAMachine) throws -> Bool? {
    try passes(in: here, with: machine).lastEnd(of: step)?.passed
  }

  /// The steps taken from a container in which the step ended so.
  func taken(passed: Bool, with tools: VersionsOfAMachine, into here: String) throws -> [String] {
    try inRepository(["a": "1"]) { copy in
      try ends(passed: passed, in: copy, with: tools)
      let (from, into) = (try Repository(holding: copy), try Repository(holding: here))
      return try passed
        ? takePassesThatEndAFailure(from: from, into: into) : takeFailures(from: from, into: into)
    }
  }
  let image = (swift: "6.4.4", java: "25.0.1")
  for machine in [(swift: "6.4.3", java: "21.0.9"), (swift: "6.4.4", java: "none")] {
    try inRepository(["a": "1"]) { here in
      // of a step with no failure here nothing is kept, however many runs pass
      #expect(try taken(passed: true, with: image, into: here) == [])
      #expect(try taken(passed: false, with: image, into: here) == ["p/unit"])
      #expect(try lastEnd(in: here, with: machine) == false)
      // one with others ends nothing
      #expect(try taken(passed: true, with: ("6.4.5", "25.0.1"), into: here) == [])
      #expect(try taken(passed: true, with: ("6.4.4", "25.0.2"), into: here) == [])
      #expect(try lastEnd(in: here, with: machine) == false)
      #expect(try taken(passed: true, with: image, into: here) == ["p/unit"])
      // the failure is over, and this machine has no pass
      #expect(try lastEnd(in: here, with: machine) == nil)
      #expect(try taken(passed: true, with: image, into: here) == [])
      // a later failure is one again
      #expect(try taken(passed: false, with: image, into: here) == ["p/unit"])
      #expect(try lastEnd(in: here, with: machine) == false)
      // what failed on this machine meanwhile is ended too where the tool was not found, and is this machine's where it was
      try ends(passed: false, in: here, with: machine)
      #expect(try taken(passed: true, with: image, into: here) == ["p/unit"])
      #expect(try lastEnd(in: here, with: machine) == (machine.java == "none" ? nil : false))
    }
  }
  // an older pass of this machine's for the same files counts again
  try inRepository(["a": "1"]) { here in
    let machine = (swift: "6.4.3", java: "21.0.9")
    try ends(passed: true, in: here, with: machine)
    #expect(try taken(passed: false, with: image, into: here) == ["p/unit"])
    #expect(try lastEnd(in: here, with: machine) == false)
    #expect(try taken(passed: true, with: image, into: here) == ["p/unit"])
    #expect(try lastEnd(in: here, with: machine) == true)
  }
}
