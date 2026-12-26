import Foundation

/// How long a range's turn may run: longer than a plan's, as a range holds more to read. The points that a reviewer had
/// written by then are kept.
let rangeReviewBound = 90 * 60

/// The end of the prompt of a review of `commit` of `clone` whose copy the reviewer builds in: what it may do there, and
/// how each point is written, which OneGate reads. The tests are run by the program whose description the commit has, as a
/// repository that has not moved from the former one is reviewed too, and by hand: a run by hand is the machine's own and in
/// no container (`RunByHand`), where `--all` makes one on Linux by docker, which no sandbox has. `bound` is the seconds that
/// the review has, which no reviewer could know else.
func howToReviewInACopy(of commit: String, in clone: String, closed: ClosedHosts?, bound: Int)
  throws
  -> String
{
  let holding = try Repository(holding: clone)
  let isOfTheFormer = try hasNotMoved { try holding.blob($0, of: commit) != nil }
  let (program, file) =
    isOfTheFormer ? (formerProgram, formerDescriptionFile) : ("one-gate", descriptionFile)
  return """
    The folder is yours to build and write in, and the tools of this machine are on the PATH. Prove a point by running \
    it where you can, and say in it the command and the end of its output, or that you ran none and why. A repository \
    with a \(file) runs its tests by `\(program) test --step <part>/<step> --filter <text>`, and `\(program) test \
    <part>` runs every check and step of a part, which may take longer than you have; `\(program) test --all` does not run \
    here, as it needs docker. You are in a sandbox with the internet and without docker, \
    keys and the services of this machine: a test that fails for want of those is no fault of what you review.\(closed.map { "\n\n\($0.told)" } ?? "")

    Write each point as a file of its own: /review/found/<n>.md, numbered from 1, its first line `# <one-line \
    title>`, then the sections Where, What is wrong, How checked, Proof. Where names each file the point is about by its \
    whole path from the repository's root, those that the fault breaks too. A proof (a test, a script, a patch) goes \
    in the folder /review/found/<n>/ as regular files. It is pushed as it is, so a made-up key in it (an API key, \
    a token, a private key) is put together from two pieces as the proof runs, and a proof that holds a whole one \
    is left out. You have \(bound / 60) minutes, and are ended then: write each point's file as soon as you have checked that \
    point, and not at the end. What stands in /review/found by then is kept, and all else is lost. \
    Nothing found is a normal answer, which leaves nothing in /review/found: 0 points beside anything \
    there, as the folder of a point that did not hold, is a failed review.
    """
}

/// The prompt of a range: the machine's words, then what is given, what is reviewed, and how to answer
/// (`howToReviewInACopy`). `notReviewed` are the entries that count for the range (`RangeNotReviewed`), and `bound` is the
/// seconds that the review has. Where `isBegunBefore`, the titles that `titlesKept` gives stand beside the copy.
func rangePrompt(
  own: String, repository: String, in clone: String, range: ReviewRange, form: RangeCopyForm,
  notReviewed: [PathNotReviewed], closed: ClosedHosts?, bound: Int, isBegunBefore: Bool
) throws -> String {
  let leftOut = leftOutOfAReview.joined(separator: " ")
  let count = "\(range.commits.count) commit\(range.commits.count == 1 ? "" : "s")"
  let given =
    switch form {
    case .history:
      "Your working folder, /review/repository/\(repository), is a clone of the range's history cut at "
        + "\(range.excluded[0]): git log, git show and git diff \(range.excluded[0]) HEAD read the range."
    case .lastTree(let why):
      "Your working folder, /review/repository/\(repository), is the tip's tree alone, as \(why). /review/range holds "
        + "whole-from-<A>.diff, the difference from each commit the range begins after, and "
        + "commits/<n>-<commit>.patch, each commit of the range with its message, the oldest first."
    }
  // without the files the package would not build, and no test could prove a point
  let standing =
    notReviewed.isEmpty
    ? ""
    : " These paths are not reviewed, by \"\(DescriptionKey.notReviewed.rawValue)\" of \(descriptionFile): "
      + "\(named(notReviewed)). Their files are in your folder so that it builds and its tests run: raise no point about "
      + "them. One exception: a fault in one of them that breaks what is under review is a point, which names the file at "
      + "fault and each file outside those paths that it breaks. \(descriptionFile) is reviewed itself, a change of those "
      + "entries too."
  let raised =
    isBegunBefore
    ? " /review/range/raised.txt holds the titles of the points that you raised of commits of this range in a review that was "
      + "ended before it had read them all: raise none of them again."
    : ""
  return own.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + """
    The repository is \(repository). Review the range \(range.words) of its default branch, \(count). \(given) The \
    paths that may hold secrets are left out (\(leftOut)).\(standing)\(raised)

    \(try howToReviewInACopy(of: range.tip, in: clone, closed: closed, bound: bound)) \
    The last line of your answer is `Points raised: <n>`, the \
    number of point files you wrote (0 for nothing found).
    """
}

