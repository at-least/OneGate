import Foundation
import OneGate
import OneGateFixtures
import Testing

#if os(Linux)
  /// The kinds of review that `one-gate review one` names, each by the first of its words.
  enum KindOfReview: String, CaseIterable, CustomTestStringConvertible {
    case range
    case plan
    case part

    var testDescription: String { rawValue }
  }

  /// One review that is still to be made by `fake`.
  struct OneToBeMade {
    let reviewed: ReviewedRepository
    let kind: KindOfReview
    /// Its words after the reviewer's name.
    let words: [String]
    /// The commit that its end is noted on.
    let commit: String
    /// What the reviewer's line of it begins with, up to how it ended.
    let line: String

    /// The reviewer's lines of this very review, as origin has them.
    func noted() throws -> [String] {
      try reviewed.noted(on: commit).filter { $0.hasPrefix(line) }
    }

    /// A script by which another machine has its line of this review on origin, ended as `end`, while this one's runs.
    func anothers(_ end: String) -> String {
      "git --git-dir \"\(reviewed.folder)/kite.git\" -c user.name=other -c user.email=other@example.com notes "
        + "--ref refs/notes/commit-review/fake append --message \"\(line)\(end)\" \(commit)"
    }

    /// One in the same repository as its clone `clone` sees it.
    func `in`(_ clone: String) -> OneToBeMade {
      OneToBeMade(
        reviewed: ReviewedRepository(
          checkout: clone, home: reviewed.home, environment: reviewed.environment),
        kind: kind, words: words, commit: commit, line: line)
    }
  }

  private let port = (path: "port/", why: "the port stands still")

  /// `work` is given a review of `kind` that is still to be made, of a commit of so many `daysAgo`: one of a range or of a part
  /// is due a day after that. `ids` is the kind of the repository's.
  func withOne(
    _ kind: KindOfReview, daysAgo: Int = 0, ids: String = "sha1",
    _ work: (OneToBeMade) throws -> Void
  ) throws {
    switch kind {
    case .plan:
      try withAReviewedRepository(ids: ids) { reviewed in
        let commit = try reviewed.pushed(["plans/a.md": "# A plan\n"], "A plan", daysAgo: daysAgo)
        try work(
          OneToBeMade(
            reviewed: reviewed, kind: kind, words: ["plan", commit], commit: commit,
            line: "fake a-model plan \(commit)^..\(commit) "))
      }
    case .range:
      try withRangesBegun(notReviewing: [], ids: ids) { reviewed, start in
        let tip = try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: daysAgo)
        try work(
          OneToBeMade(
            reviewed: reviewed, kind: kind, words: ["range", "\(start)..\(tip)"], commit: tip,
            line: "fake a-model range \(start)..\(tip) "))
      }
    case .part:
      try withRangesBegun(notReviewing: [port], ids: ids) { reviewed, _ in
        let opened = try reviewed.pushed(
          ["one-gate.json": describedGate(notReviewing: [])], "The port is opened",
          daysAgo: daysAgo)
        let range = try reviewed.review("range", by: findsNothing)
        try #require(range.end == .exited(0), "\(range.text)")
        try work(
          OneToBeMade(
            reviewed: reviewed, kind: kind, words: ["part", "port/", opened, "1-of-1"],
            commit: opened, line: "fake a-model read-part-1-of-1 port/ \(opened) "))
      }
    }
  }

  /// What a reviewer of any kind does that finds nothing, once it has counted itself in the home's file `read`.
  let nothingFound = """
    echo read >>"$home/read"; printf %s "$last" >"$home/prompt"
    echo 'Not read: none'; echo 'Points raised: 0'
    """

  /// The same with one point, which a plan's answer holds and another's folder.
  let onePointFound = """
    echo read >>"$home/read"
    if [ -n "$found" ]; then printf '# It breaks\\n\\nWhere: kite.txt\\n' >"$found/1.md"; else echo '### 1. It breaks'; fi
    echo 'Not read: none'; echo 'Points raised: 1'
    """
#endif
