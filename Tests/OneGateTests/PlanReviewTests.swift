import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private let reviewer = PlanReviewer(
  name: "fake", model: "a-model", program: "/bin/true", words: ["{prompt}"], signIn: [], marks: [],
  prompt: "/dev/null", quotaSpent: "QUOTA SPENT", tell: ["true", "{repository}", "{message}"])

/// Each line a plan's review notes is one the gate's check of plans reads as the end it was: a count of points as a
/// finished review, a spent quota as one that holds nothing back, and any other failure as neither.
@Test func eachNoteLineIsReadByTheGateAsWhatItSays() {
  let commit = String(repeating: "a", count: 40)
  let finished = planNoteLine(reviewer, commit: commit, isFirst: false, end: .points(3))
  #expect(finished == "fake a-model plan \(commit)^..\(commit) 3")
  #expect(isAFinishedPlanReview(finished))
  #expect(
    isAFinishedPlanReview(planNoteLine(reviewer, commit: commit, isFirst: true, end: .points(0))))
  let spent = planNoteLine(reviewer, commit: commit, isFirst: false, end: .quotaSpent)
  #expect(isAPlanReviewWithNoQuota(spent))
  #expect(!isAFinishedPlanReview(spent))
  let failed = planNoteLine(
    reviewer, commit: commit, isFirst: false, end: .failed("it ended\nwith 3"))
  #expect(failed.hasSuffix(" failed: it ended with 3"))
  #expect(!isAFinishedPlanReview(failed))
  #expect(!isAPlanReviewWithNoQuota(failed))
}

/// A review's end is its last line's count where it exited 0, else a spent quota where its output says so, and else a
/// failure.
@Test(
  arguments: [
    (End.exited(0), "### 1. A\n\nPoints raised: 1\n\n", PlanReviewEnd.points(1)),
    (.exited(0), "Nothing found.\nPoints raised: 0", .points(0)),
    (.exited(1), "QUOTA SPENT, resets Monday", .quotaSpent),
    // a finished answer may quote the words, as of a plan about quotas
    (.exited(0), "QUOTA SPENT is said\nPoints raised: 2", .points(2)),
    (.exited(0), "QUOTA SPENT", .quotaSpent),
    (.exited(3), "Points raised: 1", .failed("the reviewer ended with exit status 3")),
    (.exited(0), "### 1. A\n", .failed("its answer does not end with the line Points raised: <n>")),
  ])
func aReviewsEndIsReadFromItsAnswer(ended: End, answer: String, end: PlanReviewEnd) {
  #expect(planReviewEnd(ended, answer: answer, quotaSpent: "QUOTA SPENT") == end)
}

/// The machine's reviewer of plans is refused with what to write where a key is missing or unknown, where a name
/// would not stand as one word of a note's line, and where a word the review needs is not among its words.
@Test func aWrongReviewerOfPlansIsRefusedWithWhatToWrite() {
  let all: [String: Any] = [
    "reviewer": "fake", "model": "a-model", "program": "/x", "words": ["{prompt}"], "sign-in": [],
    "marks": [], "prompt": "/p", "quota-spent": "q", "tell": ["t", "{repository}", "{message}"],
  ]
  func refusal(_ change: (inout [String: Any]) -> Void) -> String {
    var object = all
    change(&object)
    do {
      _ = try PlanReviewer(object, in: "review.json")
      return "no refusal"
    } catch {
      return "\(error)"
    }
  }
  #expect(refusal { _ in } == "no refusal")
  for (said, change) in [
    ("gives no reviewer", { (object: inout [String: Any]) in object["reviewer"] = nil }),
    ("a model letters, digits", { object in object["model"] = "a model" }),
    ("has the key modle", { object in object["modle"] = "m" }),
    ("has no {prompt} among its words", { object in object["words"] = ["-p"] }),
    ("is no path under the home folder", { object in object["sign-in"] = ["../x"] }),
  ] as [(String, (inout [String: Any]) -> Void)] {
    let refused = refusal(change)
    #expect(refused.contains(said), "\(refused)")
    if !said.contains("model") {
      #expect(refused.contains("write \"plans\": {\"reviewer\""), "\(refused)")
    }
  }
}

/// The timer reviews each plan standing on a branch of origin, in a commit of documents alone, that has no plan's
/// review of its reviewer noted, finished or failed: one noted, one committed beside code, and one only the checkout
/// holds are left, and one that another reviewer failed on is reviewed.
@Test func theTimerReviewsThePlansOriginHoldsWithNoReviewNoted() throws {
  try inRepository(["README.md": "a\n"]) { folder in
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    func added(_ files: [String: String], _ message: String) throws -> String {
      try write(files, in: folder)
      try commit(message, in: folder)
      return try gitAnswer(["rev-parse", "HEAD"], in: folder)
    }
    let reviewed = try added(["plans/a.md": "# A\n"], "Plan a")
    let waiting = try added(["plans/b.md": "# B\n", "notes/why.txt": "why\n"], "Plan b")
    let failed = try added(["plans/c.md": "# C\n"], "Plan c")
    _ = try added(["plans/d.md": "# D\n", "src/d.swift": "let d = 1\n"], "Plan d beside code")
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["switch", "--quiet", "--create", "side"], in: folder)
    let onASide = try added(["plans/e.md": "# E\n"], "Plan e")
    try git(["push", "--quiet", "origin", "side"], in: folder)
    _ = try added(["plans/f.md": "# F\n"], "Plan f, not pushed")
    let ref = "refs/notes/commit-review/fake"
    try git(
      ["notes", "--ref", ref, "append", "-m", "fake m plan \(reviewed)^..\(reviewed) 2", reviewed],
      in: folder)
    try git(
      [
        "notes", "--ref", ref, "append", "-m", "fake m plan \(failed)^..\(failed) failed: it broke",
        failed,
      ],
      in: folder)
    let other = "refs/notes/commit-review/other"
    try git(
      [
        "notes", "--ref", other, "append", "-m",
        "other m plan \(waiting)^..\(waiting) failed: it broke", waiting,
      ],
      in: folder)
    try git(["push", "--quiet", "origin", ref, other], in: folder)
    try git(["update-ref", "-d", ref], in: folder)
    try git(["update-ref", "-d", other], in: folder)
    #expect(Set(try plansToReview(in: folder, by: "fake")) == [waiting, onASide])
  }
}
