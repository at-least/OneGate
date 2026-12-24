import Foundation

/// How long a range's turn may run: longer than a plan's, as a range holds more to read.
let rangeReviewBound = 90 * 60

/// The end of the prompt of a review of `commit` of `clone` whose copy the reviewer builds in: what it may do there, and
/// how each point is written, which OneGate reads. The tests are run by the program whose description the commit has, as a
/// repository that has not moved from the former one is reviewed too.
func howToReviewInACopy(of commit: String, in clone: String) throws -> String {
  let holding = try Repository(holding: clone)
  let isOfTheFormer = try hasNotMoved { try holding.blob($0, of: commit) != nil }
  let (program, file) =
    isOfTheFormer ? (formerProgram, formerDescriptionFile) : ("one-gate", descriptionFile)
  return """
    The folder is yours to build and write in, and the tools of this machine are on the PATH. Prove a point by running \
    it where you can, and say in it the command and the end of its output, or that you ran none and why. A repository \
    with a \(file) runs its tests by `\(program) test --step <part>/<step> --filter <text>`, and `\(program) test \
    --all` runs every one, which may take longer than you have. You are in a sandbox with the internet and without docker, \
    keys and the services of this machine: a test that fails for want of those is no fault of what you review.

    Write each point as a file of its own: /review/found/<n>.md, numbered from 1, its first line `# <one-line \
    title>`, then the sections Where, What is wrong, How checked, Proof. Where names each file the point is about by its \
    whole path from the repository's root, those that the fault breaks too. A proof (a test, a script, a patch) goes \
    in the folder /review/found/<n>/ as regular files. It is pushed as it is, so a made-up key in it (an API key, \
    a token, a private key) is put together from two pieces as the proof runs, and a proof that holds a whole one \
    is left out. Nothing found is a normal answer, which leaves nothing in /review/found: 0 points beside anything \
    there, as the folder of a point that did not hold, is a failed review.
    """
}

/// The prompt of a range: the machine's words, then what is given, what is reviewed, and how to answer
/// (`howToReviewInACopy`). `notReviewed` are the entries that count for the range (`RangeNotReviewed`).
func rangePrompt(
  own: String, repository: String, in clone: String, range: ReviewRange, form: RangeCopyForm,
  notReviewed: [PathNotReviewed]
) throws -> String {
  let leftOut = leftOutOfAReview.joined(separator: " ")
  let reviewed = "\(range.excluded.joined(separator: ","))..\(range.tip)"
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
  return own.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + """
    The repository is \(repository). Review the range \(reviewed) of its default branch, \(count). \(given) The \
    paths that may hold secrets are left out (\(leftOut)).\(standing)

    \(try howToReviewInACopy(of: range.tip, in: clone)) The last line of your answer is `Points raised: <n>`, the \
    number of point files you wrote (0 for nothing found).
    """
}

