import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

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

/// Every step of `parts`, run on no repository: why the run failed, and what it said.
private func gate(_ parts: [Part]) -> (ends: [String], said: [Line]) {
  var said: [Line] = []
  let ran = runParts(parts, changed: nil, files: []) { said.append($0) }
  return (ran.ends, said)
}

@Test func everyFailingStepOfEveryPartIsNamedInOneRun() {
  let (ends, said) = gate([broken, one, clean])
  #expect(ends == ["failed at two/unit two/fuzz one/unit"])
  #expect(
    said == [
      .failed("two: unit failed after 0s: unit broke"), .passed("two: slow passed (0s)"),
      .failed("two: fuzz failed after 0s: fuzz broke"), .failed("one: unit failed after 0s: broke"),
      .passed("clean: unit passed (0s)"), .passed("clean: passed unit"),
    ])
}

@Test func aFailingCheckEndsTheGateWhereItIs() {
  let (ends, said) = gate([one, check, clean])
  #expect(ends == ["stopped at check/layout", "failed at one/unit check/early"])
  #expect(said.contains(.failed("check: layout failed after 0s: the layout is another")))
  #expect(!said.contains(.passed("clean: passed unit")))
}

@Test func aGateOfCleanPartsPasses() {
  let (ends, said) = gate([clean])
  #expect(ends.isEmpty)
  #expect(said == [.passed("clean: unit passed (0s)"), .passed("clean: passed unit")])
}

@Test func aWaitTheSystemRefusesIsNoEnd() {
  // this process's own pid is no child of it
  #expect(throws: Refused.self) { try Running.ended(getpid(), options: 0) }
}

@Test func aCheckSaysItsSecondsAndAFailingOneEndsTheGate() {
  let checked = Part("p") { (steps) throws(PartStopped) in
    try steps.check("layout") {}
    try steps.check("build") { throw Refused("broke") }
    try steps.step("unit") {}
  }
  let (ends, said) = gate([checked, clean])
  #expect(ends == ["stopped at p/build"])
  #expect(said == [.passed("p: layout passed (0s)"), .failed("p: build failed after 0s: broke")])
}

@Test func aCheckAnswersWhatItMadeAndAStepWhatItMadeOrNil() {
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
  #expect(gate([made]).said.contains(.passed("p: report passed (0s)")))
}

@Test func aPartsLastLineNamesItsChecksAndStepsThatPassedAndThoseSkipped() {
  let part = Part("p") { (steps) throws(PartStopped) in
    try steps.check("build") {}
    try steps.step("unit", reads: ["a"]) {}
    let skipped = try steps.step("fuzz", reads: ["b"]) { "fuzzed" }
    try steps.check("report") {
      if skipped != nil { throw Refused("a skipped step made \(skipped ?? "")") }
    }
  }
  var said: [Line] = []
  let ran = runParts([part, Part("empty") { _ in }], changed: ["a/x"], files: ["a/x", "b/x"]) {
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
