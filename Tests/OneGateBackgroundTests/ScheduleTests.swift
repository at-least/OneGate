import Foundation
import OneGate
import OneGateFixtures
import Testing

@testable import OneGateBackground

private let noon = Date(timeIntervalSince1970: 1_800_000_000)

private func after(_ minutes: Double) -> Date { noon.addingTimeInterval(minutes * 60) }

private func runs(_ decision: Decision, givingWay: Bool) -> Bool {
  if case .run(_, let givesWay) = decision { return givesWay == givingWay }
  return false
}

private func waits(_ decision: Decision) -> Bool {
  if case .wait = decision { return true }
  return false
}

private func left(_ decision: Decision, saying text: String) -> Bool {
  if case .leave(let why) = decision { return why.contains(text) }
  return false
}

@Test func mainIsRunOnceItHasBeenQuietForHalfAnHour() {
  var known = Known()
  known.see("a", at: noon)
  #expect(waits(decision(for: known, busy: nil, at: after(29))))
  #expect(runs(decision(for: known, busy: nil, at: after(30)), givingWay: true))
  known.see("b", at: after(29))
  #expect(waits(decision(for: known, busy: nil, at: after(31))))
}

/// A duration a message names from its constant, said as a reader says it.
@Test func aDurationIsSaidInWords() {
  #expect(inWords(30 * 60) == "30 min")
  #expect(inWords(90 * 60) == "90 min")
  #expect(inWords(3600) == "an hour")
  #expect(inWords(3 * 3600) == "3 hours")
  #expect(inWords(24 * 3600) == "a day")
  #expect(inWords(7 * 24 * 3600) == "7 days")
  #expect(inChinese(30 * 60) == "30 分鐘")
  #expect(inChinese(2 * 3600) == "2 小時")
  #expect(inChinese(24 * 3600) == "1 天")
}

@Test func aBusyMachineIsNotGivenARun() {
  var known = Known()
  known.see("a", at: noon)
  #expect(left(decision(for: known, busy: "it is busy", at: after(40)), saying: "it is busy"))
  #expect(whyBusy(gatesRunning: 0, load: 32, cores: 16, freeMemory: memoryForARun) == nil)
  #expect(whyBusy(gatesRunning: 0, load: 33, cores: 16, freeMemory: memoryForARun) != nil)
  #expect(whyBusy(gatesRunning: 0, load: 0, cores: 16, freeMemory: memoryForARun - 1) != nil)
  #expect(
    whyBusy(gatesRunning: 1, load: 0, cores: 16, freeMemory: memoryForARun)
      == "a gate runs on this machine already, as one-gate running lists: 1")
}

/// Else a repository with a commit every few minutes, or a machine never at rest, would never have one.
@Test func aCommitWaitsSixHoursAtMostAndThenGivesWayToNobody() {
  var known = Known()
  for minute in stride(from: 0.0, through: 360, by: 10) {
    known.see("commit \(minute)", at: after(minute))
  }
  #expect(waits(decision(for: known, busy: "busy", at: after(359))))
  #expect(runs(decision(for: known, busy: "busy", at: after(360)), givingWay: false))
}

@Test func aCommitIsRunOnceWhateverItsEnd() {
  for end in [
    RunEnd.passed, .failed(at: "failed at a/b"),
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
  let failed = RunEnd.failed(at: "failed at a/b")
  let first = known.note(failed, of: "a", at: noon)
  #expect(first == "failed at a/b")
  let same = known.note(failed, of: "b", at: after(60))
  #expect(same == nil)
  let another = known.note(.failed(at: "failed at a/c"), of: "c", at: after(61))
  #expect(another == "failed at a/c")
  let aDayLater = known.note(
    .failed(at: "failed at a/c"), of: "d", at: after(61 + 24 * 60))
  #expect(aDayLater == "failed at a/c")
  let passed = known.note(.passed, of: "e", at: after(1600))
  #expect(passed == nil)
  #expect(known.lastPassed == "e")
  let back = known.note(.failed(at: "failed at a/c"), of: "f", at: after(1601))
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
    failureKey(inEndOf: "p: a failed after 1s: gate: x\ngate: failed at p/a q/b\n")
      == "failed at p/a q/b")
  #expect(failureKey(inEndOf: "gate: no swift on the PATH").contains("no swift on the PATH"))
  // a step's line that quotes the gate's end is no end of this run's
  #expect(
    failureKey(
      inEndOf: "p: a failed after 1s: gate: failed at x/y\ngate: the standard refused it\n")
      == "no step it names, its last line: gate: the standard refused it")
}