/// The range of a clone reviewed by one of the machine's reviewers, under its lock, and the end noted on origin as R2's
/// line on the range's tip: its points written as findings first, in one commit with their proofs, and a failure as the
/// range's failed finding. A spent quota says nothing of the commits: it is said, noted nowhere and written as no finding,
/// so the range stays due as it was, and the next run tries it again. The range that is `asked` for is looked for once the
/// lock is held, as another run may have had it meanwhile: nil, and said, where none is left, or where the one that is left
/// is not due by the time that is given, as one that failed meanwhile. A range that is named may be another machine's too,
/// so origin's notes are fetched again just before anything of it is written: where it was noted by then
/// (`whyNoLongerWritten`), nothing is written, noted or told, and it is nil. A review that finished closes the failed findings
/// of the reviewer whose tip it holds, as reviewed. Where findings of the tip and the reviewer stand with no note (a
/// run ended between its two pushes), the note is written from them and nothing is reviewed. What is wrong with the
/// machine, for any range, is refused before the range is begun; any error past that is the range's failure, noted as
/// one, as a range with no note would be the one due longest at each run, and hold back every other. One whose every commit
/// changes only paths that are not reviewed starts no reviewer, and is noted as finished with 0 points: with no `agent` that
/// alone is asked, as such a range takes no place of a run's and is given to no command, and any other is left, and nil.
///
/// A review that came to its `bound` is a failure whose points are kept: each is a finding, in the one commit with the failed
/// one, and each of these holds the line that is to be noted, by which a run that ended before it noted that is completed
/// (`noteTheEndsThatStand`). Where it is the last try that the reviewer is given of the range (`rangesPassedOver`), the line has
/// beside it what a finished one has, as no later range holds these commits. How far it came is told to `reaches`.
func reviewRange(
  of clone: String, by reviewer: Reviewer, as agent: Agent?, shown: [String], findings: String,
  home: String, _ asked: RangeAsked, bound: Int = rangeReviewBound,
  reaches: (StageOfATurn) -> Void = { _ in }, say: (Line) -> Void
) throws -> RangeTurn? {
  let began = ContinuousClock.now
  let repository = try reviewedName(of: clone)
  var stage = StageOfATurn.beforeTheReviewer
  func comes(to next: StageOfATurn) {
    stage = next
    reaches(next)
  }
  return try inTurn(of: reviewer, repository, home: home, say: say) {
    try fetchForReviews(clone, say: say)
    /// The range that is asked for, by the notes as they were fetched last: nil, and said, where there is none.
    func rangeAsked() throws -> ReviewRange? {
      switch asked {
      case .named(let named):
        switch try rangeNamed(named, in: clone, by: reviewer.name) {
        case .toBeMade(let found): return found
        case .noLonger(let why):
          say(
            .passed("one-gate review: the range \(named.words) is to be made no longer, as \(why)"))
          return nil
        }
      case .next(let dueAt): return try nextRange(of: clone, by: reviewer, dueAt: dueAt, say: say)
      }
    }
    let again =
      switch asked {
      case .named(let named): NamedReview(reviewer: reviewer.name, kind: .range(named)).command
      case .next: "one-gate review range"
      }
    guard var range = try rangeAsked() else { return nil }
    let written = try withFindings(at: findings, home: home, say: say) { findings in
      try findings.of(repository).filter { $0["reviewer"] == reviewer.name }
    }
    let stood = try noteTheEndsThatStand(
      of: clone, by: reviewer, among: written, asked, again: "\(again) in \(clone)",
      reaches: { comes(to: $0) }, say: say)
    if let stood {
      if case .named = asked { return .ended(stood) }
      // whose note says nothing of the range that is had after it
      comes(to: .beforeTheReviewer)
      try fetchForReviews(clone, say: say)
      guard let next = try rangeAsked() else { return nil }
      range = next
    }
    let linesBefore = try linesNoted(by: reviewer.name, in: clone)
    let before = Set(linesBefore)
    let isTheLastTry = hasComeToItsBound(range.named, by: reviewer.name, lines: linesBefore)
    /// Whether what came of the range may be written: always, but of one that was named, where another machine noted it since
    /// then, which is said. It is asked just before each writing, and again before a push that another one came before.
    func mayBeWritten() throws -> Bool {
      if case .named(let named) = asked {
        let why = try lookingAgain {
          try fetchReviewNotes(repository: clone, bound: networkBound, say: say)
          return try whyNoLongerWritten(named, in: clone, by: reviewer.name, since: before)
        }
        if let why {
          say(
            .passed(
              "one-gate review: nothing of the range \(named.words) is written, as it is to be made no longer: \(why)"
            ))
          return false
        }
      }
      comes(to: stage.asItWrites)
      return true
    }
    let reviewed = range.words
    say(
      .passed(
        "one-gate review: the range \(reviewed) of \(repository), \(range.commits.count) commits, by "
          + "\(reviewer.name) (\(reviewer.model))"))
    // a range that cannot be looked at fails, and is noted so, as any other does
    var notReviewed = RangeNotReviewed.notLookedAt
    var notLookedAt: (any Error)?
    do { notReviewed = try RangeNotReviewed(range, of: clone) } catch {
      try refuseIfInterrupted()
      notLookedAt = error
    }
    func asksForAReviewer() -> RangeTurn? {
      sayNoRange(
        of: clone, as: "the one up to \(range.tip.prefix(12)) asks for a reviewer now", say: say)
      return nil
    }
    guard agent != nil || notReviewed.isNoneToReview else { return asksForAReviewer() }
    for line in notReviewed.said { say(.passed("one-gate review: \(line)")) }
    let answer =
      "\(home)/\(reviewsFolderInHome)/\(repository)/\(range.tip)-range-\(reviewer.name).txt"
    /// The line noted, nil for an end that is noted nowhere.
    func note(_ end: RangeReviewEnd) throws -> String? {
      guard
        let line = rangeNoteLine(reviewer, excluded: range.excluded, tip: range.tip, end: end)
      else { return nil }
      var beside: [String] = []
      // a failed range is in the next one, whose note says of the same commits what this one's would, but for one that is
      // given to the reviewer no more
      if end.isTheLast(ofARangeThatIs: isTheLastTry) {
        beside = notReviewed.lines(of: reviewer, reviewed: reviewed)
      }
      try appendNote(
        [line] + beside, on: range.tip, of: reviewer, in: clone, again: "\(again) in \(clone)",
        answer: answer, say: say)
      comes(to: .noted)
      for other in beside { say(.passed("one-gate review: noted beside its end: \(other)")) }
      return line
    }
    /// Said last, so that a fault of it hides nothing of how the range ended, and not of one that was named, whose end is all
    /// that is asked for.
    func sayWhatWent() throws {
      if case .named = asked { return }
      guard !notReviewed.went.isEmpty else { return }
      try fetchForReviews(clone, say: say)
      try sayWhatIsToBeRead(
        in: clone, by: [reviewer], findings: findings, home: home, wentIn: range.tip, say: say)
    }
    let prefix = "\(repository)/range-\(range.tip.prefix(12))-\(reviewer.name)-"
    let standing = written.filter { $0.id.hasPrefix(prefix) }
    let hasAnEnd = !standing.isEmpty || notReviewed.isNoneToReview
    if hasAnEnd, try !mayBeWritten() { return nil }
    if !standing.isEmpty, let line = try note(.points(standing.count)) {
      say(
        .passed(
          "one-gate review: \(standing.count) findings of \(range.tip.prefix(12)) by \(reviewer.name) stood with no "
            + "note, as a run ended between its pushes, so nothing is reviewed and the note is \(line)"
        ))
      try sayWhatWent()
      return .ended(.points(standing.count))
    }
    if notReviewed.isNoneToReview, let line = try note(.points(0)) {
      say(
        .passed(
          "one-gate review: no reviewer was started, as each commit of the range changes only paths that are not "
            + "reviewed, \(named(notReviewed.counting)): noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line) "
            + "(\(seconds(since: began))s)"))
      return .passedOver
    }
    guard let agent else { return asksForAReviewer() }
    // one that could not be looked at fails with no reviewer started
    let closed =
      notLookedAt == nil
      ? try closedHosts(of: clone, beginsAfter: range.excluded, say: say) : nil
    // for a review that is made here alone, as a machine that gives each to a command may have no systemd to ask
    try removeWhatEndedReviewsLeft(home: home, say: say)
    let underReview = RangeUnderReview(
      range: range, clone: clone, repository: repository, reviewer: reviewer, agent: agent,
      notReviewed: notReviewed.counting, closed: closed, answer: answer, written: written,
      isTheLastTry: isTheLastTry)
    let ended: RangeReviewEnd? = try withAReviewsFolder(home: home, say: say) { folder in
      var answered =
        if let notLookedAt {
          RangeAnswered(end: .points(0))
            .failed(as: notLookedAt, withoutValuesOf: agent.values())
        } else {
          try underReview.answered(
            shown: shown, home: home, folder: folder, bound: bound,
            reaches: { comes(to: $0) }, say: say)
        }
      // of which nothing is written
      if answered.end == .quotaSpent { return answered.end }
      do {
        guard
          try underReview.writeFindings(
            of: answered, findings: findings, home: home, folder: folder, where: mayBeWritten,
            say: say)
        else { return nil }
      } catch {
        try refuseIfInterrupted()
        guard !(error is PushOfNoKnownEnd) else { throw error }
        // as a range with no note is reviewed again at each run, before every other
        switch answered.end {
        case .points: answered = answered.failed(as: error, withoutValuesOf: agent.values())
        case .atTheBound(let at, let minutes):
          answered = answered.atTheBound(
            at: at, of: minutes, keepingNothingAs: error, withoutValuesOf: agent.values())
        case .failed, .quotaSpent: throw error
        }
        guard
          try underReview.writeFindings(
            of: answered, findings: findings, home: home, folder: folder, where: mayBeWritten,
            say: say)
        else { return nil }
      }
      return answered.end
    }
    guard let end = ended else { return nil }
    guard let line = try note(end) else {
      say(
        .passed(
          "one-gate review: \(reviewer.name)'s quota is spent, so the range \(reviewed) of \(repository) is not "
            + "reviewed, and nothing is noted: the next run tries it again; the answer is \(underReview.answer) "
            + "(\(seconds(since: began))s)"))
      return .ended(end)
    }
    say(
      .passed(
        "one-gate review: noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line); the answer is "
          + "\(underReview.answer) (\(seconds(since: began))s)"))
    if end.isTheLast(ofARangeThatIs: isTheLastTry) { try sayWhatWent() }
    return .ended(end)
  }
}

