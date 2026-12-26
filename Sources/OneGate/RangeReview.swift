import Foundation

/// A line of a reviewer's notes that bears on its ranges, as R2 reads them: the old program's
/// `<reviewer> <model> range <A>[,<A>…]..<B> <points>`, the same with `range-part-<i>-of-<k>` for each part of one
/// range, either with `failed: <why>` in place of the points, R2's own `<reviewer> <model> range <A>[,<A>…]..<B>
/// failed at <time>: <why>`, by the words of `whyAtTheBound` for one that OneGate ended at its bound, and R2's
/// `<reviewer> <model> start <B>`, where a repository's ranges begin when it had no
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
    } else if let failed = rest.wholeMatch(of: /failed(?: at (\S+))?: (.*)/) {
      let why = String(failed.output.2)
      let time = failed.output.1.map(String.init)
      if let time, let minutes = minutesOfTheBound(in: why) {
        end = .atTheBound(at: time, minutes: minutes)
      } else {
        end = why == "\(reviewer)'s quota is spent" ? .quotaSpent : .failed(at: time, why: why)
      }
    } else {
      return nil
    }
  }
}

extension RangeLine {
  var range: NamedRange { NamedRange(excluded: excluded, tip: tip) }
}

/// Why a range's review failed that OneGate ended at its bound, as its line says it: no reviewer's failure is said by these
/// words, which are OneGate's own as every one's are, and an older OneGate reads them as those of any other failure.
private func whyAtTheBound(of minutes: Int) -> String {
  "OneGate ended the review at its bound of \(minutes) minutes, before the range was read whole"
}

private func minutesOfTheBound(in why: String) -> Int? {
  guard let given = why.firstMatch(of: /bound of ([0-9]+) minutes/),
    let minutes = Int(given.output.1)
  else { return nil }
  return why == whyAtTheBound(of: minutes) ? minutes : nil
}

/// The part `i` of `k` of one range that the old program reviewed in parts.
struct RangePart: Equatable, Sendable {
  let index: Int
  let of: Int
}

/// How a range's line ended: its count of points, a failure with the time R2 noted (nil in the old program's lines,
/// which noted none) and why, its end by OneGate at the bound of a review, its reviewer's spent quota, which was noted as a
/// failure once and is no more, or the start
/// of a repository's ranges.
enum RangeLineEnd: Equatable {
  case points(Int)
  case quotaSpent
  case failed(at: String?, why: String)
  case atTheBound(at: String, minutes: Int)
  case start
}

/// A commit's hash as a line gives it: 7 to 40 hexadecimal digits, or to 64 in a repository of SHA-256 ids, of lower case,
/// as git prints them.
func isAHash(_ word: String) -> Bool {
  (7...64).contains(word.count) && word.allSatisfy { $0.isHexDigit && !$0.isUppercase }
}

/// Whether it is one that is given whole, of either kind of ids.
func isAWholeHash(_ word: String) -> Bool { [40, 64].contains(word.count) && isAHash(word) }

/// How many times one range comes to the bound of its review before its reviewer is given it no more.
let triesAtTheBound = 2

/// The ranges that came to their bound `triesAtTheBound` times, the same commits before them and the same tip: no smaller one
/// can take their place, so the reviewer's ranges begin after them, though it has read them whole at no time. A line counts
/// once however often it stands, as two machines may both note the end of a review whose run ended before it did.
func rangesPassedOver(by reviewer: String, lines: [String]) -> [NamedRange] {
  var tries: [(range: NamedRange, lines: Set<String>)] = []
  for line in lines {
    guard let read = RangeLine(line), read.reviewer == reviewer, read.part == nil,
      case .atTheBound = read.end
    else { continue }
    if let at = tries.firstIndex(where: { $0.range.isTheSame(as: read.range) }) {
      tries[at].lines.insert(line)
    } else {
      tries.append((read.range, [line]))
    }
  }
  return tries.filter { $0.lines.count >= triesAtTheBound }.map(\.range)
}

/// The commits after which `reviewer`'s ranges begin, in the order of `lines`: the B of each whole range it finished,
/// of each range whose every part it finished, of each start line, and of each range it is given no more (`rangesPassedOver`).
/// Any other failed range covers nothing, nor
/// does one whose reviewer's quota was spent, so its commits are in the next range; whether a B is a commit the default
/// branch reaches is git's to say (`rangeOf`).
func rangesBeganAfter(by reviewer: String, lines: [String]) -> [String] {
  let read = lines.compactMap(RangeLine.init).filter { $0.reviewer == reviewer }
  let passedOver = rangesPassedOver(by: reviewer, lines: lines)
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
    case (.atTheBound, _):
      if passedOver.contains(where: line.range.isTheSame) { add(line.tip) }
    case (.failed, _), (.quotaSpent, _): continue
    }
  }
  return tips
}

