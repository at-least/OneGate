import Foundation
import OneGate
import Testing

@testable import OneGateBackground

private let noon = Date(timeIntervalSince1970: 1_800_000_000)

private func after(_ minutes: Double) -> Date { noon.addingTimeInterval(minutes * 60) }

private func runs(_ decision: Decision, givingWay: Bool) -> Bool {
  if case .run(_, let givesWay) = decision { return givesWay == givingWay }
  return false
}

private func left(_ decision: Decision, saying text: String) -> Bool {
  if case .leave(let why) = decision { return why.contains(text) }
  return false
}

@Test func mainIsRunOnceItHasBeenQuietForHalfAnHour() {
  var known = Known()
  known.see("a", at: noon)
  #expect(left(decision(for: known, busy: nil, at: after(29)), saying: "quiet 30 min"))
  #expect(runs(decision(for: known, busy: nil, at: after(30)), givingWay: true))
  known.see("b", at: after(29))
  #expect(left(decision(for: known, busy: nil, at: after(31)), saying: "quiet 30 min"))
}

@Test func aBusyMachineIsNotGivenARun() {
  var known = Known()
  known.see("a", at: noon)
  #expect(left(decision(for: known, busy: "it is busy", at: after(40)), saying: "it is busy"))
  #expect(whyBusy(gatesRunning: 0, load: 32, cores: 16, freeMemory: memoryForARun) == nil)
  #expect(whyBusy(gatesRunning: 0, load: 33, cores: 16, freeMemory: memoryForARun) != nil)
  #expect(whyBusy(gatesRunning: 0, load: 0, cores: 16, freeMemory: memoryForARun - 1) != nil)
  #expect(whyBusy(gatesRunning: 1, load: 0, cores: 16, freeMemory: memoryForARun) != nil)
}

/// Else a repository with a commit every few minutes, or a machine never at rest, would never have one.
@Test func aCommitWaitsSixHoursAtMostAndThenGivesWayToNobody() {
  var known = Known()
  for minute in stride(from: 0.0, through: 360, by: 10) {
    known.see("commit \(minute)", at: after(minute))
  }
  #expect(left(decision(for: known, busy: "busy", at: after(359)), saying: "quiet"))
  #expect(runs(decision(for: known, busy: "busy", at: after(360)), givingWay: false))
}

@Test func aCommitIsRunOnceWhateverItsEnd() {
  for end in [
    RunEnd.passed, .failed(at: "failed at a/b", first: nil),
    .passedAtTheSecondRun(failed: "failed at a/b"),
  ] {
    var known = Known()
    known.see("a", at: noon)
    _ = known.note(end, of: "a", at: after(30))
    known.see("a", at: after(900))
    #expect(left(decision(for: known, busy: nil, at: after(900)), saying: "was run already"))
    known.see("b", at: after(901))
    #expect(runs(decision(for: known, busy: nil, at: after(931)), givingWay: true))
  }
}

@Test func theSameFailureIsToldOnceADayUntilItPassed() {
  var known = Known()
  let failed = RunEnd.failed(at: "failed at a/b", first: nil)
  let first = known.note(failed, of: "a", at: noon)
  #expect(first == "failed at a/b")
  let same = known.note(failed, of: "b", at: after(60))
  #expect(same == nil)
  let another = known.note(.failed(at: "failed at a/c", first: nil), of: "c", at: after(61))
  #expect(another == "failed at a/c")
  let aDayLater = known.note(
    .failed(at: "failed at a/c", first: nil), of: "d", at: after(61 + 24 * 60))
  #expect(aDayLater == "failed at a/c")
  let passed = known.note(.passed, of: "e", at: after(1600))
  #expect(passed == nil)
  #expect(known.lastPassed == "e")
  let back = known.note(.failed(at: "failed at a/c", first: nil), of: "f", at: after(1601))
  #expect(back == "failed at a/c")
}

@Test func aMainThatIsBackAtACommitThatWasRunWaitsForNothing() {
  var known = Known()
  known.see("a", at: noon)
  _ = known.note(.passed, of: "a", at: after(30))
  known.see("b", at: after(40))
  known.see("a", at: after(50))
  #expect(left(decision(for: known, busy: nil, at: after(900)), saying: "was run already"))
}

@Test func theStepsAreReadFromTheGatesLastLine() {
  #expect(
    steps(inEndOf: "p: a failed after 1s: gate: x\ngate: failed at p/a q/b\n")
      == "failed at p/a q/b")
  #expect(steps(inEndOf: "gate: no swift on the PATH").contains("no swift on the PATH"))
}

@Test func aVersionIsOlderByItsNumbers() {
  #expect(isOlder("0.9.1", than: "0.24.0"))
  #expect(!isOlder("0.24.0", than: "0.24.0"))
  #expect(!isOlder("0.100.0", than: "0.24.0"))
}