@Test func theEndOfALongOutputIsToldInWholeLinesAndSaysWhatItLeavesOut() {
  #expect(endOfOutput("gate: a\nb\n") == "gate: a\nb")
  #expect(endOfOutput("\n") == "nothing")
  let last = String(repeating: "b", count: charactersOfOutputTold - 10)
  #expect(
    endOfOutput("gate: the first line\n\(last)\n")
      == "(what it printed before this is left out)\n\(last)")
}

/// Else every repository that failed before an upgrade is looked at anew, and its user alerted of an unreadable file.
@Test func aFailureAnOlderVersionKeptWithItsFirstRunIsRead() throws {
  let kept =
    #"{"commit": "a", "end": {"failed": {"at": "failed at p/a", "first": "failed at p/b"}}}"#
  #expect(
    try JSONDecoder().decode(Known.Ran.self, from: Data(kept.utf8))
      == Known.Ran(commit: "a", end: .failed(at: "failed at p/a")))
}

/// Telegram refuses a longer text, so one sent whole would be refused at each look and the user never told.
@Test func anAlertIsCutToWhatTelegramTakesAndSaysSo() {
  #expect(alertText("short") == "short")
  let long = alertText("gate: why\n" + String(repeating: "字", count: 5000))
  #expect(long.hasPrefix("gate: why\n"))
  #expect(long.hasSuffix("已省略）"))
  #expect(long.utf16.count <= 4096)
}

/// A run of GitHub's that ends, at the tip or behind it, shows GitHub at work, and so does a main with no workflow of
/// GitHub's: the message nobody took that its run has no end is over.
@Test func noEndOnGitHubIsOverOnceARunEndsOrTheWorkflowIsGone() {
  let message = Known.Undelivered("no end", of: "GitHub's run has no end", replacing: nil)
  var known = Known()
  known.seeCI(.failed("a"), tip: "b", at: after(0))
  known.undeliveredNoEnd = message
  known.seeCI(.failed("a"), tip: "b", at: after(60))
  #expect(known.undeliveredNoEnd == message, "no run ended since")
  known.seeCI(.failed("b"), tip: "c", at: after(120))
  #expect(known.undeliveredNoEnd == nil, "a run ended behind the tip")
  known.undeliveredNoEnd = message
  known.seeCI(.failed("c"), tip: "c", at: after(180))
  #expect(known.undeliveredNoEnd == nil, "a run of the tip ended")
  known.undeliveredNoEnd = message
  known.seeNoCI()
  #expect(known.undeliveredNoEnd == nil)
}

/// A look that finds no end of GitHub's at all, as main was pushed off the commit that had one or that commit fell past
/// the commits read, saw no run end: main has waited as long, and the message that GitHub's run has no end stands.
@Test func noEndOfGitHubsSeenIsNoRunThatEnded() {
  let message = Known.Undelivered("no end", of: "GitHub's run has no end", replacing: nil)
  var known = Known()
  known.seeCI(.failed("a"), tip: "b", at: after(0))
  known.undeliveredNoEnd = message
  known.seeCI(nil, tip: "b", at: after(60))
  #expect(known.undeliveredNoEnd == message)
  #expect(known.unendedOnCI == after(0))
  // the end seen again is no new one either
  known.seeCI(.failed("a"), tip: "b", at: after(120))
  #expect(known.undeliveredNoEnd == message)
  #expect(known.unendedOnCI == after(0))
}

@Test func aRunIsToldByTheGatesLastLineOrByTheLastLineOfAll() {
  #expect(lastLineOfTheGate("gate: a\np/s: out\ngate: b\nafter") == "gate: b")
  #expect(
    lastLineOfTheGate("p/s: out\nKilled\n") == "no line of the gate's own, its last line: Killed")
  #expect(lastLineOfTheGate("") == "nothing printed")
  #expect(
    lastLineOfTheGate("KEY=\(madeUpToken)\n")
      == "no line of the gate's own, its last line: KEY=<a GitHub token>")
}

/// It waits in a file until somebody takes it.
@Test func aKeyInAMessageThatWaitsIsToldByItsKind() {
  let waits = Known.Undelivered(
    "it printed \(madeUpToken)", of: "last line \(madeUpToken)", replacing: nil)
  #expect(waits.text == "it printed <a GitHub token>")
  #expect(waits.failure == "last line <a GitHub token>")
  // why a repository could not be looked at
  let fault = Known.Undelivered(text: "refused \(madeUpToken)", since: noon)
  #expect(fault.text == "refused <a GitHub token>")
}