extension RangeReviewEnd {
  /// Whether no later range of the reviewer holds the commits of one that ended so: `isTheLastTry` says that it is given to
  /// the reviewer no more where it came to its bound now.
  fileprivate func isTheLast(ofARangeThatIs isTheLastTry: Bool) -> Bool {
    switch self {
    case .points: true
    case .atTheBound: isTheLastTry
    case .failed, .quotaSpent: false
    }
  }
}

/// Whether the reviewer is given `range` no more once it comes to its bound now, by the lines that stand before that.
private func hasComeToItsBound(_ range: NamedRange, by reviewer: String, lines: [String]) -> Bool {
  var tries: Set<String> = []
  for line in lines {
    guard let read = RangeLine(line), read.reviewer == reviewer, case .atTheBound = read.end,
      read.range.isTheSame(as: range)
    else { continue }
    tries.insert(line)
  }
  return tries.count + 1 >= triesAtTheBound
}

/// Notes each end of a review at its bound whose findings stand with no line of it, as a run ended between its two pushes:
/// each finding holds the line. Where one range is named, that one's alone, and of any only while it is still to be made, by
/// the notes fetched again, as the run may be another machine's that goes on. Given is the last end that was noted.
private func noteTheEndsThatStand(
  of clone: String, by reviewer: Reviewer, among written: [Finding], _ asked: RangeAsked,
  again: String, reaches: (StageOfATurn) -> Void, say: (Line) -> Void
) throws -> RangeReviewEnd? {
  func notNoted() throws -> [String] {
    let noted = Set(try linesNoted(by: reviewer.name, in: clone))
    return Set(written.compactMap { $0["note"] }).subtracting(noted).sorted()
  }
  func isAskedFor(_ range: NamedRange) -> Bool {
    if case .named(let named) = asked { named.isTheSame(as: range) } else { true }
  }
  let left = try notNoted().contains { line in
    guard let read = RangeLine(line), case .atTheBound = read.end else { return false }
    return isAskedFor(read.range)
  }
  guard left else { return nil }
  try fetchReviewNotes(repository: clone, bound: networkBound, say: say)
  var ended: RangeReviewEnd?
  for line in try notNoted() {
    guard let read = RangeLine(line), read.reviewer == reviewer.name,
      case .atTheBound(let at, let minutes) = read.end, isAskedFor(read.range),
      case .toBeMade(let range) = try rangeNamed(read.range, in: clone, by: reviewer.name)
    else { continue }
    let isTheLastTry = hasComeToItsBound(
      read.range, by: reviewer.name, lines: try linesNoted(by: reviewer.name, in: clone))
    let beside =
      isTheLastTry
      ? try RangeNotReviewed(range, of: clone).lines(of: reviewer, reviewed: read.range.words) : []
    say(
      .passed(
        "one-gate review: the findings of a review that came to its bound stand with no note of it, as a run ended between "
          + "its pushes, so nothing of it is reviewed again and the note is \(line)"))
    reaches(.writing(isOfAReviewer: false))
    try appendNote(
      [line] + beside, on: read.tip, of: reviewer, in: clone, again: again, answer: nil, say: say)
    reaches(.noted)
    for other in beside { say(.passed("one-gate review: noted beside its end: \(other)")) }
    ended = .atTheBound(at: at, minutes: minutes)
  }
  return ended
}