/// The range of a clone reviewed by one of the machine's reviewers, under its lock, and the end noted on origin as R2's
/// line on the range's tip: its points written as findings first, in one commit with their proofs, and a failure as the
/// range's failed finding. A spent quota says nothing of the commits: it is said, noted nowhere and written as no finding,
/// so the range stays due as it was, and the next run tries it again. The range is looked for once the lock is held,
/// as another run may have had it meanwhile: nil, and said, where none is left, or where the one that is left is not
/// due at `dueAt`, where that is given, as one that failed meanwhile. A review that finished closes the failed findings
/// of the reviewer whose tip it holds, as reviewed. Where findings of the tip and the reviewer stand with no note (a
/// run ended between its two pushes), the note is written from them and nothing is reviewed. What is wrong with the
/// machine, for any range, is refused before the range is begun; any error past that is the range's failure, noted as
/// one, as a range with no note would be the one due longest at each run, and hold back every other. One whose every commit
/// changes only paths that are not reviewed starts no reviewer, and is noted as finished with 0 points.
func reviewRange(
  of clone: String, by reviewer: Reviewer, shown: [String], home: String, dueAt: Date? = nil,
  say: (Line) -> Void
) throws -> RangeTurn? {
  let began = ContinuousClock.now
  let repository = try reviewedName(of: clone)
  return try inTurn(of: reviewer, repository, home: home, say: say) {
    try fetchForReviews(clone, say: say)
    func none(as why: String) -> RangeTurn? {
      say(.passed("one-gate review: \(clone) has no range to review now, as \(why)"))
      return nil
    }
    let range: ReviewRange
    switch try rangeToReview(in: clone, by: reviewer.name).found {
    case .range(let found): range = found
    case .reviewed: return none(as: "another run reviewed it meanwhile")
    case .start(let tip):
      return none(
        as: "no line of \(reviewer.name) is noted that \(tip.prefix(12)) reaches any more")
    }
    if let dueAt, range.due > dueAt {
      let due = reviewTimeFormat().string(from: range.due)
      return none(as: "the one up to \(range.tip.prefix(12)) is not due before \(due)")
    }
    let reviewed = "\(range.excluded.joined(separator: ","))..\(range.tip)"
    say(
      .passed(
        "one-gate review: the range \(reviewed) of \(repository), \(range.commits.count) commits, by "
          + "\(reviewer.name) (\(reviewer.model))"))
    try removeWhatEndedReviewsLeft(home: home, say: say)
    // a range that cannot be looked at fails, and is noted so, as any other does
    var notReviewed = RangeNotReviewed.notLookedAt
    var notLookedAt: (any Error)?
    do { notReviewed = try RangeNotReviewed(range, of: clone) } catch {
      try refuseIfInterrupted()
      notLookedAt = error
    }
    for line in notReviewed.said { say(.passed("one-gate review: \(line)")) }
    let answer =
      "\(home)/\(reviewsFolderInHome)/\(repository)/\(range.tip)-range-\(reviewer.name).txt"
    /// The line noted, nil for an end that is noted nowhere.
    func note(_ end: RangeReviewEnd) throws -> String? {
      guard
        let line = rangeNoteLine(reviewer, excluded: range.excluded, tip: range.tip, end: end)
      else { return nil }
      var beside: [String] = []
      // a failed range is in the next one, whose note says of the same commits what this one's would
      if case .points = end { beside = notReviewed.lines(of: reviewer, reviewed: reviewed) }
      try appendNote(
        [line] + beside, on: range.tip, of: reviewer, in: clone,
        again: "one-gate review range in \(clone)", answer: answer, say: say)
      for other in beside { say(.passed("one-gate review: noted beside its end: \(other)")) }
      return line
    }
    /// Said last, so that a fault of it hides nothing of how the range ended.
    func sayWhatWent() throws {
      guard !notReviewed.went.isEmpty else { return }
      try fetchForReviews(clone, say: say)
      try sayWhatIsToBeRead(in: clone, by: [reviewer], home: home, wentIn: range.tip, say: say)
    }
    let prefix = "\(repository)/range-\(range.tip.prefix(12))-\(reviewer.name)-"
    let standing = try withFindings(home: home, say: say) { findings in
      try findings.of(repository).filter {
        $0.id.hasPrefix(prefix) && $0["reviewer"] == reviewer.name
      }
    }
    if !standing.isEmpty, let line = try note(.points(standing.count)) {
      say(
        .passed(
          "one-gate review: \(standing.count) findings of \(range.tip.prefix(12)) by \(reviewer.name) stood with no "
            + "note, as a run ended between its pushes, so nothing is reviewed and the note is \(line)"
        ))
      try sayWhatWent()
      return .ended(.points(standing.count))
    }
    let underReview = RangeUnderReview(
      range: range, clone: clone, repository: repository, reviewer: reviewer,
      notReviewed: notReviewed.counting, answer: answer)
    if notReviewed.isNoneToReview, let line = try note(.points(0)) {
      say(
        .passed(
          "one-gate review: no reviewer was started, as each commit of the range changes only paths that are not "
            + "reviewed, \(named(notReviewed.counting)): noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line) "
            + "(\(seconds(since: began))s)"))
      return .passedOver
    }
    let end = try withAReviewsFolder(home: home, say: say) { folder in
      var answered =
        if let notLookedAt {
          RangeAnswered(end: .points(0))
            .failed(as: notLookedAt, withoutValuesOf: reviewer.values())
        } else {
          try underReview.answered(shown: shown, home: home, folder: folder, say: say)
        }
      do {
        try underReview.writeFindings(of: answered, home: home, folder: folder, say: say)
      } catch {
        try refuseIfInterrupted()
        guard case .points = answered.end, !(error is LostEveryRace) else { throw error }
        // as a range with no note is reviewed again at each run, before every other
        answered = answered.failed(as: error, withoutValuesOf: reviewer.values())
        try underReview.writeFindings(of: answered, home: home, folder: folder, say: say)
      }
      return answered.end
    }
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
    if case .points = end { try sayWhatWent() }
    return .ended(end)
  }
}

