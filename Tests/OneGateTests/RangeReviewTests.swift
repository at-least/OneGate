import Foundation
import Testing

@testable import OneGate

private let a = "244223365163da12f8783f36063c0f72a01228f6"
private let b = "3ed36bb0bf64470f4d70035c627361ee76b38ff2"
private let c = "0b0f9de0b0f9de0b0f9de0b0f9de0b0f9de0b0f9"
private let reviewer = Reviewer(
  name: "fake", model: "a-model", program: "/x", words: ["{prompt}"], copied: [], marks: [],
  planPrompt: "/p", quotaSpent: "q", tell: ["t", "{repository}", "{message}"])

/// Each shape of a range's line that the old program or R2 writes is read for what it covers, and a plan's line, or
/// one of no such shape, is none.
@Test func eachShapeOfARangesLineIsRead() throws {
  let whole = try #require(RangeLine("fake m range \(a)..\(b) 3"))
  #expect(whole.reviewer == "fake")
  #expect(whole.model == "m")
  #expect(whole.excluded == [a])
  #expect(whole.tip == b)
  #expect(whole.part == nil)
  #expect(whole.end == .points(3))
  let part = RangeLine("fake m range-part-2-of-5 \(a),\(c)..\(b) 0")
  #expect(part?.excluded == [a, c])
  #expect(part?.part == RangePart(index: 2, of: 5))
  #expect(
    RangeLine("fake m range \(a)..\(b) failed: the reviewer exited 1")?.end
      == .failed(at: nil, why: "the reviewer exited 1"))
  #expect(
    RangeLine("fake m range \(a)..\(b) failed at 2026-12-22T07:00:00+0800: it broke")?.end
      == .failed(at: "2026-12-22T07:00:00+0800", why: "it broke"))
  #expect(RangeLine("fake m start \(b)")?.end == .start)
  for none in [
    "fake m plan \(b)^..\(b) 2", "fake m range \(a)..\(b)", "fake m range \(a)..\(b) -1",
    "fake m range-part-6-of-5 \(a)..\(b) 1", "fake m range HEAD..\(b) 1", "fake m start \(b) 1",
    "", "fake m range \(a)...\(b) 1",
  ] {
    #expect(RangeLine(none) == nil, "\(none)")
  }
}

/// A range begins after each B the reviewer finished: a whole range, a range each of whose parts it finished, and a
/// start; not after a failed range, a range one of whose parts is missing or failed, or another reviewer's.
@Test func aRangeBeginsAfterWhatTheReviewerFinished() {
  let d = "1111111111111111111111111111111111111111"
  let e = "2222222222222222222222222222222222222222"
  let f = "3333333333333333333333333333333333333333"
  let lines = [
    "fake m range \(a)..\(b) 2",
    "fake m range-part-1-of-2 \(a)..\(c) 0", "fake m range-part-2-of-2 \(a)..\(c) 1",
    "fake m range-part-1-of-2 \(a)..\(d) 0", "fake m range-part-2-of-2 \(a)..\(d) failed: it broke",
    "fake m range-part-1-of-3 \(a)..\(e) 0", "fake m range-part-3-of-3 \(a)..\(e) 0",
    "fake m range \(a)..\(f) failed at 2026-12-22T07:00:00+0800: it broke",
    "other m range \(a)..\(f) 4",
    "fake m start \(a)",
    "fake m plan \(b)^..\(b) 3",
  ]
  #expect(rangesBeganAfter(by: "fake", lines: lines) == [b, c, a])
}

/// What R2 notes is read back as it was noted, and no line of a range or a start is a plan's, so none releases a plan
/// in the gate.
@Test func whatARangeNotesIsReadBackAndReleasesNoPlan() {
  let noted = [
    rangeNoteLine(reviewer, excluded: [a, c], tip: b, end: .points(4)),
    rangeNoteLine(
      reviewer, excluded: [a], tip: b, end: .quotaSpent(at: "2026-12-22T07:00:00+0800")),
    rangeNoteLine(
      reviewer, excluded: [a], tip: b,
      end: .failed(at: "2026-12-22T07:00:00+0800", why: "it broke\nthere")),
    rangeStartLine(reviewer, tip: b),
  ]
  #expect(noted[0] == "fake a-model range \(a),\(c)..\(b) 4")
  #expect(RangeLine(noted[0])?.end == .points(4))
  #expect(
    RangeLine(noted[1])?.end
      == .failed(at: "2026-12-22T07:00:00+0800", why: "fake's quota is spent"))
  #expect(
    RangeLine(noted[2])?.end == .failed(at: "2026-12-22T07:00:00+0800", why: "it broke there"))
  #expect(RangeLine(noted[3])?.end == .start)
  for line in noted {
    #expect(!isOfAPlan(line), "\(line)")
    #expect(!isAFinishedPlanReview(line), "\(line)")
    #expect(!isAPlanReviewWithNoQuota(line), "\(line)")
  }
}

/// A range is due a day after the older of its first commit's and its tip's committer times, and one whose tip has a
/// failed review noted is due a day after the time noted, whatever its commits' times.
@Test func aRangeIsDueADayAfterItsOlderCommitOrItsFailure() throws {
  let older = Date(timeIntervalSince1970: 1_000_000)
  let newer = older.addingTimeInterval(5_000)
  #expect(
    rangeDue(firstCommitted: newer, tipCommitted: older, failedOnTipAt: nil) == older + rangeWait)
  #expect(
    rangeDue(firstCommitted: older, tipCommitted: newer, failedOnTipAt: nil) == older + rangeWait)
  let failed = try #require(rangeLineTime("2026-12-22T07:00:00+0800"))
  #expect(failed == Date(timeIntervalSince1970: 1_797_894_000))
  #expect(
    rangeDue(firstCommitted: older, tipCommitted: older, failedOnTipAt: failed) == failed
      + rangeWait)
}
