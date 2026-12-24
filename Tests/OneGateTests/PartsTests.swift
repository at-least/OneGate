import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let broken = Part("two") { (steps) throws(PartStopped) in
  try steps.step("unit") { throw Refused("unit broke") }
  try steps.step("slow") {}
  try steps.step("fuzz") { throw Refused("fuzz broke") }
}

private let one = Part("one") { (steps) throws(PartStopped) in
  try steps.step("unit") { throw Refused("broke") }
}

private let check = Part("check") { (steps) throws(PartStopped) in
  try steps.step("early") { throw Refused("broke") }
  try steps.check("layout") { throw Refused("the layout is another") }
}

private let clean = Part("clean") { (steps) throws(PartStopped) in
  try steps.step("unit") {}
}

/// How a run ended and its lines, each as `withoutTheMachine` gives it.
private func gate(_ parts: [Part]) throws -> (ends: [String], said: [Line]) {
  var said: [Line] = []
  let ran = try runParts(parts, running: .all(sinceLastPass: []), files: []) {
    said.append(withoutTheMachine($0))
  }
  return (ran.ends, said)
}

@Test func everyFailingStepOfEveryPartIsNamedInOneRun() throws {
  let (ends, said) = try gate([broken, one, clean])
  #expect(ends == ["failed at two/unit two/fuzz one/unit"])
  #expect(
    said == [
      .failed("two: unit failed after 0s: unit broke"), .passed("two: slow passed (0s)"),
      .failed("two: fuzz failed after 0s: fuzz broke"), .failed("one: unit failed after 0s: broke"),
      .passed("clean: unit passed (0s)"), .passed("clean: passed unit"),
    ])
}

@Test func aFailingCheckEndsTheGateWhereItIs() throws {
  let (ends, said) = try gate([one, check, clean])
  #expect(ends == ["stopped at check/layout", "failed at one/unit check/early"])
  #expect(said.contains(.failed("check: layout failed after 0s: the layout is another")))
  #expect(!said.contains(.passed("clean: passed unit")))
}

@Test func aGateOfCleanPartsPasses() throws {
  let (ends, said) = try gate([clean])
  #expect(ends.isEmpty)
  #expect(said == [.passed("clean: unit passed (0s)"), .passed("clean: passed unit")])
}

@Test func aCheckSaysItsSecondsAndAFailingOneEndsTheGate() throws {
  let checked = Part("p") { (steps) throws(PartStopped) in
    try steps.check("layout") {}
    try steps.check("build") { throw Refused("broke") }
    try steps.step("unit") {}
  }
  let (ends, said) = try gate([checked, clean])
  #expect(ends == ["stopped at p/build"])
  #expect(said == [.passed("p: layout passed (0s)"), .failed("p: build failed after 0s: broke")])
}

@Test func aCheckAnswersWhatItMadeAndAStepWhatItMadeOrNil() throws {
  let made = Part("p") { (steps) throws(PartStopped) in
    let products = try steps.check("build") { "products" }
    let tested = try steps.step("unit") { "\(products) tested" }
    let failed = try steps.step("fuzz") { () throws -> String in throw Refused("broke") }
    try steps.check("report") {
      if tested != "products tested" || failed != nil {
        throw Refused("made \(String(describing: tested))")
      }
    }
  }
  #expect(try gate([made]).said.contains(.passed("p: report passed (0s)")))
}

@Test func aPartsLastLineNamesItsChecksAndStepsThatPassedAndThoseSkipped() throws {
  let part = Part("p") { (steps) throws(PartStopped) in
    try steps.check("build") {}
    try steps.step("unit", reads: ["a"]) {}
    let skipped = try steps.step("fuzz", reads: ["b"]) { "fuzzed" }
    try steps.check("report") {
      if skipped != nil { throw Refused("a skipped step made \(skipped ?? "")") }
    }
  }
  var said: [Line] = []
  let ran = try runParts(
    [part, Part("empty") { _ in }],
    running: .changed(
      sinceLastPass: [
        LastPass(
          commit: "1", version: oneGateVersion, counts: countsOfSteps.written, tools: [],
          changed: ["a/x"])
      ]),
    files: ["a/x", "b/x"]
  ) {
    said.append($0)
  }
  #expect(ran.ends.isEmpty)
  #expect(ran.skipped == ["p/fuzz"])
  #expect(said.contains(.passed("p: passed build unit report; skipped fuzz")))
  #expect(said.last == .passed("empty: passed, with no check or test step"))
}

@Test func aNameHoldingASlashFollowedByACombiningMarkIsRefused() {
  #expect(nameRefusal("a/\u{301}b", of: "part") != nil)
}

/// Of a run in which any step failed for another reason, or that a check stopped for one, the failure is the commit's.
@Test(
  arguments: [
    (["ui"], [], nil, true), (["ui"], ["unit"], nil, false), ([], ["unit"], nil, false),
    ([], [], nil, false), (["ui"], [], "layout", false), ([], [], "crashed", true),
    (["ui"], [], "crashed", true), ([], ["unit"], "crashed", false),
  ] as [([String], [String], String?, Bool)])
func aRunIsOfAnothersCrashWhereEachStepThatFailedIs(
  crash: [String], own: [String], check: String?, isOfAnothersCrash: Bool
) throws {
  @Sendable func fails(_ steps: Steps, _ name: String) throws(PartStopped) {
    try steps.step(name) { throw Refused("broke") }
  }
  let parts = [
    clean,
    Part("p") { (steps) throws(PartStopped) in
      for name in crash {
        steps.noteAnothersCrash(name)
        try fails(steps, name)
      }
    },
    Part("q") { (steps) throws(PartStopped) in
      for name in own { try fails(steps, name) }
      steps.noteAnothersCrash("crashed")
      if let check { try steps.check(check) { throw Refused("broke") } }
    },
  ]
  let ran = try runParts(parts, running: .all(sinceLastPass: []), files: []) { _ in }
  #expect(ran.isOfAnothersCrash == isOfAnothersCrash)
}

/// What the suite was to test is not at fault for it, and one that another suite did not pass for is.
@Test(arguments: [["ui"], ["ui", "unit"]])
func aStepWhoseShippedFilesASuiteThatFailedForAnothersCrashTestsFailsForThatCrash(suites: [String])
  throws
{
  try inRepository([".gitignore": "/out/\n", "a": "1"]) { folder in
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("build", ships: Shipped(["out/app"], testedBy: suites)) {
        try write(["out/app": "app"], in: folder)
      }
      steps.noteAnothersCrash("ui")
      try steps.step("ui") { throw Refused("broke") }
      if suites.contains("unit") { try steps.step("unit") { throw Refused("broke") } }
    }
    let ran = try runParts([part], running: .all(sinceLastPass: []), files: [], root: folder) {
      _ in
    }
    #expect(ran.ends.first?.contains("p/build") == true, "\(ran.ends)")
    #expect(ran.isOfAnothersCrash == (suites == ["ui"]))
  }
}
