import Foundation
import OneGateFixtures
import Testing

@testable import OneGateSteps

/// The table of counts where each is given, and `run`'s two may be raised, that of its kind for what `sha256` stands for.
private func counts(everyStep: Int = 1, run: Int = 1, for sha256: String = "0a1b2c3d")
  -> CountsOfSteps
{
  CountsOfSteps(
    everyStep: StepCount(everyStep, "no step reads the terminal", sha256: "4e5f6a7b"),
    ofItsKind: {
      $0 == .run
        ? StepCount(run, "what it prints is judged too", sha256: sha256)
        : StepCount(1, "", sha256: "8c9d0e1f")
    })
}

/// The digits of the words are what tells a raise from another to the same number, where the first was reverted.
@Test func aCountThatComesBackToANumberServesThePassesOfItsOwnRaiseAlone() {
  let faulty = counts(run: 2, for: "11111111")
  let reverted = counts()
  let later = counts(run: 2, for: "22222222")
  #expect(!faulty.written.serve([.run], by: reverted))
  #expect(counts().written.serve([.run], by: reverted))
  #expect(!faulty.written.serve([.run], by: later))
  #expect(faulty.written.serve([.swiftTest], by: later))
  #expect(
    later.changed(since: faulty.written, for: [.run]) == [
      "what a step of \"run\" goes through is stricter now: what it prints is judged too"
    ])
  let wentBack = "the count of what a step of \"run\" goes through went back from 2 to 1"
  #expect(reverted.changed(since: faulty.written, for: [.run]) == [wentBack])
}

@Test func aPassServesAStepWhoseTwoCountsAreTheSameAndNoOther() {
  let passed = counts(run: 2).written
  #expect(passed.serve([.run], by: counts(run: 2)))
  #expect(!passed.serve([.run], by: counts(run: 3)))
  // another kind's count says nothing of a step
  #expect(passed.serve([.swiftTest], by: counts(run: 3)))
  for kind in KindOfAStep.allCases {
    #expect(!passed.serve([kind], by: counts(everyStep: 2, run: 2)))
  }
  // a kind that came later has no count in it, and one of a later OneGate is passed over
  #expect(
    !CountsWritten(
      everyStep: passed.everyStep, kinds: ["other": passed.everyStep]
    ).serve([.run], by: counts()))
}

@Test func theCountsOfAPassAreReadAsTheyAreWritten() {
  let written = counts(everyStep: 3, run: 12).written
  #expect(CountsWritten("\(written)") == written)
  #expect(
    "\(counts(everyStep: 3).written(of: [.swiftTest]))"
      == "every step 3 4e5f6a7b, swift-test 1 8c9d0e1f")
  for text in [
    "", "every step", "every step x 0a1b2c3d", "every step 1 0a1b2c3d, run", "run 1 0a1b2c3d",
    "every step 1, run 1",
  ] {
    #expect(CountsWritten(text) == nil, "\(text)")
  }
}

@Test func whatIsStricterIsSaidOfEachCountThatWasRaisedInTheTablesWords() {
  let before = counts().written
  #expect(counts().changed(since: before, for: [.run]) == [])
  #expect(
    counts(everyStep: 2, run: 2).changed(since: before, for: [.run]) == [
      "what every step goes through is stricter now: no step reads the terminal",
      "what a step of \"run\" goes through is stricter now: what it prints is judged too",
    ])
  #expect(counts(run: 2).changed(since: before, for: [.swiftTest]) == [])
  // as of a later OneGate, in a clone an older one runs in
  #expect(
    counts().changed(since: counts(everyStep: 2).written, for: [.run]) == [
      "the count of what every step goes through went back from 2 to 1"
    ])
}

