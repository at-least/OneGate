import Dispatch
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

/// Each waits until the other began, so one after the other neither would end.
@Test func theChecksThatOnlyReadRunSideBySide() throws {
  let begun = [DispatchSemaphore(value: 0), DispatchSemaphore(value: 0)]
  let part = Part("p") { (steps) throws(PartStopped) in
    try steps.checks(
      [0, 1].map { index in
        CheckThatReads(name: "\(index)", recorded: nil, reads: nil) {
          begun[index].signal()
          guard begun[1 - index].wait(timeout: .now() + 20) == .success else {
            throw Refused("the other did not begin")
          }
        }
      })
  }
  let (ends, said) = try gate([part])
  #expect(ends == [], "\(said)")
}

/// A file is charged there to the check that ran as it was opened, so the second waits for the first's end.
@Test func theChecksThatOnlyReadRunOneAfterAnotherUnderOneGateReads() throws {
  try inFolder { folder in
    let second = DispatchSemaphore(value: 0)
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.checks([
        CheckThatReads(name: "first", recorded: nil, reads: ["a"]) {
          guard second.wait(timeout: .now() + 0.3) == .timedOut else {
            throw Refused("the second ran beside it")
          }
        },
        CheckThatReads(name: "second", recorded: nil, reads: ["b"]) { second.signal() },
      ])
    }
    var said: [Line] = []
    let noted = "\(folder)/noted"
    let ran = try runParts(
      [part], running: .traced(StepsNoted(file: noted)), files: ["a", "b"]
    ) { said.append($0) }
    #expect(ran.ends == [], "\(said)")
    let notes = try StepsNoted.read(noted)
    #expect(notes.map(\.step) == ["first", "second"])
    #expect(notes.map(\.reads) == [["a"], ["b"]])
    #expect(notes.map(\.isACheck) == [true, true])
  }
}

/// More of them than there are cores, and in one of them `atOnce` has cores of its own, which it has not in another `atOnce`.
@Test func eachOnAThreadOfItsOwnBeginsAtOnceAndMayWorkAtOnceItself() {
  let count = 2 * ProcessInfo.processInfo.activeProcessorCount
  let begun = DispatchSemaphore(value: 0)
  let all = DispatchSemaphore(value: 0)
  let inner = [DispatchSemaphore(value: 0), DispatchSemaphore(value: 0)]
  let made = eachOnAThread(Array(0...count)) { item -> Bool in
    if item == count {
      for _ in 0..<count where begun.wait(timeout: .now() + 20) != .success { return false }
      for _ in 0..<count { all.signal() }
      return atOnce([0, 1]) { index in
        inner[index].signal()
        return inner[1 - index].wait(timeout: .now() + 20) == .success
      } == [true, true]
    }
    begun.signal()
    return all.wait(timeout: .now() + 20) == .success
  }
  #expect(made == Array(repeating: true, count: count + 1))
}

@Test func aNameHoldingASlashFollowedByACombiningMarkIsRefused() {
  #expect(nameRefusal("a/\u{301}b", of: "part") != nil)
}
