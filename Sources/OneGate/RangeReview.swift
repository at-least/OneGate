import Foundation

/// A line of a reviewer's notes that bears on its ranges, as R2 reads them: the old program's
/// `<reviewer> <model> range <A>[,<A>…]..<B> <points>`, the same with `range-part-<i>-of-<k>` for each part of one
/// range, either with `failed: <why>` in place of the points, R2's own `<reviewer> <model> range <A>[,<A>…]..<B>
/// failed at <time>: <why>`, and R2's `<reviewer> <model> start <B>`, where a repository's ranges begin when it had no
/// finished line. A plan's line, and any other, is none.
struct RangeLine: Equatable {
  let reviewer: String
  let model: String
  /// The commits whose history the range leaves out: empty for a start line.
  let excluded: [String]
  /// The range's last commit, B.
  let tip: String
  /// The part `range-part-<i>-of-<k>` of the old program, nil for a whole range or a start.
  let part: RangePart?
  let end: RangeLineEnd

  /// The line read, nil where it is no range's line.
  init?(_ line: String) {
    let words = line.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    guard words.count >= 4 else { return nil }
    reviewer = words[0]
    model = words[1]
    if words[2] == "start", words.count == 4, isAHash(words[3]) {
      excluded = []
      tip = words[3]
      part = nil
      end = .start
      return
    }
    if words[2] == "range" {
      part = nil
    } else if let found = words[2].wholeMatch(of: /range-part-([0-9]+)-of-([0-9]+)/),
      let index = Int(found.output.1), let of = Int(found.output.2), index >= 1, index <= of
    {
      part = RangePart(index: index, of: of)
    } else {
      return nil
    }
    let ends = words[3].components(separatedBy: "..")
    guard words.count >= 5, ends.count == 2, isAHash(ends[1]) else { return nil }
    let excluded = ends[0].split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    guard excluded.allSatisfy(isAHash) else { return nil }
    self.excluded = excluded
    tip = ends[1]
    let rest = words[4...].joined(separator: " ")
    if words.count == 5, let points = Int(words[4]), points >= 0, words[4].allSatisfy(\.isASCII) {
      end = .points(points)
    } else if let failed = rest.wholeMatch(of: /failed at (\S+): (.*)/) {
      end = .failed(at: String(failed.output.1), why: String(failed.output.2))
    } else if let failed = rest.wholeMatch(of: /failed: (.*)/) {
      end = .failed(at: nil, why: String(failed.output.1))
    } else {
      return nil
    }
  }
}

/// The part `i` of `k` of one range that the old program reviewed in parts.
struct RangePart: Equatable {
  let index: Int
  let of: Int
}

/// How a range's line ended: its count of points, a failure with the time R2 noted (nil in the old program's lines,
/// which noted none) and why, or the start of a repository's ranges.
enum RangeLineEnd: Equatable {
  case points(Int)
  case failed(at: String?, why: String)
  case start
}

/// A commit's hash as a line gives it: 7 to 40 hexadecimal digits, of lower case, as git prints them.
private func isAHash(_ word: String) -> Bool {
  (7...40).contains(word.count) && word.allSatisfy { $0.isHexDigit && !$0.isUppercase }
}

/// The commits after which `reviewer`'s ranges begin, in the order of `lines`: the B of each whole range it finished,
/// of each range whose every part it finished, and of each start line. A failed range covers nothing, so its commits
/// are in the next range; whether a B is a commit the default branch reaches is git's to say (`rangeOf`).
func rangesBeganAfter(by reviewer: String, lines: [String]) -> [String] {
  let read = lines.compactMap(RangeLine.init).filter { $0.reviewer == reviewer }
  var tips: [String] = []
  func add(_ tip: String) { if !tips.contains(tip) { tips.append(tip) } }
  for line in read {
    switch (line.end, line.part) {
    case (.start, _), (.points, nil): add(line.tip)
    case (.points, let part?):
      // a range of k parts is finished once each of its parts is
      let finished = Set(
        read.compactMap { other -> Int? in
          guard case .points = other.end, other.tip == line.tip, other.excluded == line.excluded,
            other.part?.of == part.of
          else { return nil }
          return other.part?.index
        })
      if finished.count == part.of { add(line.tip) }
    case (.failed, _): continue
    }
  }
  return tips
}

