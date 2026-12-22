import Foundation

/// How long a range's turn may run: longer than a plan's, as a range holds more to read.
let rangeReviewBound = 90 * 60

/// The prompt of a range: the machine's words, then what is given, what is reviewed, and how to answer, which OneGate
/// reads.
func rangePrompt(own: String, repository: String, range: ReviewRange, form: RangeCopyForm) -> String
{
  let leftOut = leftOutOfAReview.joined(separator: " ")
  let reviewed = "\(range.excluded.joined(separator: ","))..\(range.tip)"
  let count = "\(range.commits.count) commit\(range.commits.count == 1 ? "" : "s")"
  let given =
    switch form {
    case .history:
      "Your working folder, /review/repository/\(repository), is a clone of the range's history cut at "
        + "\(range.excluded[0]), read-only: git log, git show and git diff \(range.excluded[0]) HEAD read the range."
    case .lastTree(let why):
      "Your working folder, /review/repository/\(repository), is the tip's tree alone, read-only, as \(why). /review/range holds "
        + "whole-from-<A>.diff, the difference from each commit the range begins after, and "
        + "commits/<n>-<commit>.patch, each commit of the range with its message, the oldest first."
    }
  return own.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + """
    The repository is \(repository). Review the range \(reviewed) of its default branch, \(count). \(given) The \
    paths that may hold secrets are left out (\(leftOut)). Nothing can be built or run here: read the code, and say \
    in each point how you checked it by reading.

    Write each point as a file of its own: /review/found/<n>.md, numbered from 1, its first line `# <one-line title>`, \
    then the sections Where, What is wrong, How checked, Proof. A proof (a test, a script, a patch) goes in the folder \
    /review/found/<n>/ as regular files. Nothing found is a normal answer. The last line of your answer is \
    `Points raised: <n>`, the number of point files you wrote (0 for nothing found).
    """
}