/// The range of `clone` that `reviewer` has next, by origin as it was fetched: nil, and said, where none is left, or where it
/// is not due by `dueAt`, where that is given.
func nextRange(of clone: String, by reviewer: Reviewer, dueAt: Date?, say: (Line) -> Void) throws
  -> ReviewRange?
{
  func none(as why: String) -> ReviewRange? {
    sayNoRange(of: clone, as: why, say: say)
    return nil
  }
  switch try rangeToReview(
    in: clone, by: reviewer.name, commitsAtMost: reviewer.rangeCommits
  ).found {
  case .reviewed: return none(as: "another run reviewed it meanwhile")
  case .passedOver(let tip):
    return none(
      as:
        "the one up to \(tip.prefix(12)) came to its bound \(triesAtTheBound) times and is given to \(reviewer.name) no more"
    )
  case .start(let tip):
    return none(as: "no line of \(reviewer.name) is noted that \(tip.prefix(12)) reaches any more")
  case .range(let range):
    guard let dueAt, range.due > dueAt else { return range }
    let due = reviewTimeFormat().string(from: range.due)
    return none(as: "the one up to \(range.tip.prefix(12)) is not due before \(due)")
  }
}

private func sayNoRange(of clone: String, as why: String, say: (Line) -> Void) {
  say(.passed("one-gate review: \(clone) has no range to review now, as \(why)"))
}