@Test func theLineOfAStepsEndIsReadAsItIsWrittenAndOneWithoutCountsIsNone() {
  for passed in [true, false] {
    let end = StepEnd(
      passed: passed, version: "0.1.2", program: "0123456789ab", on: "Linux, Swift 6.4.3",
      tools: ["p/lint's java 21.0.9", "p/web's node v22.1.0"],
      counts: counts().written(of: [.run]),
      what: "a=1 b: c=2 by {\"run\": [\"x: y\"]}")
    #expect(StepEnd(line: end.line) == end, "\(end.line)")
  }
  let what = "a=1 by run"
  for line in [
    "Linux, Swift 6.4.3, OneGate 0.1.2 (0123456789ab): \(what)",
    "failed: Linux, Swift 6.4.3, OneGate 0.1.2 (0123456789ab): \(what)",
    "passed by OneGate 0.1.2 (0123456789ab): Linux, Swift 6.4.3: \(what)", "",
  ] {
    #expect(StepEnd(line: line) == nil, "\(line)")
  }
}

/// Each kind of the table is a key of `one-gate.json`, by which its line and its words name it.
@Test func eachKindOfAStepIsNamedByItsKey() {
  for kind in KindOfAStep.allCases {
    #expect(DescriptionKey(rawValue: kind.rawValue) != nil, "\(kind)")
  }
}

/// The steps `names` of one part, each reading `a` and of the kind given, as a OneGate of that version and counts runs them.
private func run(
  _ steps: [(name: String, kinds: Set<KindOfAStep>)], in folder: String, version: String,
  program: String = "0123456789ab",
  by counts: CountsOfSteps, lastPasses: [LastPass] = [], failing: Bool = false
) throws -> [String] {
  let repository = try Repository(holding: folder)
  let passes = try StepPasses(
    of: try repository.writeTree().id, in: repository, on: "Linux, Swift 6.4.3",
    asking: VersionsOfTools(root: folder),
    program: program, recordingPasses: true, version: version,
    counts: counts)
  let part = Part("p") { (run) throws(PartStopped) in
    for step in steps {
      try run.step(step.name, of: step.kinds, reads: ["a"]) {
        if failing { throw Refused("broke") }
      }
    }
  }
  var said: [String] = []
  _ = try runParts(
    [part], running: .changed(sinceLastPass: lastPasses), files: ["a"], passes: passes
  ) { line in
    switch withoutTheMachine(line) {
    case .passed(let text), .failed(let text): said.append(text)
    }
  }
  _ = try passes.record()
  return said
}

@Test func aStepsPassStandsOverAVersionWithItsCountsAndIsNamedByTheOneThatGaveIt() throws {
  try inRepository(["a": "1"]) { (folder) throws in
    let steps = [("one", [KindOfAStep.run] as Set), ("tests", [.swiftTest])]
    #expect(
      try run(steps, in: folder, version: "0.1.0", by: counts())
        == ["p: one passed (0s)", "p: tests passed (0s)", "p: passed one tests"])
    #expect(
      try run(steps, in: folder, version: "0.2.0", by: counts()) == [
        "p: one skipped: it passed for the files it reads, by OneGate 0.1.0",
        "p: tests skipped: it passed for the files it reads, by OneGate 0.1.0",
        "p: skipped one tests",
      ])
    // the count of one kind voids the passes of that kind alone
    #expect(
      try run(steps, in: folder, version: "0.3.0", by: counts(run: 2)) == [
        "p: one runs again, though nothing it reads changed since it passed by OneGate 0.1.0, as what a step of \"run\" "
          + "goes through is stricter now: what it prints is judged too (said of the first step alone that runs for it)",
        "p: one passed (0s)",
        "p: tests skipped: it passed for the files it reads, by OneGate 0.1.0",
        "p: passed one; skipped tests",
      ])
  }
}

