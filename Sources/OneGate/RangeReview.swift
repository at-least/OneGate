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

/// The commits after which `reviewer`'s ranges begin, in the order of its lines: the B of each whole range it finished,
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