/// Whether each commit of the range changes only paths that are not reviewed, so that nobody is asked. One that cannot be
/// looked at asks for a reviewer: its review cannot look at it either, and notes that as the range's failure.
func asksNobody(_ range: ReviewRange, of clone: String) throws -> Bool {
  do { return try RangeNotReviewed(range, of: clone).isNoneToReview } catch {
    try refuseIfInterrupted()
    return false
  }
}

/// Says what is open of the paths of `clone` that `reviewers` are to read whole, or of those alone that went in `ofARange`,
/// the end of one, then how many points nobody weighed name each.
private func sayWhatIsToBeRead(
  in clone: String, by reviewers: [Reviewer], findings: String, home: String,
  wentIn ofARange: String? = nil, say: (Line) -> Void
) throws {
  var paths: [(path: String, commit: String)] = []
  for reviewer in reviewers {
    let (all, said) = try pathsBeingRead(in: clone, by: reviewer.name)
    let reads = all.filter { ofARange == nil || $0.commit == ofARange }
    for read in reads where ofARange != nil && read.parts.isEmpty {
      say(
        .passed(
          "one-gate review: \(read.path) went from \"not-reviewed\" and holds no file that is to be read"
        ))
    }
    for line in said + saidOfTheParts(of: reads) {
      say(.passed("one-gate review: \(clone) by \(reviewer.name): \(line)"))
    }
    for read in reads where !read.open.isEmpty && !paths.contains(where: { $0.path == read.path }) {
      paths.append((read.path, read.commit))
    }
  }
  try sayPointsNotTakenUp(of: paths, in: clone, findings: findings, home: home, say: say)
}

/// The answer of a look at whether another machine noted a review meanwhile. Where it cannot be had, nothing is written, and
/// the error is none of the review's, which is noted as no failure for it.
func lookingAgain<Found>(_ look: () throws -> Found) throws -> Found {
  do { return try look() } catch {
    try refuseIfInterrupted()
    throw PushOfNoKnownEnd(
      description:
        "nothing that came of the review is written, as whether another machine noted it meanwhile is not known: \(error)"
    )
  }
}