/// Says what is open of the paths of `clone` that `reviewers` are to read whole, or of those alone that went in `ofARange`,
/// the end of one, then how many points nobody weighed name each.
private func sayWhatIsToBeRead(
  in clone: String, by reviewers: [Reviewer], home: String,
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
  try sayPointsNotTakenUp(of: paths, in: clone, home: home, say: say)
}

/// What became of a range that a reviewer was given its turn for.
enum RangeTurn: Equatable {
  /// The reviewer was started on it, now or by the run whose findings stood with no note.
  case ended(RangeReviewEnd)
  /// None was started, as nothing of the range is to be reviewed.
  case passedOver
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
  /// The entries that count for the range.
  let notReviewed: [PathNotReviewed]
  /// The file its answer is kept in.
  let answer: String

  var words: String { "\(range.excluded.joined(separator: ","))..\(range.tip)" }

  /// The reviewer run on the range; any error but a signal's is the range's failure.
  func answered(
    shown: [String], home: String, folder: String, say: (Line) -> Void
  ) throws -> RangeAnswered {
    var answered = RangeAnswered(end: .points(0))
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
      let prompt = try rangePrompt(
        own: try String(contentsOfFile: reviewer.rangePrompt, encoding: .utf8),
        repository: repository, in: clone, range: range, form: answered.form,
        notReviewed: notReviewed)
      let given = try runReviewer(
        reviewer, prompt: prompt, shown: shown, mounts: mounts, workdir: workdir, pointsAre: .files,
        bound: rangeReviewBound, home: home, folder: folder, say: say)
      try FileManager.default.createDirectory(
        atPath: folderHolding(answer), withIntermediateDirectories: true)
      try Data(given.kept.utf8).write(to: URL(fileURLWithPath: answer))
      switch given.end {
      case .points(let count):
        do {
          answered.given = try foundAnswer(
            in: found, raised: count, withoutValuesOf: reviewer.values())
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
      answered = answered.failed(as: error, withoutValuesOf: reviewer.values())
    }
    return answered
  }

  /// What a review gave written as findings, its proofs from the review's folder, in one commit pushed; none for a
  /// spent quota.
  func writeFindings(
    of answered: RangeAnswered, home: String, folder: String, say: (Line) -> Void
  ) throws {
    let subjects = try OneGate.answer(
      git(["log", "--format=%h %s", range.tip] + range.excluded.map { "^\($0)" }), in: clone
    ).split(separator: "\n").map(String.init)
    let review = RangeReviewed(
      repository: repository, range: range, reviewer: reviewer, form: answered.form,
      commits: subjects, machine: shortHostName(), answer: answer,
      raised: timestamp())
    try withFindings(home: home, say: say) { findings in
      let proofs = answered.given.points.flatMap { point in
        let id = rangeFindingId(
          repository: repository, tip: range.tip, reviewer: reviewer.name, number: point.number)
        return point.proofs.map {
          (from: "\(folder)/found/\(point.number)/\($0)", to: "\(id)/\($0)")
        }
      }
      var count = 0
      let pushed = try findings.change(
        nothing:
          "the review's findings were not written, nor its note, so the next run reviews the range again; its "
          + "answer is \(answer)", say: say
      ) { standing in
        let written = try findingsOfARange(
          review, end: answered.end, why: answered.failure, given: answered.given,
          standing: try standing.of(repository))
        count = written.count
        return written.isEmpty
          ? nil
          : ChangeOfFindings(
            written, proofs: proofs, message: "\(repository) \(words) by \(reviewer.name)")
      }
      guard let pushed else { return }
      say(
        .passed("one-gate review: \(count) findings written to \(findings.origin) as \(pushed)"))
    }
  }
}

/// The refusal of a failed review of a range.
private func refusal(ofAFailureAs why: String) -> String {
  "the review failed, as \(why), which is noted and written as the range's failed finding: one-gate review findings "
    + "names it"
}

/// Refuses the end of a run whose turn of a part failed, a spent quota's left out, as a range's is.
private func refuseAFailure(of turn: PartTurn?) throws {
  guard let turn, case .failed(_, let why, let unread) = turn.end else { return }
  throw Refused(
    "the turn of \(turn.words) failed, as \(why), which is noted, and "
      + (unread.map { "the \($0.count) files it left unread are" } ?? "its files are")
      + (turn.isGivenUp ? " read again only once someone asks" : " due again a day later")
      + (turn.failure == why ? "" : ": \(turn.failure)"))
}

/// `one-gate review range`, in a checkout: its range reviewed now by each of the machine's reviewers, due or not, after
/// the fetch of origin and its notes, each having ranges of its own; where a reviewer has no finished line the default
/// branch reaches, a start line is noted on its tip and nothing is reviewed, and where the tip is reviewed the next open
/// part of a path that is read whole has its turn, due or not. A failed review is noted, and a range's written as a
/// finding, and a range's spent quota is said alone (`reviewRange`). Given are the names of those that failed, each said.
func reviewRangeOfACheckout(
  in folder: String, by reviewers: [Reviewer], shown: [String], home: String, say: (Line) -> Void
) throws -> [String] {
  let root = try Repository(holding: folder).root
  try refuseWhatIsMissing(for: reviewers, shown: shown, home: home)
  try fetchForReviews(root, say: say)
  try sayWhatIsToBeRead(in: root, by: reviewers, home: home, say: say)
  return try failing(of: reviewers, say: say) { reviewer in
    let (found, said) = try rangeToReview(in: root, by: reviewer.name)
    for line in said { say(.passed("one-gate review: \(line)")) }
    switch found {
    case .start(let tip): try noteStart(at: tip, in: root, by: reviewer, say: say)
    case .reviewed(let tip):
      say(
        .passed("one-gate review: \(tip.prefix(12)), the default branch's tip, is reviewed already")
      )
      guard
        try pathsBeingRead(in: root, by: reviewer.name).reads.contains(where: { !$0.open.isEmpty })
      else { return }
      let turn = try readNextPart(
        of: root, by: reviewer, shown: shown, home: home, .anyNow, say: say)
      try refuseAFailure(of: turn)
    case .range:
      if case .ended(.failed(_, let why))? = try reviewRange(
        of: root, by: reviewer, shown: shown, home: home, say: say)
      {
        throw Refused(refusal(ofAFailureAs: why))
      }
    }
  }
}

/// The start line noted on a tip: the reviewer's ranges begin after it.
private func noteStart(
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

/// Of the ranges waiting, the one due longest at `now`, nil where none is due.
func rangeDueLongest(_ waiting: [(clone: String, range: ReviewRange)], at now: Date) -> (
  clone: String, range: ReviewRange
)? {
  waiting.filter { $0.range.due <= now }.min { $0.range.due < $1.range.due }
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

/// `one-gate review waiting --each <folder of clones> [--repository <folder>]…`, for the timer of the machine that
/// reviews: in each clone, after the fetch of origin and its notes, each plan `plansToReview` finds reviewed, as a plan
/// holds work back, by each reviewer that has not, and a start noted where a reviewer has none; then by each reviewer one range
/// alone, of all the clones' that are due, the one due longest, so that a plan waits for one range's turn of each at
/// most; a range that starts no reviewer takes no turn, and the next one due has it. Where no range is due the part due
/// longest of all the paths that are read whole has the turn (`readNextPart`). A spent quota ends that reviewer's reviews
/// of the run, as each turn of it would be spent too, and no other's, and the run's last line says so.
/// A clone `whyNothingIsReviewed` names a reason for is passed over before anything of it is fetched, and said. A clone that
/// cannot be looked at, or a review that fails, is said and the rest go on; it ends refused where any did.
func reviewWaiting(
  _ words: [String], from folder: String, home: String, say: (Line) -> Void
) throws {
  let began = ContinuousClock.now
  let machine = try ReviewMachineFile(home: home)
  let reviewers = try machine.reviewersWithinTheMemory()
  try refuseWhatIsMissing(for: reviewers, shown: machine.shown, home: home)
  let clones = try clones(named: words, from: folder, command: "one-gate review waiting")
  var failed: [String] = []
  // any error, so that the other plans, reviewers and clones still have their turn
  func said(_ error: any Error, of what: String) throws {
    if let status = interruptedStatus { throw Refused("ended by a signal", end: .exited(status)) }
    say(.failed("one-gate review: \(what): \(error)"))
    failed.append(what)
  }
  var plansReviewed: [String: Int] = [:]
  var quotaSpent: Set<String> = []
  var waiting: [String: [(clone: String, range: ReviewRange)]] = [:]
  var looked: [String] = []
  for clone in clones {
    do {
      if let why = try whyNothingIsReviewed(
        of: clone, findings: machine.findings, machineFile: machine.path)
      {
        say(.passed("one-gate review: \(why)"))
        continue
      }
      // refused here, so that a clone whose name no review can be filed by is never the range chosen
      _ = try reviewedName(of: clone)
      try fetchForReviews(clone, say: say)
    } catch {
      try said(error, of: clone)
      continue
    }
    do {
      let (plans, passedOver) = try plansToReview(in: clone, by: reviewers.map(\.name))
      for line in passedOver { say(.passed("one-gate review: \(clone): \(line)")) }
      for plan in plans {
        let left = reviewers.filter {
          plan.by.contains($0.name) && !quotaSpent.contains($0.name)
        }
        guard !left.isEmpty else { continue }
        for reviewer in left { plansReviewed[reviewer.name, default: 0] += 1 }
        let what = "\(clone) \(plan.commit.prefix(12))"
        do {
          let unfinished = try reviewPlan(
            plan.commit, in: clone, by: left, shown: machine.shown, home: home, say: say)
          quotaSpent.formUnion(unfinished.quotaSpent)
          failed += unfinished.failed.map { "\(what) by \($0)" }
        } catch { try said(error, of: what) }
      }
    } catch { try said(error, of: clone) }
    for reviewer in reviewers {
      do {
        if let range = try rangeWaiting(in: clone, by: reviewer, say: say) {
          waiting[reviewer.name, default: []].append((clone, range))
        }
      } catch { try said(error, of: "\(clone) by \(reviewer.name)") }
    }
    do {
      try sayWhatIsToBeRead(in: clone, by: reviewers, home: home, say: say)
      looked.append(clone)
    } catch { try said(error, of: clone) }
  }
  var ends: [String] = []
  for reviewer in reviewers {
    let name = reviewer.name
    let ranges = waiting[name] ?? []
    // read for each, as the range before may have taken more than an hour
    let now = Date()
    var range = "no range was due"
    var hadATurn = false
    let noneAsSpent =
      "no range was reviewed, as its quota is spent, and the next run tries again"
    if quotaSpent.contains(name) {
      range = noneAsSpent
    } else {
      var left = ranges
      var passedOver = 0
      while let next = rangeDueLongest(left, at: now) {
        range = "the range of \(next.clone), due longest, had its turn"
        left.removeAll { $0.clone == next.clone }
        do {
          let turn = try reviewRange(
            of: next.clone, by: reviewer, shown: machine.shown, home: home, dueAt: now, say: say)
          if case .passedOver? = turn {
            passedOver += 1
            range = "no other range was due"
            continue
          }
          hadATurn = true
          if turn == nil {
            range = "the range of \(next.clone), due longest, was left, as said above"
          }
          if case .ended(.quotaSpent)? = turn { range = noneAsSpent }
          if case .ended(.failed(_, let why))? = turn { throw Refused(refusal(ofAFailureAs: why)) }
        } catch {
          hadATurn = true
          try said(error, of: "\(next.clone) by \(name)")
        }
        break
      }
      if passedOver > 0 {
        range += ", past \(passedOver) that changed only paths that are not reviewed"
      }
      if !hadATurn, let next = try partDueLongestOfAll(looked, by: reviewer, at: now, said: said) {
        range += ", so \(next.words) in \(next.clone) had the turn"
        do {
          try refuseAFailure(
            of: try readNextPart(
              of: next.clone, by: reviewer, shown: machine.shown, home: home, .due(at: now),
              say: say))
        } catch { try said(error, of: "\(next.clone) by \(name)") }
      }
    }
    ends.append(
      "\(name): \(plansReviewed[name] ?? 0) plans had their turn, \(ranges.count) ranges waiting; \(range)"
    )
  }
  let summary =
    "\(clones.count) clones looked at; \(ends.joined(separator: "; ")) (\(seconds(since: began))s)"
  guard failed.isEmpty else {
    throw Refused("\(summary); failed: \(failed.joined(separator: ", ")), each said above")
  }
  say(.passed("one-gate review: \(summary)"))
}

/// Of the open parts of `clones`, the one of `reviewer` due longest at `now`, nil where none is due. A clone that cannot be
/// looked at is `said`, and the others are.
private func partDueLongestOfAll(
  _ clones: [String], by reviewer: Reviewer, at now: Date,
  said: (_ error: any Error, _ what: String) throws -> Void
) throws -> (clone: String, words: String)? {
  var longest: (clone: String, words: String, due: Date)?
  for clone in clones {
    do {
      let reads = try pathsBeingRead(in: clone, by: reviewer.name).reads
      guard let (read, part) = partDueLongest(reads, .due(at: now)) else { continue }
      if let longest, longest.due <= part.due { continue }
      longest = (clone, "a part of \(read.path)", part.due)
    } catch { try said(error, "\(clone) by \(reviewer.name)") }
  }
  return longest.map { ($0.clone, $0.words) }
}

/// The range of a clone that waits for a reviewer, said with when it is due, or nil: where its tip is reviewed, which is
/// said, or the reviewer has no finished line there, whose start is then noted.
private func rangeWaiting(in clone: String, by reviewer: Reviewer, say: (Line) -> Void) throws
  -> ReviewRange?
{
  let (found, said) = try rangeToReview(in: clone, by: reviewer.name)
  for line in said { say(.passed("one-gate review: \(clone) by \(reviewer.name): \(line)")) }
  switch found {
  case .start(let tip):
    try noteStart(at: tip, in: clone, by: reviewer, say: say)
    return nil
  case .reviewed(let tip):
    say(
      .passed(
        "one-gate review: \(clone) by \(reviewer.name): reviewed up to its tip, \(tip.prefix(12))"))
    return nil
  case .range(let range):
    say(
      .passed(
        "one-gate review: \(clone) by \(reviewer.name): \(range.commits.count) commits up to "
          + "\(range.tip.prefix(12)) wait, due at \(reviewTimeFormat().string(from: range.due))"))
    return range
  }
}