/// The line R2 notes on B for a range of `reviewer`, which `RangeLine` reads back: its count of points, or `failed at
/// <time>: <why>`; nil for a spent quota, which says nothing of the commits and is noted nowhere.
func rangeNoteLine(_ reviewer: Reviewer, excluded: [String], tip: String, end: RangeReviewEnd)
  -> String?
{
  let given =
    switch end {
    case .points(let points): String(points)
    case .quotaSpent: String?.none
    case .failed(let at, let why):
      "failed at \(at): " + onOneLineWithoutKeys(why)
    case .atTheBound(let at, let minutes): "failed at \(at): " + whyAtTheBound(of: minutes)
    }
  guard let given else { return nil }
  return
    "\(reviewer.name) \(reviewer.model) range \(excluded.joined(separator: ","))..\(tip) \(given)"
}

/// The line R2 notes on a repository's default branch's tip where `reviewer` has no finished line there: its ranges
/// begin after it, and the history before it waits for someone to ask.
func rangeStartLine(_ reviewer: Reviewer, tip: String) -> String {
  "\(reviewer.name) \(reviewer.model) start \(tip)"
}

/// How a range's review ended, in OneGate's words, a failure with the time it is noted at, `2026-12-21T00:44:05+0800`, and
/// one that OneGate ended at the bound of a review with that and the bound's minutes.
enum RangeReviewEnd: Equatable {
  case points(Int)
  case quotaSpent
  case failed(at: String, why: String)
  case atTheBound(at: String, minutes: Int)
}

/// A day: how long a range that one review can still take more commits into waits for them, and how long a range whose review
/// failed waits to be tried again.
let rangeWait: TimeInterval = 24 * 60 * 60

/// When a range is due. One that is `full`, as more commits wait than one review takes, waits for none and is due from its
/// first commit's time on, so that of several the one that waits longest is first. Any other is due once its first commit's
/// or its tip's committer time is `rangeWait` old, the older of the two
/// (committer times need not grow along a history), as no commit then came on top for a day or the range waited a day;
/// a range whose tip has a failed line of the reviewer `rangeWait` after the time noted there, as only a new tip or a
/// day tries a failed review again. The old program's failed lines give no time, and a line of a spent quota tells of no
/// failure: neither waits for a day, and the range is due as one never tried.
func rangeDue(firstCommitted: Date, tipCommitted: Date, failedOnTipAt: Date?, isFull: Bool) -> Date
{
  if let failedOnTipAt { return failedOnTipAt.addingTimeInterval(rangeWait) }
  if isFull { return firstCommitted }
  return min(firstCommitted, tipCommitted).addingTimeInterval(rangeWait)
}

/// The time of a line R2 noted, nil where it is none.
func rangeLineTime(_ given: String) -> Date? { reviewTimeFormat().date(from: given) }

/// The most commits one review is given by a reviewer whose entry of the machine's file gives no number of its own
/// (`Reviewer.rangeCommits`): a range too large for its turn would fail each day, and be larger each time.
let rangeCommitsBound = 50

/// The range of a clone that a reviewer has not reviewed, as `rangeToReview` finds it.
struct ReviewRange: Equatable {
  /// Origin's default branch, `refs/remotes/origin/<name>`.
  let branch: String
  /// The range's last commit, B, whole: the branch's tip, or where more commits wait than its reviewer has in one range, the last
  /// commit of the branch's own line (its first parents) that no more than those lead to.
  let tip: String
  /// The B of each line of `rangesBeganAfter` that no other of them reaches, whole: A, or the A's.
  let excluded: [String]
  /// The commits of the range, the oldest first.
  let commits: [String]
  /// When it is due (`rangeDue`).
  let due: Date
  /// All that wait after those the reviewer finished: the range's and what later ones will hold, and since when.
  let behind: CommitsBehind

  var named: NamedRange { NamedRange(excluded: excluded, tip: tip) }

  /// `<A>[,<A>…]..<B>`
  var words: String { named.words }
}

/// How many commits of a repository a reviewer has not reviewed, and the committer time of the first of them.
struct CommitsBehind: Equatable, Sendable {
  let commits: Int
  let since: Date
}

/// A range as one is named: the commits that a reviewer's ranges begin after, and its last, each whole.
struct NamedRange: Equatable, Sendable {
  let excluded: [String]
  let tip: String