@Test func aRaiseIsSaidOfTheFirstStepAloneThatRunsForIt() throws {
  try inRepository(["a": "1"]) { (folder) throws in
    let steps = [("one", [KindOfAStep.run] as Set), ("two", [.run]), ("tests", [.swiftTest])]
    _ = try run(steps, in: folder, version: "0.1.0", by: counts())
    let said = try run(steps, in: folder, version: "0.2.0", by: counts(everyStep: 2))
    #expect(
      said.filter { $0.contains("stricter") }.map { String($0.prefix { $0 != "," }) }
        == ["p: one runs again"], "\(said)")
    #expect(said.last == "p: passed one two tests")
    // a file it reads changed besides, and that is why it runs
    try write(["a": "2"], in: folder)
    let changed = try run(steps, in: folder, version: "0.3.0", by: counts(everyStep: 3))
    #expect(!changed.contains { $0.contains("stricter") }, "\(changed)")
    #expect(changed.last == "p: passed one two tests")
  }
}

/// Told as a step that never ran, it would be skipped by the pass of an older commit though it failed since.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user")
)
func aRecordOfAStepThatCannotBeReadIsNoRecordOfNone() throws {
  try inRepository(["a": "1"]) { (folder) throws in
    let steps = [("one", [KindOfAStep.run] as Set)]
    let older = LastPass(
      commit: "older", version: "0.1.0", counts: counts().written, tools: [], changed: [])
    _ = try run(steps, in: folder, version: "0.1.0", by: counts(), failing: true)
    let record = "\(folder)/.git/gate-records/steps/p/one"
    func refusal() throws -> String {
      try run(steps, in: folder, version: "0.1.0", by: counts(), lastPasses: [older])
        .joined(separator: "\n")
    }
    let notKnown = "what one passed for before is not known: "

    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: record)
    let closed = try refusal()
    #expect(closed.contains(notKnown), "\(closed)")
    #expect(closed.contains("Permission denied"), "\(closed)")
    #expect(!closed.contains("one skipped:"), "\(closed)")

    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: record)
    try Data([0xFF, 0x0A]).write(to: URL(fileURLWithPath: record))
    let noText = try refusal()
    #expect(noText.contains(notKnown), "\(noText)")
    #expect(noText.contains("no text in UTF-8: delete it"), "\(noText)")
    #expect(!noText.contains("one skipped:"), "\(noText)")

    // a file that is not there is of a step that never ran
    try FileManager.default.removeItem(atPath: record)
    #expect(try refusal().contains("one skipped: nothing it reads changed since older"))
  }
}

/// The failure of the second would be lost with the record of the first, and an older pass of its would skip it.
@Test func aFailureIsRecordedThoughTheRecordOfTheStepBeforeItCannotBeRead() throws {
  try inRepository(["a": "1"]) { (folder) throws in
    let repository = try Repository(holding: folder)
    let passes = try StepPasses(
      of: try repository.writeTree().id, in: repository, on: "Linux, Swift 6.4.3",
      asking: VersionsOfTools(root: folder), program: "0123456789ab", recordingPasses: true,
      counts: counts())
    let records = "\(folder)/.git/gate-records/steps/p"
    let part = Part("p") { (run) throws(PartStopped) in
      try run.step("one", of: [.run], reads: ["a"]) {
        try write(["one/a-folder-in-its-place": ""], in: records)
      }
      try run.step("two", of: [.run], reads: ["a"]) { throw Refused("broke") }
    }
    _ = try runParts(
      [part], running: .changed(sinceLastPass: []), files: ["a"], passes: passes
    ) { _ in }
    let refused = #expect(throws: (any Error).self) { try passes.record() }
    #expect("\(try #require(refused))".contains("\(records)/one"), "\(String(describing: refused))")
    let two = try String(contentsOfFile: "\(records)/two", encoding: .utf8)
    #expect(two.hasPrefix("failed by OneGate "), "\(two)")
  }
}