/// What became of a range that a reviewer was given its turn for.
enum RangeTurn: Equatable {
  /// The reviewer was started on it, now or by the run whose findings stood with no note.
  case ended(RangeReviewEnd)
  /// None was started, as nothing of the range is to be reviewed.
  case passedOver

  var end: EndOfATurn {
    switch self {
    case .ended(.points), .passedOver: .done
    case .ended(.quotaSpent): .quotaSpent
    case .ended(.failed), .ended(.atTheBound): .failed
    }
  }
}

/// How a range's review ended, and what of it its findings are written from.
private struct RangeAnswered {
  var end: RangeReviewEnd
  var form = RangeCopyForm.history
  var given = FoundAnswer(points: [], leftOut: [])
  /// The failure in full, for its finding, which is private.
  var failure = ""

  /// The range's failure as an error of OneGate's own: the note is on origin, which may be public, and the error's words,
  /// which may name the machine's folders, stand in the finding alone. They may name what the reviewer wrote too, as the
  /// system does a folder it cannot read, so none are kept that hold one of `values`, which it was given.
  func failed(as error: any Error, withoutValuesOf values: [String: String]) -> RangeAnswered {
    let why = "OneGate could not run it, read its answer or write its points, as its finding says"
    return RangeAnswered(
      end: .failed(at: timestamp(), why: why), form: form,
      failure: said(of: error, withoutValuesOf: values))
  }

  /// The end at the bound with none of its points, by an error as they were read or written: it is no failure like another all
  /// the same, or the range would run to its bound again as it is.
  func atTheBound(
    at time: String, of minutes: Int, keepingNothingAs error: any Error,
    withoutValuesOf values: [String: String]
  ) -> RangeAnswered {
    RangeAnswered(
      end: .atTheBound(at: time, minutes: minutes), form: form,
      failure:
        "nothing that the reviewer had written is kept, as \(said(of: error, withoutValuesOf: values))"
    )
  }
}

/// The words of an error of a review, or where they hold one of `values`, which its reviewer was given, that they do.
func said(of error: any Error, withoutValuesOf values: [String: String]) -> String {
  let words = "\(error)"
  guard let name = nameOfAValue(in: Data(words.utf8), of: values) else { return words }
  return
    "the error's words held the value of \(name), which the reviewer was given, so they are kept nowhere"
}

/// A range of a clone while a reviewer has it, in the review's folder, in which `found/` is what the reviewer writes.
private struct RangeUnderReview {
  let range: ReviewRange
  let clone: String
  let repository: String
  let reviewer: Reviewer
  let agent: Agent
  /// The entries that count for the range.
  let notReviewed: [PathNotReviewed]
  let closed: ClosedHosts?
  /// The file its answer is kept in.
  let answer: String
  /// Every finding of the repository by this reviewer, as they stood before the review.
  let written: [Finding]
  /// Whether the reviewer is given the range no more once it came to its bound now.
  let isTheLastTry: Bool