  /// `<A>[,<A>…]..<B>`
  var words: String { "\(excluded.joined(separator: ","))..\(tip)" }

  /// In whatever order the commits before it are given.
  func isTheSame(as other: NamedRange) -> Bool {
    tip == other.tip && Set(excluded) == Set(other.excluded)
  }
}

/// Which range of a clone a reviewer has its turn of.
enum RangeAsked: Equatable {
  /// The one that `rangeToReview` finds, where a time is given only once it is due by then.
  case next(dueAt: Date?)
  /// That one alone, due or not, for as long as it is still to be made (`rangeNamed`).
  case named(NamedRange)
}

/// What `rangeNamed` found in a clone.
enum RangeNamed: Equatable {
  case toBeMade(ReviewRange)
  case noLonger(why: String)
}

/// What `rangeToReview` found in a clone.
enum RangeFound: Equatable {
  /// The reviewer has no finished line the default branch reaches: its ranges begin after this tip, which a start line
  /// is to be noted on.
  case start(tip: String)
  /// The default branch's tip is reviewed already.
  case reviewed(tip: String)
  /// The default branch's tip ends a range that the reviewer is given no more (`rangesPassedOver`): nothing waits, and it
  /// is not reviewed.
  case passedOver(tip: String)
  case range(ReviewRange)
}

/// Every line `reviewer` noted on a commit of the clone's repository, as `fetchForReviews` fetched them: none where the ref
/// holds no note any more, or blank ones alone.
func linesNoted(by reviewer: String, in clone: String) throws -> [String] {
  let ref = "\(reviewNotesFetched)\(reviewer)"
  guard !(try answer(git(["for-each-ref", "--format=%(refname)", ref]), in: clone)).isEmpty else {
    return []
  }
  // whatever a user's settings and attributes say: a line with its number before it is read as no line of a reviewer's, and
  // a note taken for binary has none, so that the ranges would begin anew at the tip, past the commits that wait
  let words = git([
    "grep", "--no-color", "--no-line-number", "--no-column", "--basic-regexp", "--text", "-h", "-e",
    ".", ref,
  ])
  let (end, lines, errors) = try attemptWithErrorsApart(words, in: clone)
  // git grep ends with 1 where no line matches, and so it does, with an error said, where a note's object is not there
  if end == .exited(1), lines.isEmpty, errors.isEmpty { return [] }
  guard end == .exited(0) else {
    throw Refused(
      "\(why(errors))\n\(named(words)) over \(ref) in \(clone) ended with \(end)", end: end)
  }
  return lines.split(separator: "\n").map(String.init)
}

/// What mends a clone that lacks a thing git was asked of, a sentence of its own on the last line of a refusal. A partial
/// clone lacks what it did not fetch yet, in which git fsck finds no fault: it asks origin for each thing as it is read.
func mendOfWhatIsLacking(in clone: String) throws -> String {
  try isAPartialClone(clone)
    ? "this is a partial clone, which asks origin for what it lacks as it is read, and origin did not give this: git "
      + "fetch origin there says whether it answers: mend that, then run the command again"
    : "git fsck run there names what the clone lacks: mend that, or clone it again, then run the command again"
}

