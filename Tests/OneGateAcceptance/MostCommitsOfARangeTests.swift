import Foundation
import OneGate
import OneGateFixtures
import Testing

// The most commits of a range that a reviewer's own entry gives, by whole runs of one-gate with the stand-ins of
// ReviewedRepository.

#if os(Linux)
  extension ReviewedRepository {
    /// The first reviewer of the machine's file given `count` as the most commits of a range.
    func cutRanges(at count: Int) throws {
      let file = URL(fileURLWithPath: "\(home)/\(machineFile)")
      var machine = try #require(
        try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
      var reviewers = try #require(machine["reviewers"] as? [[String: Any]])
      reviewers[0]["range-commits"] = count
      machine["reviewers"] = reviewers
      try JSONSerialization.data(withJSONObject: machine).write(to: file)
    }

    /// `count` commits pushed on the default branch, all `daysAgo`: the commits, the oldest first.
    func pushed(commits count: Int, daysAgo: Int = 0, named name: String = "kite") throws
      -> [String]
    {
      let commits = try (1...count).map {
        try committed(["\(name).txt": "\(name) \($0)\n"], "\(name) \($0)", daysAgo: daysAgo)
      }
      try git(["push", "--quiet", "origin", "main"], in: checkout)
      return commits
    }

    /// The lines of whole ranges that `reviewer` noted on `commits`, in the commits' order.
    func ranges(on commits: [String], by reviewer: String = "fake") throws -> [String] {
      try commits.flatMap { try noted(on: $0, by: reviewer) }.filter { $0.contains(" range ") }
    }
  }

  /// The timer's run and a call by hand each cut a range at the reviewer's own number, and one that is full by it waits for no
  /// day.
  @Test(arguments: [true, false])
  func aRangeIsCutAtItsReviewersOwnMostCommits(byHand: Bool) throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.cutRanges(at: 2)
      let commits = try reviewed.pushed(commits: 5)
      let ran =
        try byHand
        ? reviewed.review("range", by: findsNothing) : reviewed.waiting(by: findsNothing)
      #expect(ran.end == .exited(0), "\(ran.text)")
      let first = "fake a-model range \(start)..\(commits[1]) 0"
      let second = "fake a-model range \(commits[1])..\(commits[3]) 0"
      #expect(
        try reviewed.ranges(on: commits) == (byHand ? [first] : [first, second]), "\(ran.text)")
    }
  }

  /// A range that is named was cut by the machine that names it, whose number is the one that counts.
  @Test func aRangeThatIsNamedIsMadeAsItIsNamedWhateverTheNumberHere() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      try reviewed.cutRanges(at: 1)
      let commits = try reviewed.pushed(commits: 3)
      let (end, text) = try reviewed.review(
        "one", "--reviewer", "fake", "range", "\(start)..\(commits[2])", by: findsNothing)
      #expect(end == .exited(0), "\(text)")
      #expect(
        try reviewed.ranges(on: commits) == ["fake a-model range \(start)..\(commits[2]) 0"],
        "\(text)")
    }
  }
#endif