  /// The reviewer run on the range; any error but a signal's is the range's failure, or, once the reviewer was ended at the
  /// bound, that end with no point kept.
  func answered(
    shown: [String], home: String, folder: String, bound: Int, reaches: (StageOfATurn) -> Void,
    say: (Line) -> Void
  ) throws -> RangeAnswered {
    var answered = RangeAnswered(end: .points(0))
    var isAtTheBound = false
    do {
      let copy = "\(folder)/copy"
      let beside = "\(folder)/range"
      let found = "\(folder)/found"
      try FileManager.default.createDirectory(atPath: found, withIntermediateDirectories: true)
      answered.form = try copyOfARange(range, of: clone, into: copy, beside: beside)
      // in a folder of its own, as a repository may have the name of a folder beside it, found or range
      let workdir = "/review/repository/\(repository)"
      var mounts = [
        Mount(on: copy, at: workdir, readOnly: false),
        Mount(on: found, at: "/review/found", readOnly: false),
      ]
      if case .lastTree(let why) = answered.form {
        say(.passed("one-gate review: the range is given as the tip's tree alone, as \(why)"))
        mounts.append(Mount(on: beside, at: "/review/range", readOnly: true))
      }
      let raised = try titlesKept(ofReviewsOfCommitsIn: range, among: written, in: clone)
      if !raised.isEmpty {
        if answered.form == .history {
          try FileManager.default.createDirectory(
            atPath: beside, withIntermediateDirectories: true)
          mounts.append(Mount(on: beside, at: "/review/range", readOnly: true))
        }
        try Data((raised.joined(separator: "\n") + "\n").utf8)
          .write(to: URL(fileURLWithPath: "\(beside)/raised.txt"))
      }
      let prompt = try rangePrompt(
        own: try String(contentsOfFile: agent.rangePrompt, encoding: .utf8),
        repository: repository, in: clone, range: range, form: answered.form,
        notReviewed: notReviewed, closed: closed, bound: bound, isBegunBefore: !raised.isEmpty)
      reaches(.reviewing)
      let given = try runReviewer(
        reviewer.name, as: agent, prompt: prompt, shown: shown, closed: closed, mounts: mounts,
        workdir: workdir, pointsAre: .files,
        bound: bound, home: home, folder: folder, say: say)
      isAtTheBound = given.isAtTheBound
      try FileManager.default.createDirectory(
        atPath: folderHolding(answer), withIntermediateDirectories: true)
      try Data(given.kept.utf8).write(to: URL(fileURLWithPath: answer))
      if isAtTheBound {
        answered.given = try foundAnswer(in: found, raised: nil, withoutValuesOf: agent.values())
        answered.end = .atTheBound(at: timestamp(), minutes: bound / 60)
        return answered
      }
      switch given.end {
      case .points(let count):
        do {
          answered.given = try foundAnswer(
            in: found, raised: count, withoutValuesOf: agent.values())
        } catch {
          // the review failed after all, by the points it wrote
          try Data(given.keptOfAFailure.utf8).write(to: URL(fileURLWithPath: answer))
          throw error
        }
        answered.end = .points(count)
      case .quotaSpent: answered.end = .quotaSpent
      case .failed(let why):
        answered.failure = why
        answered.end = .failed(at: timestamp(), why: why)
      }
    } catch {
      try refuseIfInterrupted()
      answered =
        isAtTheBound || error is EndedAtTheBoundUnread
        ? answered.atTheBound(
          at: timestamp(), of: bound / 60, keepingNothingAs: error,
          withoutValuesOf: agent.values())
        : answered.failed(as: error, withoutValuesOf: agent.values())
    }
    return answered
  }

  /// What a review gave written as findings, its proofs from the review's folder, in one commit pushed; none for a
  /// spent quota. Whether they were: not where they may not be written, which is asked anew for each push.
  func writeFindings(
    of answered: RangeAnswered, findings: String, home: String, folder: String,
    where mayBeWritten: () throws -> Bool, say: (Line) -> Void
  ) throws -> Bool {
    let subjects = try OneGate.answer(
      git(["log", "--format=%h %s", range.tip] + range.excluded.map { "^\($0)" }), in: clone
    ).split(separator: "\n").map(String.init)
    let review = RangeReviewed(
      repository: repository, range: range, reviewer: reviewer, form: answered.form,
      commits: subjects, machine: shortHostName(), answer: answer,
      raised: timestamp(), isTheLastTry: isTheLastTry)
    return try withFindings(at: findings, home: home, say: say) { findings in
      var count = 0
      var isLeft = false
      let pushed = try findings.change(
        nothing:
          "the review's findings were not written, nor its note, so the next run reviews the range again; its "
          + "answer is \(answer)", say: say
      ) { standing in
        isLeft = try !mayBeWritten()
        if isLeft { return nil }
        let standing = try standing.of(repository)
        let written = try findingsOfARange(
          review, end: answered.end, why: answered.failure, given: answered.given,
          standing: standing)
        let ids = idsOfThePoints(
          answered.given.points, of: review, end: answered.end, standing: standing)
        let proofs = zip(answered.given.points, ids).flatMap { point, id in
          point.proofs.map {
            (from: "\(folder)/found/\(point.number)/\($0)", to: "\(id)/\($0)")
          }
        }
        count = written.count
        return written.isEmpty
          ? nil
          : ChangeOfFindings(
            written, proofs: proofs, message: "\(repository) \(range.words) by \(reviewer.name)")
      }
      if let pushed {
        say(
          .passed("one-gate review: \(count) findings written to \(findings.origin) as \(pushed)"))
      }
      return !isLeft
    }
  }
}