/// The range of a clone reviewed by the machine's reviewer, under its lock, and the end noted on origin as R2's line on
/// the range's tip: its points written as findings first, in one commit with their proofs, and a failure as the range's
/// failed finding; a spent quota is noted and writes no finding. The range is looked for once the lock is held, as
/// another run may have reviewed it meanwhile: nil, and said, where none is left, or none due at `dueAt` where that is
/// given. A review that finished closes the failed findings of the reviewer whose tip it holds, as reviewed. Where
/// findings of the tip and the reviewer stand with no note (a run ended between its two pushes), the note is written from
/// them and nothing is reviewed. What is wrong with the machine, for any range, is refused before the range is begun;
/// any error past that is the range's failure, noted as one, as a range with no note would be the one due longest at
/// each run, and hold back every other.
func reviewRange(
  of clone: String, by reviewer: Reviewer, home: String, dueAt: Date? = nil, say: (Line) -> Void
) throws -> RangeReviewEnd? {
  let began = ContinuousClock.now
  let repository = try reviewedName(of: clone)
  try refuseMissingFiles(of: reviewer)
  let locks = "\(home)/\(locksFolderInHome)"
  try FileManager.default.createDirectory(atPath: locks, withIntermediateDirectories: true)
  return try whileHolding(
    "\(locks)/review-\(reviewer.name).lock", what: "the reviews of \(reviewer.name)", say: say
  ) {
    try fetchForReviews(clone)
    guard case .range(let range) = try rangeToReview(in: clone, by: reviewer.name).found,
      dueAt.map({ range.due <= $0 }) ?? true
    else {
      say(
        .passed(
          "onegate review: \(clone) has no range to review now, as another run reviewed it meanwhile"
        ))
      return nil
    }
    let reviewed = "\(range.excluded.joined(separator: ","))..\(range.tip)"
    say(
      .passed(
        "onegate review: the range \(reviewed) of \(repository), \(range.commits.count) commits, by "
          + "\(reviewer.name) (\(reviewer.model))"))
    try removeWhatEndedReviewsLeft(home: home, say: say)
    func note(_ end: RangeReviewEnd) throws -> String {
      let line = rangeNoteLine(reviewer, excluded: range.excluded, tip: range.tip, end: end)
      try appendNote(
        line, on: range.tip, of: reviewer, in: clone, again: "onegate review range in \(clone)")
      return line
    }
    let prefix = "\(repository)/range-\(range.tip.prefix(12))-\(reviewer.name)-"
    let standing = try withFindings(home: home, say: say) { findings in
      try findings.of(repository).filter {
        $0.id.hasPrefix(prefix) && $0["reviewer"] == reviewer.name
      }
    }
    if !standing.isEmpty {
      let line = try note(.points(standing.count))
      say(
        .passed(
          "onegate review: \(standing.count) findings of \(range.tip.prefix(12)) by \(reviewer.name) stood with no "
            + "note, as a run ended between its pushes, so nothing is reviewed and the note is \(line)"
        ))
      return .points(standing.count)
    }
    let image = try reviewImage(home: home, say: say)
    let folderOfIt =
      "\(home)/\(reviewsFolderInHome)/\(repository)/\(range.tip)-range-\(reviewer.name)"
    defer { removeReviewsFolder(folderOfIt, saying: say) }
    let found = "\(folderOfIt)/found"
    let answerFile = "\(folderOfIt).txt"
    var form = RangeCopyForm.history
    var given = FoundAnswer(points: [], leftOut: [])
    let end: RangeReviewEnd
    // the failure in full, for its finding, which is private
    var failure = ""
    do {
      let copy = "\(folderOfIt)/copy"
      let beside = "\(folderOfIt)/range"
      let reviewersHome = "\(folderOfIt)/home"
      for folder in [found, reviewersHome] {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
      }
      form = try copyOfARange(range, of: clone, into: copy, beside: beside)
      // in a folder of its own, as a repository may have the name of a folder beside it, found or range
      let workdir = "/review/repository/\(repository)"
      var mounts = [
        Mount(on: copy, at: workdir, readOnly: true),
        Mount(on: found, at: "/review/found", readOnly: false),
      ]
      if case .lastTree(let why) = form {
        say(.passed("onegate review: the range is given as the tip's tree alone, as \(why)"))
        mounts.append(Mount(on: beside, at: "/review/range", readOnly: true))
      }
      let prompt = rangePrompt(
        own: try String(contentsOfFile: reviewer.rangePrompt, encoding: .utf8),
        repository: repository, range: range, form: form)
      let (ended, said) = try runReviewer(
        reviewer, prompt: prompt, image: image, mounts: mounts, workdir: workdir,
        bound: rangeReviewBound, home: home, reviewersHome: reviewersHome, say: say)
      try refuseIfInterrupted()
      try Data(said.utf8).write(to: URL(fileURLWithPath: answerFile))
      switch reviewEnd(ended, answer: said, quotaSpent: reviewer.quotaSpent) {
      case .points(let count):
        given = try foundAnswer(in: found, raised: count)
        end = .points(count)
      case .quotaSpent: end = .quotaSpent(at: timestamp())
      case .failed(let why):
        failure = why
        end = .failed(at: timestamp(), why: why)
      }
    } catch {
      try refuseIfInterrupted()
      // the note is on origin, which may be public, and an error's words may name the machine's folders
      failure = "\(error)"
      end = .failed(
        at: timestamp(), why: "OneGate could not run it or read its answer, as its finding says")
    }
    let subjects = try answer(
      git(["log", "--format=%h %s", range.tip] + range.excluded.map { "^\($0)" }), in: clone
    ).split(separator: "\n").map(String.init)
    let review = RangeReviewed(
      repository: repository, range: range, reviewer: reviewer, form: form, commits: subjects,
      machine: ProcessInfo.processInfo.hostName, answer: answerFile, raised: timestamp())
    try withFindings(home: home, say: say) { findings in
      let written = try findingsOfARange(
        review, end: end, why: failure, given: given, standing: try findings.of(repository))
      guard !written.isEmpty else { return }
      let proofs = given.points.flatMap { point in
        let id = rangeFindingId(
          repository: repository, tip: range.tip, reviewer: reviewer.name, number: point.number)
        return point.proofs.map { (from: "\(found)/\(point.number)/\($0)", to: "\(id)/\($0)") }
      }
      let pushed = try findings.change(
        written, proofs: proofs, message: "\(repository) \(reviewed) by \(reviewer.name)",
        nothing:
          "the review's findings were not written, nor its note, so the next run reviews the range again; its "
          + "answer is \(answerFile)")
      say(
        .passed(
          "onegate review: \(written.count) findings written to \(findings.origin) as \(pushed)"))
    }
    let line = try note(end)
    say(
      .passed(
        "onegate review: noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line); the answer is "
          + "\(answerFile) (\(seconds(since: began))s)"))
    return end
  }
}

/// The refusal of a failed review of a range.
private func refusal(ofAFailureAs why: String) -> String {
  "the review failed, as \(why), which is noted and written as the range's failed finding: onegate review findings "
    + "--all names it"
}

/// `onegate review range`, in a checkout: its range reviewed now, due or not, after the fetch of origin and its notes;
/// where the reviewer has no finished line the default branch reaches, a start line is noted on its tip and nothing is
/// reviewed. A failed review is refused once it is noted and written as a finding.
func reviewRangeOfACheckout(in folder: String, home: String, say: (Line) -> Void) throws {
  let reviewer = try ReviewMachineFile(home: home).givenReviewer()
  let root = try Repository(holding: folder).root
  try fetchForReviews(root)
  let (found, said) = try rangeToReview(in: root, by: reviewer.name)
  for line in said { say(.passed("onegate review: \(line)")) }
  switch found {
  case .start(let tip): try noteStart(at: tip, in: root, by: reviewer, say: say)
  case .reviewed(let tip):
    say(.passed("onegate review: \(tip.prefix(12)), the default branch's tip, is reviewed already"))
  case .range:
    if case .failed(_, let why)? = try reviewRange(of: root, by: reviewer, home: home, say: say) {
      throw Refused(refusal(ofAFailureAs: why))
    }
  }
}

