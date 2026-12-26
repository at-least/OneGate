import Foundation

/// What a look at one clone found, by a thread of its own: values alone, which the thread that runs the command says and
/// keeps.
struct LookAtAClone: Sendable {
  var waiting: [WhatWaits] = []
  /// What there is to say of the clone, each with no `one-gate review: ` before it.
  var said: [String] = []
  /// What could not be looked at, and why.
  var failed: [Failure] = []

  struct Failure: Equatable, Sendable {
    let what: String
    let why: String
  }
}

/// After the fetch of origin and its notes, what waits in `clone` at `now` for each of `reviewers`, and a start noted where
/// one has none. Any error is kept by what it is of, so that the rest is looked at. The first look of a run says how many
/// points nobody weighed name a path that is read whole, which asks for the findings; the range that ends an entry says it
/// of that path itself.
func look(
  at clone: String, for reviewers: [Reviewer], of machine: ReviewMachineFile, home: String,
  now: Date, isTheFirst: Bool
) -> LookAtAClone {
  var found = LookAtAClone()
  func tried(_ what: String, _ work: () throws -> [String]) {
    do { found.said += try work() } catch {
      found.failed.append(LookAtAClone.Failure(what: what, why: "\(error)"))
    }
  }
  var fetched: String?
  tried(clone) {
    if let why = try whyNothingIsReviewed(
      of: clone, findings: machine.findings, machineFile: machine.path)
    {
      return [why]
    }
    // refused here, so that a clone whose name no review can be filed by is never the one chosen
    let name = try reviewedName(of: clone)
    var said: [String] = []
    try fetchForReviews(clone) { said.append($0.ofTheReviews) }
    fetched = name
    return said
  }
  guard let repository = fetched else {
    // of a clone that is passed over nothing waits
    guard !found.failed.isEmpty else { return found }
    found.waiting = reviewers.map {
      WhatWaits(
        clone: clone,
        pair: ReviewerOfARepository(reviewer: $0.name, repository: nameOfClone(clone)),
        isKnown: false)
    }
    return found
  }
  var plans: [(commit: String, by: [String])] = []
  tried(clone) {
    let toReview = try plansToReview(in: clone, by: reviewers.map(\.name))
    plans = toReview.plans
    return toReview.said.map { "\(clone): \($0)" }
  }
  var read: [(path: String, commit: String)] = []
  for reviewer in reviewers {
    let what = "\(clone) by \(reviewer.name)"
    var one = WhatWaits(
      clone: clone, pair: ReviewerOfARepository(reviewer: reviewer.name, repository: repository))
    one.plans = plans.filter { $0.by.contains(reviewer.name) }.map(\.commit)
    one.isKnown = false
    tried(what) {
      let (range, behind, said) = try rangeThatWaits(in: clone, for: reviewer, at: now)
      (one.range, one.behind, one.isKnown) = (range, behind, true)
      return said
    }
    let isTheRangeKnown = one.isKnown
    one.isKnown = false
    tried(what) {
      let (reads, said) = try pathsBeingRead(in: clone, by: reviewer.name)
      one.isKnown = isTheRangeKnown
      one.openParts = reads.map(\.open.count).reduce(0, +)
      one.partDue = partDueLongest(reads, .due(at: .distantFuture))?.part.due
      for path in reads where !path.open.isEmpty && !read.contains(where: { $0.path == path.path })
      {
        read.append((path.path, path.commit))
      }
      return (said + saidOfTheParts(of: reads)).map { "\(what): \($0)" }
    }
    found.waiting.append(one)
  }
  if isTheFirst {
    tried(clone) {
      var said: [String] = []
      try sayPointsNotTakenUp(
        of: read, in: clone, findings: machine.findingsOrigin(), home: home
      ) { said.append($0.ofTheReviews) }
      return said
    }
  }
  return found
}

/// The range of a clone that waits for a reviewer, how many commits do, and what is to be said of it, with when it is due; nil
/// where its tip is
/// reviewed, or ends a range that the reviewer is given no more, or the reviewer has no finished line there, whose start is
/// then noted.
private func rangeThatWaits(in clone: String, for reviewer: Reviewer, at now: Date) throws -> (
  RangeThatWaits?, behind: CommitsBehind?, said: [String]
) {
  let (found, told) = try rangeToReview(
    in: clone, by: reviewer.name, commitsAtMost: reviewer.rangeCommits)
  let begins = "\(clone) by \(reviewer.name): "
  var said = told.map { begins + $0 }
  switch found {
  case .start(let tip):
    try noteStart(at: tip, in: clone, by: reviewer) { said.append($0.ofTheReviews) }
    return (nil, nil, said)
  case .reviewed(let tip):
    return (nil, nil, said + ["\(begins)reviewed up to its tip, \(tip.prefix(12))"])
  case .passedOver(let tip):
    return (
      nil, nil,
      said + ["\(begins)nothing waits up to its tip, \(tip.prefix(12)), which is not reviewed"]
    )
  case .range(let range):
    said.append(
      "\(begins)\(range.commits.count) commits up to \(range.tip.prefix(12)) wait, due at "
        + reviewTimeFormat().string(from: range.due))
    let startsNoReviewer = try range.due <= now && asksNobody(range, of: clone)
    let waits = RangeThatWaits(due: range.due, startsNoReviewer: startsNoReviewer)
    return (waits, range.behind, said)
  }
}

/// What each line of `one-gate review` begins with.
let reviewLineBegins = "one-gate review: "

extension Line {
  /// The line's text without what the command's lines begin with, which who says it puts there.
  fileprivate var ofTheReviews: String {
    switch self {
    case .passed(let text), .failed(let text):
      text.hasPrefix(reviewLineBegins) ? String(text.dropFirst(reviewLineBegins.count)) : text
    }
  }
}

/// `say` for a review that runs beside others, whose lines come between one another: each names the reviewer and the
/// repository, each line of what a program printed too.
func naming(_ pair: ReviewerOfARepository, _ say: @escaping @Sendable (Line) -> Void)
  -> @Sendable (Line) -> Void
{
  @Sendable func of(_ text: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
      "\(reviewLineBegins)\(pair.repository) by \(pair.reviewer): "
        + (line.hasPrefix(reviewLineBegins) ? line.dropFirst(reviewLineBegins.count) : line)
    }.joined(separator: "\n")
  }
  return { line in
    switch line {
    case .passed(let text): say(.passed(of(text)))
    case .failed(let text): say(.failed(of(text)))
    }
  }
}