func isAPartialClone(_ clone: String) throws -> Bool {
  try answerWhereItPasses(
    git(["config", "--get-regexp", #"^(remote\..*\.promisor|extensions\.partialclone)$"#]),
    in: clone) != nil
}

/// The commit `name` names, whole, nil where it names none that `clone` holds: the one way a commit is looked up, for a
/// command that is given one too. What git warns of beside the commit is no part of it. Where git cannot read the commit,
/// or tells of a fault that may be why it finds none, that is no such answer, and is refused with `what` as what is not
/// known and with git's words. The name of a file's or a tree's object is refused as that, as nothing is wrong with the clone
/// then.
func commitNamed(_ name: String, whichTells what: String, in clone: String) throws
  -> String?
{
  let (end, commit, errors) = try attemptWithErrorsApart(
    git(["rev-parse", "--verify", "--quiet", "\(name)^{commit}"]), in: clone)
  if end == .exited(0) { return commit }
  let named = try answerWhereItPasses(
    git(["rev-parse", "--verify", "--quiet", "\(name)^{}"]), in: clone)
  if let named, !named.isEmpty,
    let kind = try answerWhereItPasses(git(["cat-file", "-t", named]), in: clone), kind != "commit"
  {
    throw Refused(
      "\(name) names a \(kind) in \(clone), and no commit: give the id of a commit, as git log names them"
    )
  }
  var why = "git rev-parse ended with \(end): \(errors)"
  // of a name of nothing it ends with 1 and prints nothing, and so it does of a ref that stands and its commit does not
  if end == .exited(1), errors.isEmpty {
    let ref = try answerWhereItPasses(
      git(["rev-parse", "--verify", "--quiet", "--symbolic-full-name", name]), in: clone)
    guard let ref, !ref.isEmpty else { return nil }
    why = "the ref stands there and its commit does not: \(ref)"
  }
  throw Refused(
    "\(what) is not known in \(clone), as \(why)\n\(try mendOfWhatIsLacking(in: clone))")
}

/// Whether `tip`, which a refusal calls `name`, reaches `commit`, both of them commits that `clone` holds (`commitNamed`).
func isReached(_ commit: String, by tip: String, called name: String, in clone: String) throws
  -> Bool
{
  let (end, text) = try attempt(git(["merge-base", "--is-ancestor", commit, tip]), in: clone)
  switch end {
  case .exited(0): return true
  case .exited(1): return false
  default:
    throw Refused(
      "whether \(name) reaches \(commit.prefix(12)) is not known in \(clone), as git merge-base --is-ancestor ended with "
        + "\(end): \(text.asOneLog)\n\(try mendOfWhatIsLacking(in: clone))")
  }
}

/// A start line of a reviewer's notes and the commit it names, whole.
struct StartNoted: Equatable {
  let line: String
  let tip: String
}

/// Each start line `reviewer` noted, but of those whose commit the clone lacks, as of a branch rebased since.
func startsNoted(by reviewer: String, lines: [String], in clone: String) throws -> [StartNoted] {
  try lines.compactMap { line in
    guard let read = RangeLine(line), read.reviewer == reviewer, read.end == .start else {
      return nil
    }
    let asked = "whether \(read.tip.prefix(12)) of a start line is a commit"
    return try commitNamed(read.tip, whichTells: asked, in: clone).map {
      StartNoted(line: line, tip: $0)
    }
  }
}

/// When git committed `commit`.
func timeCommitted(_ commit: String, in clone: String) throws -> Date {
  let given = try answer(git(["show", "-s", "--format=%ct", commit]), in: clone)
  guard let seconds = TimeInterval(given) else {
    throw Refused("git show -s --format=%ct \(commit) gave \(given), which is no time in seconds")
  }
  return Date(timeIntervalSince1970: seconds)
}

/// When `line` was first among the notes of `reviewer`, by the commit of their ref that wrote it: the line itself holds no
/// time, and the commit it is noted on may be days older.
func timeNoted(_ line: String, by reviewer: String, in clone: String) throws -> Date {
  let ref = "\(reviewNotesFetched)\(reviewer)"
  // each commit that changed how often the line stands in a file: one that took it out and one that noted it again too
  let commits = try answer(git(["log", "--format=%H", "-S\(line)", ref]), in: clone)
    .split(separator: "\n").map(String.init)
  let times = try commits.map { try timeCommitted($0, in: clone) }
  guard let first = times.min() else {
    throw Refused(
      "no commit of \(ref) in \(clone) wrote the line \(line), so when it was noted is not known\n\(try mendOfWhatIsLacking(in: clone))"
    )
  }
  return first
}

/// Origin's default branch as `clone` knows it, `refs/remotes/origin/<name>`, and its last commit, whole. Refused where
/// refs/remotes/origin/HEAD names a ref that is gone too, as a fetch that prunes leaves it once the branch was renamed.
func defaultBranch(of clone: String) throws -> (branch: String, tip: String) {
  func unknown(_ why: String) -> Refused {
    Refused(
      "\(clone) does not know origin's default branch, as refs/remotes/origin/HEAD names \(why): set it with git remote "
        + "set-head origin --auto, then run the command again")
  }
  let head = try answerWhereItPasses(
    git(["symbolic-ref", "--quiet", "refs/remotes/origin/HEAD"]), in: clone)
  guard let head, head.hasPrefix("refs/remotes/origin/") else { throw unknown("none") }
  let last = "the last commit of \(head)"
  if let tip = try commitNamed(head, whichTells: last, in: clone) { return (head, tip) }
  throw unknown("\(head), which is gone there")
}

/// Those of `rangesBeganAfter` that count, whole: the commits of the clone that `tip` of `branch` reaches, as the old
/// program noted every branch and a branch rebased or deleted since holds commits the default branch does not. What was
/// passed over is said. Where none counts the reviewer has not begun: its ranges will begin after the tip.
private func beganAfter(
  by reviewer: String, lines: [String], in clone: String, branch: String, tip: String
) throws -> (counted: [String], said: [String]) {
  var said: [String] = []
  var counted: [String] = []
  for given in rangesBeganAfter(by: reviewer, lines: lines) {
    let its = "\(given.prefix(12)), after which a line has the ranges of \(reviewer) begin,"
    let asked = "whether \(its) is a commit"
    guard let commit = try commitNamed(given, whichTells: asked, in: clone) else {
      said.append("\(its) is no commit of this clone, so it is passed over")
      continue
    }
    guard try isReached(commit, by: tip, called: branch, in: clone) else {
      said.append("\(its) is no commit that \(branch) reaches, so it is passed over")
      continue
    }
    if !counted.contains(commit) { counted.append(commit) }
  }
  return (counted, said)
}

/// Whether `reviewer` has begun its ranges in `clone`, as `rangeToReview` finds it: a range that failed, or whose
/// reviewer's quota was spent, is no beginning, nor one of which a part has no count.
func hasBegunItsRanges(_ reviewer: String, lines: [String], in clone: String) throws -> Bool {
  // before the default branch is asked for, which only a line that may count needs
  guard !rangesBeganAfter(by: reviewer, lines: lines).isEmpty else { return false }
  let (branch, tip) = try defaultBranch(of: clone)
  return try !beganAfter(by: reviewer, lines: lines, in: clone, branch: branch, tip: tip).counted
    .isEmpty
}

/// The commits of `range`, nil where `clone` holds one of those it begins after or its last no more, or `tip`, which a refusal
/// calls `name`, does not reach it, as of a branch that was rewritten since.
func commits(of range: NamedRange, reachedBy tip: String, called name: String, in clone: String)
  throws -> Set<String>?
{
  for given in range.excluded + [range.tip] {
    let asked = "whether \(given.prefix(12)) of the line of a range is a commit"
    guard let commit = try commitNamed(given, whichTells: asked, in: clone),
      try isReached(commit, by: tip, called: name, in: clone)
    else { return nil }
  }
  let words = git(["rev-list", range.tip] + range.excluded.map { "^\($0)" })
  return Set(try answer(words, in: clone).split(separator: "\n").map(String.init))
}

/// Where the ranges of a reviewer begin in a clone, and how far they can go.
private struct WhereRangesBegin {
  let clone: String
  let reviewer: String
  let branch: String
  /// The last commit of `branch`.
  let last: String
  /// Every line of the reviewer's notes.
  let lines: [String]
  /// The commits that its next range begins after: empty where it has not begun.
  let excluded: [String]
  /// What was passed over (`beganAfter`).
  let said: [String]

  init(by reviewer: String, in clone: String) throws {
    (self.clone, self.reviewer) = (clone, reviewer)
    (branch, last) = try defaultBranch(of: clone)
    lines = try linesNoted(by: reviewer, in: clone)
    let counted: [String]
    (counted, said) = try beganAfter(
      by: reviewer, lines: lines, in: clone, branch: branch, tip: last)
    excluded =
      counted.isEmpty
      ? []
      : try answer(git(["merge-base", "--independent"] + counted), in: clone)
        .split(separator: "\n").map(String.init).sorted()
  }

  /// The commits after those up to `commit`, the oldest first, or those of its own line alone.
  func waiting(upTo commit: String, ofItsOwnLine: Bool = false) throws -> [String] {
    let order = ofItsOwnLine ? "--first-parent" : "--topo-order"
    return try answer(
      git(["rev-list", "--reverse", order, commit] + excluded.map { "^\($0)" }), in: clone
    ).split(separator: "\n").map(String.init)
  }

  /// How many commits the next range holds at the most, where `bound` is the reviewer's own number: no more than half of each
  /// range that came to its bound and whose last commit the reviewer has not passed since, and why, where that is less.
  func mostCommits(atMost bound: Int) throws -> (count: Int, why: String?) {
    var (most, why): (Int, String?) = (bound, nil)
    var seen: [NamedRange] = []
    for line in lines.compactMap(RangeLine.init) where line.reviewer == reviewer {
      guard case .atTheBound(_, let minutes) = line.end, !seen.contains(where: line.range.isTheSame)
      else { continue }
      seen.append(line.range)
      guard let held = try commits(of: line.range, reachedBy: last, called: branch, in: clone),
        try !waiting(upTo: line.tip).isEmpty
      else { continue }
      let half = max(1, held.count / 2)
      guard half < most else { continue }
      most = half
      why =
        "a range of \(held.count) commits up to \(line.tip.prefix(12)) came to its bound of \(minutes) minutes, so until "
        + "the ranges of \(reviewer) have passed that commit each holds \(half) at the most"
    }
    return (most, why)
  }

  /// The ranges that the next one begins right after, though the reviewer read them whole at no time.
  var passedOver: [NamedRange] {
    let finished = Set(
      lines.compactMap(RangeLine.init).compactMap { line in
        if case .points = line.end, line.reviewer == reviewer, line.part == nil {
          line.tip
        } else {
          nil
        }
      })
    return rangesPassedOver(by: reviewer, lines: lines).filter {
      excluded.contains($0.tip) && !finished.contains($0.tip)
    }
  }

  /// The range of `commits`, `first` the first of them, up to `tip`, where `all` wait.
  func range(
    upTo tip: String, of commits: [String], from first: String, where all: Int, isFull: Bool
  )
    throws -> ReviewRange
  {
    // the newest failed line of R2 on this tip, as lines stand in their order of time, whatever line of a spent quota
    // stands after it; one finished would have ended the range above. A line at the bound is waited after by the same range
    // alone: the last of the smaller ones ends at that tip too, and is no second try
    let range = NamedRange(excluded: excluded, tip: tip)
    var failedAt: Date?
    for line in lines.compactMap(RangeLine.init)
    where line.reviewer == reviewer && tip.hasPrefix(line.tip) {
      switch line.end {
      case .failed(let at?, _): failedAt = rangeLineTime(at)
      case .atTheBound(let at, _) where line.range.isTheSame(as: range):
        failedAt = rangeLineTime(at)
      case .failed(nil, _), .atTheBound, .points, .quotaSpent, .start: continue
      }
    }
    let firstCommitted = try timeCommitted(first, in: clone)
    let due = rangeDue(
      firstCommitted: firstCommitted, tipCommitted: try timeCommitted(tip, in: clone),
      failedOnTipAt: failedAt, isFull: isFull)
    return ReviewRange(
      branch: branch, tip: tip, excluded: excluded, commits: commits, due: due,
      behind: CommitsBehind(commits: all, since: firstCommitted))
  }
}

/// The range `named` of `clone`, by the notes fetched into `reviewNotesFetched`, where `reviewer` is still to review it: its
/// ranges begin after exactly those commits, and the default branch, which may have moved on past it, holds its last commit,
/// which the reviewer has not reviewed. Else why it is to be made no longer. How many commits it holds is not asked: it was
/// cut by the machine that names it.
func rangeNamed(_ named: NamedRange, in clone: String, by reviewer: String) throws -> RangeNamed {
  let begin = try WhereRangesBegin(by: reviewer, in: clone)
  let short = named.tip.prefix(12)
  let asked = "whether \(short), the last commit of the range, is a commit"
  guard let tip = try commitNamed(named.tip, whichTells: asked, in: clone),
    try isReached(tip, by: begin.last, called: begin.branch, in: clone)
  else { return .noLonger(why: "\(begin.branch) does not hold its last commit, \(short)") }
  guard Set(begin.excluded) == Set(named.excluded) else {
    let after = begin.excluded.map { String($0.prefix(12)) }.joined(separator: ", ")
    return .noLonger(
      why: begin.excluded.isEmpty
        ? "no line of \(reviewer) says where its ranges begin"
        : "the ranges of \(reviewer) begin after \(after) now")
  }
  let commits = try begin.waiting(upTo: tip)
  guard let first = commits.first else {
    return .noLonger(why: "\(reviewer) has reviewed its last commit, \(short)")
  }
  let all = try begin.waiting(upTo: begin.last).count
  return .toBeMade(
    try begin.range(
      upTo: tip, of: commits, from: first, where: all, isFull: all > commits.count))
}

/// Why nothing that came of a review of the range `named` is to be written any more, by the notes fetched into
/// `reviewNotesFetched`: another machine noted that review, a failed one too, since `before` were all the lines of `reviewer`,
/// or it is to be made no longer (`rangeNamed`). nil where it still is.
func whyNoLongerWritten(
  _ named: NamedRange, in clone: String, by reviewer: String, since before: Set<String>
) throws -> String? {
  if case .noLonger(let why) = try rangeNamed(named, in: clone, by: reviewer) { return why }
  let new = try linesNoted(by: reviewer, in: clone).first { line in
    guard !before.contains(line), let read = RangeLine(line) else { return false }
    return read.reviewer == reviewer && read.range.isTheSame(as: named)
  }
  return new.map { "another machine noted it meanwhile: \($0)" }
}

/// The range of origin's default branch in `clone` that `reviewer` has not reviewed, from the notes fetched into
/// `reviewNotesFetched` (the caller fetches origin and its notes first), and what was passed over, each said as a line
/// (`beganAfter`). It holds `own` commits at the most, its reviewer's own number (`Reviewer.rangeCommits`), which has no
/// default, so that nobody who looks for a range leaves it out, and fewer after a range that came to its bound
/// (`mostCommits`).
func rangeToReview(
  in clone: String, by reviewer: String, commitsAtMost own: Int
) throws -> (found: RangeFound, said: [String]) {
  let begin = try WhereRangesBegin(by: reviewer, in: clone)
  var (tip, said) = (begin.last, begin.said)
  guard !begin.excluded.isEmpty else { return (.start(tip: tip), said) }
  let passedOver = begin.passedOver
  said += passedOver.map {
    "the range \($0.words) came to its bound \(triesAtTheBound) times, so the ranges of \(reviewer) begin after it, and it is "
      + "reviewed by nobody of that name: the finding failed-range-\($0.tip.prefix(12))-\(reviewer) names its commits"
  }
  let (bound, whyFewer) = try begin.mostCommits(atMost: own)
  var commits = try begin.waiting(upTo: tip)
  let all = commits.count
  let isFull = all > bound
  if isFull {
    let line = try begin.waiting(upTo: tip, ofItsOwnLine: true)
    // the first of the line is taken however many commits it merges, as none before it is left to end at
    for (index, commit) in line.enumerated() {
      let toIt = try begin.waiting(upTo: commit)
      guard index == 0 || toIt.count <= bound else { break }
      (tip, commits) = (commit, toIt)
    }
    if let whyFewer { said.append(whyFewer) }
    said.append(
      "\(all) commits wait, so the range ends at \(tip.prefix(12)), \(commits.count) of them, and the rest are the "
        + "next range")
  }
  guard let first = commits.first else {
    return (
      passedOver.contains { $0.tip == tip } ? .passedOver(tip: tip) : .reviewed(tip: tip), said
    )
  }
  let range = try begin.range(upTo: tip, of: commits, from: first, where: all, isFull: isFull)
  return (.range(range), said)
}

/// How the reviewer's copy of a range was made (`copyOfARange`).
enum RangeCopyForm: Equatable {
  /// A shallow clone of the range's history, cut at A, with no remote.
  case history
  /// A repository of one commit of the tip's tree without the paths left out, and beside it the differences and a
  /// file for each commit, made so as `why` says.
  case lastTree(why: String)
}

/// The reviewer's copy of `range` of `clone`: in `copy`, a folder not yet there, and in `beside`, made only for the
/// last tree's form. Neither holds a file of a path `leftOutOfAReview` names, nor an object of a commit before A.
///
/// The history's form is taken where the range is a line of commits on from one A, each of one parent, and no tree of A
/// or of the range holds a path left out: it is fetched over `file://`, as a clone of a local path takes every object
/// and may link them, to the depth of the range and A, by the commit's hash, and gets no remote. Else the copy is the
/// tip's tree without those paths, each file as committed (`withCommittedBytes`), committed alone, and `beside` holds `whole-from-<A12>.diff` for each A and
/// `commits/<n>-<short>.patch` for each commit, the oldest first, each without those paths, as a commit that adds and
/// removes a secret's file carries it in its patch.
func copyOfARange(_ range: ReviewRange, of clone: String, into copy: String, beside: String)
  throws -> RangeCopyForm
{
  let why = try whyNoHistory(of: range, in: clone)
  let plain = noConfigOfTheUser
  guard let why else {
    try FileManager.default.createDirectory(atPath: copy, withIntermediateDirectories: true)
    _ = try answer(
      gitThatMakesARepository(
        .initialized,
        ["--initial-branch=main", "--object-format=\(try kindOfIds(in: clone))", copy]),
      environment: .ofThisProcess(adding: plain))
    // the clone's own git, whose words these are and which git fetch gives none of its variables of a repository: by the
    // clone's info/grafts it would give a commit's other parent too, with files that no look at the range has seen
    let pack =
      "env \(variablesOfEachGit.map { "\($0)=\($1)" }.joined(separator: " ")) git "
      + "-c uploadpack.allowAnySHA1InWant=true upload-pack"
    _ = try answer(
      git([
        "-C", copy, "fetch", "--quiet", "--no-tags", "--depth=\(range.commits.count + 1)",
        "--upload-pack=\(pack)", URL(fileURLWithPath: clone).absoluteString, range.tip,
      ]), stoppingAfter: networkBound)
    _ = try answer(
      git(["-C", copy, "reset", "--quiet", "--hard", range.tip]),
      environment: .ofThisProcess(adding: plain))
    try FileManager.default.removeItem(atPath: "\(copy)/.git/FETCH_HEAD")
    return .history
  }
  try commitTheTree(of: range.tip, in: clone, into: copy)
  let leftOut = ["--", "."] + leftOutPathspecs(excluding: true)
  try FileManager.default.createDirectory(atPath: beside, withIntermediateDirectories: true)
  try withCommittedBytes(of: clone) { repository, environment in
    for excluded in range.excluded {
      // by git itself, as a text of this program's would hold no byte that is no UTF-8
      try write(
        whatIsPrintedBy: git(["diff", "--no-color", excluded, range.tip] + leftOut),
        to: "\(beside)/whole-from-\(excluded.prefix(12)).diff", in: repository,
        environment: .ofThisProcess(adding: environment))
    }
  }
  try writePatches(of: range.commits, in: clone, into: "\(beside)/commits", words: leftOut)
  return .lastTree(why: why)
}

/// `copy`, a folder not yet there, made a repository of one commit of the tree of `commit`, without the paths left out of a
/// review, and with no remote.
func commitTheTree(of commit: String, in clone: String, into copy: String) throws {
  try FileManager.default.createDirectory(atPath: copy, withIntermediateDirectories: true)
  let own = [
    "-c", "user.name=one-gate", "-c", "user.email=one-gate@localhost", "-c", "commit.gpgSign=false",
  ]
  let plain = ProgramEnvironment.ofThisProcess(adding: noConfigOfTheUser)
  _ = try answer(
    gitThatMakesARepository(.initialized, ["--initial-branch=main", copy]), environment: plain)
  try writeTreeForReview(of: commit, in: clone, into: copy)
  _ = try answer(git(["-C", copy, "add", "--all", "--force"]), environment: plain)
  _ = try answer(
    git(
      ["-C", copy] + own
        + ["commit", "--quiet", "--allow-empty", "--message", "The tree of \(commit)"]),
    environment: plain)
}

/// Each of `commits`, in their order, written as `<n>-<commit>.patch` into `folder`, made here, with its message and its
/// changes, those of the paths that `words`, git's from the -- on, name. By git itself, as a text of this program's would
/// hold no byte that is no UTF-8.
func writePatches(
  of commits: [String], in clone: String, into folder: String, ofPathsAsWritten: Bool = false,
  words: [String]
) throws {
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  try withCommittedBytes(of: clone) { repository, environment in
    for (index, commit) in commits.enumerated() {
      let number = String(index + 1)
      let name =
        String(repeating: "0", count: max(0, 4 - number.count)) + number
        + "-\(commit.prefix(12)).patch"
      try write(
        whatIsPrintedBy: git(
          (ofPathsAsWritten ? ["--literal-pathspecs"] : []) + [
            "show", "--no-color", "--format=fuller", "--patch", "--diff-merges=first-parent",
            commit,
          ] + words), to: "\(folder)/\(name)", in: repository,
        environment: .ofThisProcess(adding: environment))
    }
  }
}

/// Why the range's history cannot be its copy, nil where it can (`copyOfARange`).
private func whyNoHistory(of range: ReviewRange, in clone: String) throws -> String? {
  guard range.excluded.count == 1, let first = range.commits.first else {
    return
      "the range begins after \(range.excluded.count) commits, so it is no line of commits on from one"
  }
  var parentOf: [String: [String]] = [:]
  for line in try answer(
    git(["rev-list", "--parents", range.tip] + range.excluded.map { "^\($0)" }), in: clone
  ).split(separator: "\n") {
    let words = line.split(separator: " ").map(String.init)
    parentOf[words[0]] = Array(words.dropFirst())
  }
  if let merge = range.commits.first(where: { parentOf[$0]?.count != 1 }) {
    return "its commit \(merge.prefix(12)) has \(parentOf[merge]?.count ?? 0) parents"
  }
  guard parentOf[first] == range.excluded else {
    return "its first commit \(first.prefix(12)) is no child of \(range.excluded[0].prefix(12))"
  }
  // a tree's paths as a difference from the empty tree, as ls-tree takes no glob
  let empty = try answer(git(["hash-object", "-t", "tree", "/dev/null"]), in: clone)
  for commit in range.excluded + range.commits {
    let held = try answer(
      git(
        ["diff", "--no-color", "--no-renames", "--name-only", "-z", empty, commit, "--"]
          + leftOutPathspecs(excluding: false)), in: clone)
    if let path = held.split(separator: "\0").first {
      return "the tree of \(commit.prefix(12)) holds \(path), a path left out of a review"
    }
  }
  return nil
}