/// The line R2 notes on B for a range of `reviewer`, which `RangeLine` reads back: its count of points, or `failed at
/// <time>: <why>`, a spent quota's why being `<reviewer>'s quota is spent`.
func rangeNoteLine(_ reviewer: Reviewer, excluded: [String], tip: String, end: RangeReviewEnd)
  -> String
{
  let given =
    switch end {
    case .points(let points): String(points)
    case .quotaSpent(let at): "failed at \(at): \(reviewer.name)'s quota is spent"
    case .failed(let at, let why):
      "failed at \(at): " + why.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
  return
    "\(reviewer.name) \(reviewer.model) range \(excluded.joined(separator: ","))..\(tip) \(given)"
}

/// The line R2 notes on a repository's default branch's tip where `reviewer` has no finished line there: its ranges
/// begin after it, and the history before it waits for someone to ask.
func rangeStartLine(_ reviewer: Reviewer, tip: String) -> String {
  "\(reviewer.name) \(reviewer.model) start \(tip)"
}

/// How a range's review ended, in OneGate's words, with the time it is noted at, `2026-12-21T00:44:05+0800`.
enum RangeReviewEnd: Equatable {
  case points(Int)
  case quotaSpent(at: String)
  case failed(at: String, why: String)
}

/// A day: how long a range waits for more commits, and how long a range whose review failed waits to be tried again.
let rangeWait: TimeInterval = 24 * 60 * 60

/// When a range is due: once its first commit's or its tip's committer time is `rangeWait` old, the older of the two
/// (committer times need not grow along a history), as no commit then came on top for a day or the range waited a day;
/// a range whose tip has a failed line of the reviewer `rangeWait` after the time noted there, as only a new tip or a
/// day tries a failed review again. The old program's failed lines give no time, and wait for no day: the range is due
/// as one never tried.
func rangeDue(firstCommitted: Date, tipCommitted: Date, failedOnTipAt: Date?) -> Date {
  if let failedOnTipAt { return failedOnTipAt.addingTimeInterval(rangeWait) }
  return min(firstCommitted, tipCommitted).addingTimeInterval(rangeWait)
}

/// The time of a line R2 noted, nil where it is none.
func rangeLineTime(_ given: String) -> Date? { reviewTimeFormat().date(from: given) }

/// The range of a clone that a reviewer has not reviewed, as `rangeToReview` finds it.
struct ReviewRange: Equatable {
  /// Origin's default branch, `refs/remotes/origin/<name>`.
  let branch: String
  /// Its tip, B, whole.
  let tip: String
  /// The B of each finished line that no other of them reaches, whole: A, or the A's.
  let excluded: [String]
  /// The commits of the range, the oldest first.
  let commits: [String]
  /// When it is due (`rangeDue`).
  let due: Date
}

/// What `rangeToReview` found in a clone.
enum RangeFound: Equatable {
  /// The reviewer has no finished line the default branch reaches: its ranges begin after this tip, which a start line
  /// is to be noted on.
  case start(tip: String)
  /// The default branch's tip is reviewed already.
  case reviewed(tip: String)
  case range(ReviewRange)
}

/// The range of origin's default branch in `clone` that `reviewer` has not reviewed, from the notes fetched into
/// `reviewNotesFetched` (the caller fetches origin and its notes first), and what was passed over, each said as a line:
/// a finished line counts where its B is a commit of the clone that the default branch's tip reaches, as the old program
/// noted every branch and a branch rebased or deleted since holds commits the default branch does not.
func rangeToReview(in clone: String, by reviewer: String) throws -> (
  found: RangeFound, said: [String]
) {
  let head = try attempt(git(["symbolic-ref", "--quiet", "refs/remotes/origin/HEAD"]), in: clone)
  guard head.end == .exited(0), head.text.hasPrefix("refs/remotes/origin/") else {
    throw Refused(
      "\(clone) does not know origin's default branch, as refs/remotes/origin/HEAD names none: set it with git remote "
        + "set-head origin --auto, then run the command again")
  }
  let branch = head.text
  let tip = try answer(git(["rev-parse", "\(branch)^{commit}"]), in: clone)
  let ref = "\(reviewNotesFetched)\(reviewer)"
  let refThere = try answer(git(["for-each-ref", "--format=%(refname)", ref]), in: clone)
  let lines =
    refThere.isEmpty
    ? []
    : try answer(git(["grep", "--no-color", "-h", "-I", "-e", ".", ref]), in: clone)
      .split(separator: "\n").map(String.init)
  var said: [String] = []
  var counted: [String] = []
  for given in rangesBeganAfter(by: reviewer, lines: lines) {
    let found = try attempt(
      git(["rev-parse", "--verify", "--quiet", "\(given)^{commit}"]), in: clone)
    guard found.end == .exited(0) else {
      said.append(
        "\(given.prefix(12)) of a finished line is no commit of this clone, so it is passed over")
      continue
    }
    let reached = try attempt(git(["merge-base", "--is-ancestor", found.text, tip]), in: clone)
    guard reached.end == .exited(0) else {
      said.append(
        "\(given.prefix(12)) of a finished line is no commit that \(branch) reaches, so it is passed over"
      )
      continue
    }
    if !counted.contains(found.text) { counted.append(found.text) }
  }
  guard !counted.isEmpty else { return (.start(tip: tip), said) }
  let excluded = try answer(git(["merge-base", "--independent"] + counted), in: clone)
    .split(separator: "\n").map(String.init).sorted()
  let commits = try answer(
    git(["rev-list", "--reverse", "--topo-order", tip] + excluded.map { "^\($0)" }), in: clone
  ).split(separator: "\n").map(String.init)
  guard let first = commits.first else { return (.reviewed(tip: tip), said) }
  func committed(_ commit: String) throws -> Date {
    let given = try answer(git(["show", "-s", "--format=%ct", commit]), in: clone)
    guard let seconds = TimeInterval(given) else {
      throw Refused("git show -s --format=%ct \(commit) gave \(given), which is no time in seconds")
    }
    return Date(timeIntervalSince1970: seconds)
  }
  // the newest failed line of R2 on this tip, as lines stand in their order of time; one finished would have ended
  // the range above
  var failedAt: Date?
  for line in lines.compactMap(RangeLine.init)
  where line.reviewer == reviewer && tip.hasPrefix(line.tip) {
    if case .failed(let at?, _) = line.end { failedAt = rangeLineTime(at) }
  }
  let due = rangeDue(
    firstCommitted: try committed(first), tipCommitted: try committed(tip), failedOnTipAt: failedAt)
  return (
    .range(ReviewRange(branch: branch, tip: tip, excluded: excluded, commits: commits, due: due)),
    said
  )
}