/// The refusal of a run whose review of a range failed, nil for any other end.
func refusal(ofAFailureOf turn: RangeTurn?) -> String? {
  switch turn {
  case .ended(.failed(_, let why)):
    "the review failed, as \(why), which is noted and written as the range's failed finding: one-gate review findings "
      + "names it"
  case .ended(.atTheBound(_, let minutes)):
    "the review was ended at its bound of \(minutes) minutes, before the range was read whole, which is noted and written as "
      + "the range's failed finding: one-gate review findings names it, and the points that the reviewer had written by then"
  case .ended(.points), .ended(.quotaSpent), .passedOver, nil: nil
  }
}

/// The refusal of a run whose turn of a part failed, nil for any other end, a spent quota's too, as a range's is.
func refusal(ofAFailureOf turn: PartTurn?) -> String? {
  guard let turn, case .failed(_, let why, let unread) = turn.end else { return nil }
  return
    "the turn of \(turn.words) failed, as \(why), which is noted, and "
    + (unread.map { "the \($0.count) files it left unread are" } ?? "its files are")
    + (turn.isGivenUp ? " read again only once someone asks" : " due again a day later")
    + (turn.failure == why ? "" : ": \(turn.failure)")
}

/// `one-gate review range`, in a checkout: its range reviewed now by each of the machine's reviewers, due or not, after
/// the fetch of origin and its notes, each having ranges of its own; where a reviewer has no finished line the default
/// branch reaches, a start line is noted on its tip and nothing is reviewed, and where the tip is reviewed the next open
/// part of a path that is read whole has its turn, due or not. A failed review is noted, and a range's written as a
/// finding, and a range's spent quota is said alone (`reviewRange`). Given are the names of those that failed, each said.
func reviewRangeOfACheckout(
  in folder: String, by reviewers: [Reviewer], shown: [String], findings: String, home: String,
  say: (Line) -> Void
) throws -> [String] {
  let root = try Repository(holding: folder).root
  try refuseWhatIsMissing(for: reviewers, shown: shown, home: home)
  try fetchForReviews(root, say: say)
  try sayWhatIsToBeRead(in: root, by: reviewers, findings: findings, home: home, say: say)
  return try failing(of: reviewers, say: say) { reviewer in
    func has(_ turn: TurnAsked) throws {
      let had = try turnHad(turn, of: root, by: reviewer, shown: shown, home: home, say: say)
      if let why = had?.failure { throw Refused(why) }
    }
    let (found, said) = try rangeToReview(
      in: root, by: reviewer.name, commitsAtMost: reviewer.rangeCommits)
    for line in said { say(.passed("one-gate review: \(line)")) }
    switch found {
    case .start(let tip): try noteStart(at: tip, in: root, by: reviewer, say: say)
    case .reviewed(let tip), .passedOver(let tip):
      let isReviewed = found == .reviewed(tip: tip)
      say(
        .passed(
          "one-gate review: \(tip.prefix(12)), the default branch's tip, "
            + (isReviewed ? "is reviewed already" : "is not reviewed, and nothing waits up to it"))
      )
      guard
        try pathsBeingRead(in: root, by: reviewer.name).reads.contains(where: { !$0.open.isEmpty })
      else { return }
      try has(.part(.anyNow, findings: findings))
    case .range: try has(.range(.next(dueAt: nil), findings: findings, startsAReviewer: true))
    }
  }
}

/// The start line noted on a tip: the reviewer's ranges begin after it.
func noteStart(
  at tip: String, in clone: String, by reviewer: Reviewer, say: (Line) -> Void
) throws {
  let line = rangeStartLine(reviewer, tip: tip)
  try appendNote(
    [line], on: tip, of: reviewer, in: clone, again: "one-gate review range in \(clone)",
    answer: nil, say: say)
  say(
    .passed(
      "one-gate review: \(reviewer.name) has no finished range \(clone)'s default branch reaches, so its ranges "
        + "begin after \(tip.prefix(12)), and the history before it waits for someone to ask: noted \(line)"
    ))
}

/// Why `one-gate review waiting` passes over a clone whole, nil where it looks at it: one with no origin, which has nowhere
/// to note a review, and one of the repository of findings, each of whose reviews would write what it found there as new
/// commits, that wait for a review in their turn.
func whyNothingIsReviewed(of clone: String, findings: String?, machineFile: String) throws
  -> String?
{
  guard try configuredOrigin(of: clone) != nil else {
    return "\(clone) has no origin, so nothing of it is reviewed"
  }
  guard let findings, try isClone(clone, ofRepositoryAt: findings) else { return nil }
  return
    "\(clone) is the repository of findings that \(machineFile) names, whose commits one-gate writes itself, so "
    + "nothing of it is reviewed"
}