/// The start line noted on a tip: the reviewer's ranges begin after it.
private func noteStart(
  at tip: String, in clone: String, by reviewer: Reviewer, say: (Line) -> Void
) throws {
  let line = rangeStartLine(reviewer, tip: tip)
  try appendNote(line, on: tip, of: reviewer, in: clone, again: "onegate review range in \(clone)")
  say(
    .passed(
      "onegate review: \(reviewer.name) has no finished range \(clone)'s default branch reaches, so its ranges "
        + "begin after \(tip.prefix(12)), and the history before it waits for someone to ask: noted \(line)"
    ))
}

/// Of the ranges waiting, the one due longest at `now`, nil where none is due.
func rangeDueLongest(_ waiting: [(clone: String, range: ReviewRange)], at now: Date) -> (
  clone: String, range: ReviewRange
)? {
  waiting.filter { $0.range.due <= now }.min { $0.range.due < $1.range.due }
}

/// `onegate review waiting --each <folder of clones> [--repository <folder>]…`, for the timer of the machine that
/// reviews: in each clone, after the fetch of origin and its notes, each plan `plansToReview` finds reviewed, as a plan
/// holds work back, and a start noted where the reviewer has none; then one range alone, of all the clones' that are
/// due, the one due longest, so that a plan waits for one range's turn at most. A spent quota ends the run's ranges, as
/// the range's turn would be spent too. A clone that cannot be looked at, or a review that fails, is said and the rest
/// go on; it ends refused where any did.
func reviewWaiting(
  _ words: [String], from folder: String, home: String, say: (Line) -> Void
) throws {
  let began = ContinuousClock.now
  let reviewer = try ReviewMachineFile(home: home).givenReviewer()
  try refuseMissingFiles(of: reviewer)
  let clones = try clones(named: words, from: folder, command: "onegate review waiting")
  var failed: [String] = []
  var reviewed = 0
  var quotaSpent = false
  var waiting: [(clone: String, range: ReviewRange)] = []
  for clone in clones {
    do {
      guard try attempt(git(["remote", "get-url", "origin"]), in: clone).end == .exited(0) else {
        say(.passed("onegate review: \(clone) has no origin, so nothing of it is reviewed"))
        continue
      }
      // refused here, so that a clone whose name no review can be filed by is never the range chosen
      _ = try reviewedName(of: clone)
      try fetchForReviews(clone)
      for commit in try plansToReview(in: clone, by: reviewer.name) where !quotaSpent {
        reviewed += 1
        do {
          if try reviewPlan(commit, in: clone, home: home, say: say) == .quotaSpent {
            quotaSpent = true
          }
        } catch {
          // any error, so that the other plans and clones are still reviewed
          if let status = interruptedStatus {
            throw Refused("ended by a signal", end: .exited(status))
          }
          say(.failed("onegate review: \(clone) \(commit.prefix(12)): \(error)"))
          failed.append("\(clone) \(commit.prefix(12))")
        }
      }
      let (found, said) = try rangeToReview(in: clone, by: reviewer.name)
      for line in said { say(.passed("onegate review: \(clone): \(line)")) }
      switch found {
      case .start(let tip): try noteStart(at: tip, in: clone, by: reviewer, say: say)
      case .reviewed(let tip):
        say(.passed("onegate review: \(clone): reviewed up to its tip, \(tip.prefix(12))"))
      case .range(let range):
        waiting.append((clone, range))
        say(
          .passed(
            "onegate review: \(clone): \(range.commits.count) commits up to \(range.tip.prefix(12)) wait, due at "
              + reviewTimeFormat().string(from: range.due)))
      }
    } catch {
      if let status = interruptedStatus { throw Refused("ended by a signal", end: .exited(status)) }
      say(.failed("onegate review: \(clone): \(error)"))
      failed.append(clone)
    }
  }
  let now = Date()
  var range = "no range was due"
  if quotaSpent {
    range = "no range was reviewed, as \(reviewer.name)'s quota is spent"
  } else if let next = rangeDueLongest(waiting, at: now) {
    range = "the range of \(next.clone), due longest, had its turn"
    do {
      if case .failed(_, let why)? = try reviewRange(
        of: next.clone, by: reviewer, home: home, dueAt: now, say: say)
      {
        throw Refused(refusal(ofAFailureAs: why))
      }
    } catch {
      if let status = interruptedStatus { throw Refused("ended by a signal", end: .exited(status)) }
      say(.failed("onegate review: \(next.clone): \(error)"))
      failed.append(next.clone)
    }
  }
  let summary =
    "\(clones.count) clones looked at, \(reviewed) plans reviewed, \(waiting.count) ranges waiting; "
    + "\(range) (\(seconds(since: began))s)"
  guard failed.isEmpty else {
    throw Refused("\(summary); failed: \(failed.joined(separator: ", ")), each said above")
  }
  say(.passed("onegate review: \(summary)"))
}