/// It would run whatever the counts are.
@Test func aStepThatFailedByTheCountsOfBeforeIsSaidToRunForNoRaise() throws {
  try inRepository(["a": "1"]) { (folder) throws in
    _ = try run([("one", [.run])], in: folder, version: "0.1.0", by: counts(), failing: true)
    #expect(
      try run([("one", [.run])], in: folder, version: "0.2.0", by: counts(run: 2))
        == ["p: one passed (0s)", "p: passed one"])
    // and by the same counts it runs until it passed, under another version too
    try write(["a": "2"], in: folder)
    _ = try run([("one", [.run])], in: folder, version: "0.2.0", by: counts(run: 2), failing: true)
    #expect(
      try run([("one", [.run])], in: folder, version: "0.3.0", by: counts(run: 2))
        == ["p: one passed (0s)", "p: passed one"])
  }
}

@Test func theLastCommitEveryStepPassedForServesTheKindsWhoseCountsItHas() throws {
  try inRepository(["a": "1"]) { (folder) throws in
    let steps = [("one", [KindOfAStep.run] as Set), ("tests", [.swiftTest])]
    let older = LastPass(
      commit: "older", version: "0.1.0", counts: counts().written, tools: [], changed: [])
    #expect(
      try run(steps, in: folder, version: "0.2.0", by: counts(run: 2), lastPasses: [older]) == [
        "p: one runs again, though nothing it reads changed since it passed by OneGate 0.1.0, as what a step of \"run\" "
          + "goes through is stricter now: what it prints is judged too (said of the first step alone that runs for it)",
        "p: one passed (0s)",
        "p: tests skipped: nothing it reads changed since older, the last commit every step passed for, by OneGate 0.1.0",
        "p: passed one; skipped tests",
      ])
  }
  try inRepository(["a": "1"]) { (folder) throws in
    let changed = LastPass(
      commit: "older", version: "0.1.0", counts: counts().written, tools: [], changed: ["a"])
    #expect(
      try run(
        [("one", [.run])], in: folder, version: "0.2.0", by: counts(run: 2), lastPasses: [changed])
        == ["p: one passed (0s)", "p: passed one"])
  }
}

/// A build of a commit that is not tagged yet has the version of the last tag, and the passes of one that turns out faulty
/// are found by its program.
@Test func aStepsLineNamesTheProgramThatGaveItAndServesThatOfAnother() throws {
  try inRepository(["a": "1"]) { (folder) throws in
    let steps = [("one", [KindOfAStep.run] as Set)]
    _ = try run(steps, in: folder, version: "0.1.0", program: "aaaaaaaaaaaa", by: counts())
    #expect(
      try run(steps, in: folder, version: "0.1.0", program: "bbbbbbbbbbbb", by: counts()).last
        == "p: skipped one")
    let record = try String(
      contentsOfFile: "\(folder)/.git/gate-records/steps/p/one", encoding: .utf8)
    #expect(record.hasPrefix("passed by OneGate 0.1.0 (aaaaaaaaaaaa): "), "\(record)")
  }
}

/// After a revert, where the pass by the count it goes back to is not kept.
@Test func aStepThatRunsForACountThatWentBackSaysSo() throws {
  try inRepository(["a": "1"]) { (folder) throws in
    let steps = [("one", [KindOfAStep.run] as Set)]
    _ = try run(steps, in: folder, version: "0.2.0", by: counts(run: 2))
    #expect(
      try run(steps, in: folder, version: "0.3.0", by: counts()) == [
        "p: one runs again, though nothing it reads changed since it passed by OneGate 0.2.0, as the count of what a step of "
          + "\"run\" goes through went back from 2 to 1 (said of the first step alone that runs for it)",
        "p: one passed (0s)", "p: passed one",
      ])
  }
}

/// What the step it needs leaves for it may be another, once that one is run or judged otherwise.
@Test func aStepRunsAgainForTheRaiseOfAKindItRestsOn() throws {
  try inRepository(["a": "1"]) { (folder) throws in
    let steps = [("made", [KindOfAStep.run] as Set), ("tests", [.swiftTest, .run])]
    _ = try run(steps, in: folder, version: "0.1.0", by: counts())
    #expect(
      try run(steps, in: folder, version: "0.2.0", by: counts(run: 2)).last
        == "p: passed made tests")
  }
}
