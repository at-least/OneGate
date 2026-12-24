import Foundation

/// A reviewer and a repository, by their names: the two have one review at a time (`inTurn`).
struct ReviewerOfARepository: Hashable, Sendable {
  let reviewer: String
  let repository: String
}

/// What a look at one clone found that waits there for one reviewer.
struct WhatWaits: Equatable, Sendable {
  let clone: String
  let pair: ReviewerOfARepository
  /// Whether the look could tell what waits: else the rest is empty for that alone.
  var isKnown = true
  /// nil where no commit waits.
  var behind: CommitsBehind?
  /// The parts of paths that are read whole and are open, those that wait for someone to ask too.
  var openParts = 0
  /// The commits of its plans that this reviewer has not reviewed.
  var plans: [String] = []
  var range: RangeThatWaits?
  /// When the part of a path that is due longest is due, nil where none is that has a turn before someone asks.
  var partDue: Date?
}

/// The range of a clone that waits for a reviewer, and what of the look at it decides when it has its turn.
struct RangeThatWaits: Equatable, Sendable {
  let due: Date
  /// Whether nothing of it is asked of a reviewer, so that its turn takes no place. Looked at once it is due.
  let startsNoReviewer: Bool
}

/// How many reviews of ranges and plans a reviewer has under way at the most, by the machine's file.
struct PlacesOfAReviewer: Equatable, Sendable {
  let reviewer: String
  let atOnce: Int
}

/// One review that a run of `one-gate review waiting` begins, on a thread of its own.
struct ReviewTurn: Equatable, Sendable {
  enum Kind: Equatable, Sendable {
    case plan(commit: String)
    case range
    /// A range that is noted and asked of nobody, which takes no place.
    case rangeOfNoReviewer
    /// The part of a path due longest.
    case part
  }
  let clone: String
  let pair: ReviewerOfARepository
  let kind: Kind

  var takesAPlace: Bool { kind != .rangeOfNoReviewer }
}

/// How a turn ended, as its thread sends it to the thread that runs the command.
enum EndOfATurn: Equatable, Sendable {
  /// Its end is on origin, or nothing was left to review.
  case done
  /// The review failed, which is noted: it is due again a day later.
  case failed
  case quotaSpent
  /// Its end is not on origin, so it would be due at once again.
  case notNoted
  /// Of a plan's review, whose failure or spent quota is noted once each reviewer has answered.
  case answered(AnswerOnAPlan)
  /// A plan's review that is noted and whose points did not reach the session, or may not have.
  case notTold
}

/// How long a reviewer begins nothing once its quota was found spent, in seconds: a review that is tried costs a sandbox and a
/// copy of the repository for a refusal that comes in seconds, and most quotas are given back after hours, so that an hour
/// is little of what is waited anyway and leaves most of a place unused where the quota is back at once.
let quotaRest: TimeInterval = 60 * 60

/// A plan that a run has given to a reviewer, whose failure or spent quota is noted once each has answered (`reviewPlan`).
struct PlanOfARun: Equatable, Sendable {
  let clone: String
  let commit: String
  /// The reviewers that had not reviewed it when the run first saw it.
  let asked: [String]
  var answers: [String: AnswerOnAPlan] = [:]
  /// The reviewers whose answer was noted with all that there were, or could not be.
  var noted: Set<String> = []

  /// The answers that say a review did not finish, and that nothing on origin says yet.
  var leftToNote: [String: AnswerOnAPlan] {
    answers.filter { !noted.contains($0.key) && $0.value != .finished && $0.value != .notNoted }
  }
}

/// What a run of `one-gate review waiting` has under way, and what it knows by the ends that came: owned by the thread that
/// runs the command, and a value, so that what begins next is a function of it, of what waits, the places and the time.
struct ReviewsUnderWay: Equatable {
  private(set) var turns: [ReviewTurn] = []
  /// The reviewers whose quota was found spent, by when each is tried again: with one review alone, whose end says whether the
  /// quota is back.
  private(set) var resting: [String: Date] = [:]
  private var trials: [String: ReviewTurn] = [:]
  /// Whose review's end is not on origin: the next run has it, as this one would review it at each look again.
  private(set) var leftToTheNextRun: Set<ReviewerOfARepository> = []
  private(set) var plans: [PlanOfARun] = []

  func placesTaken(by reviewer: String) -> Int {
    turns.count { $0.pair.reviewer == reviewer && $0.takesAPlace }
  }

  /// What begins now, for each reviewer in its free places: the plans first, as a plan holds work back, then the ranges
  /// that are due, the one due longest first, and where no range is left that could have the place the parts of paths,
  /// alike. A repository that the reviewer has a review under way of is passed over. A range that asks nothing of a reviewer
  /// begins whether a place is free or not. A reviewer whose quota is spent begins nothing until it is tried again, and then
  /// one review alone, until that has ended.
  func whatBegins(of waiting: [WhatWaits], places: [PlacesOfAReviewer], at now: Date)
    -> [ReviewTurn]
  {
    var begun: [ReviewTurn] = []
    for (reviewer, atOnce) in places.map({ ($0.reviewer, $0.atOnce) })
    where mayBegin(reviewer, at: now) {
      let own = waiting.filter { $0.pair.reviewer == reviewer }
      var busy = Set(turns.filter { $0.pair.reviewer == reviewer }.map(\.pair.repository))
      let isTried = resting[reviewer] != nil
      var free = min(atOnce - placesTaken(by: reviewer), isTried ? 1 : atOnce)
      func begin(_ kind: ReviewTurn.Kind, of one: WhatWaits) {
        let turn = ReviewTurn(clone: one.clone, pair: one.pair, kind: kind)
        if turn.takesAPlace {
          guard free > 0 else { return }
          free -= 1
        }
        if busy.insert(one.pair.repository).inserted { begun.append(turn) }
      }
      for one in own {
        for commit in one.plans where !busy.contains(one.pair.repository) {
          if !hasAnswered(reviewer, on: commit, of: one.clone) {
            begin(.plan(commit: commit), of: one)
          }
        }
      }
      let left = own.filter { !leftToTheNextRun.contains($0.pair) }
      let ranges = left.compactMap { one in one.range.map { (one: one, range: $0) } }
        .filter { $0.range.due <= now }.sorted { $0.range.due < $1.range.due }
      for (one, range) in ranges where !busy.contains(one.pair.repository) {
        begin(range.startsNoReviewer ? .rangeOfNoReviewer : .range, of: one)
      }
      guard ranges.allSatisfy({ busy.contains($0.one.pair.repository) }) else { continue }
      let parts = left.compactMap { one in one.partDue.map { (one: one, due: $0) } }
        .filter { $0.due <= now }.sorted { $0.due < $1.due }
      for (one, _) in parts where !busy.contains(one.pair.repository) { begin(.part, of: one) }
    }
    return begun
  }

  /// How far a reviewer is behind, in the words a reader looks for by `is behind by`: every commit that waits counts, due or
  /// not, in a review under way or not. Then what holds it up, where anything does.
  func howFarBehind(_ reviewer: PlacesOfAReviewer, waiting: [WhatWaits], at now: Date) -> String {
    let name = reviewer.reviewer
    let own = waiting.filter { $0.pair.reviewer == name }
    let behind = own.compactMap(\.behind)
    let parts = own.map(\.openParts).reduce(0, +)
    let saidOfParts = "\(parts) open part\(parts == 1 ? "" : "s") of paths that are read whole"
    let taken = placesTaken(by: name)
    var said = "\(name) is behind by "
    if let oldest = behind.map(\.since).min() {
      said +=
        "\(behind.map(\.commits).reduce(0, +)) commits of \(behind.count) repositories, the oldest from "
        + "\(reviewTimeFormat().string(from: oldest)); \(taken) of \(reviewer.atOnce) places taken"
        + (parts > 0 ? "; and by \(saidOfParts)" : "")
    } else if parts > 0 {
      said += "\(saidOfParts); \(taken) of \(reviewer.atOnce) places taken"
    } else {
      said += "nothing"
    }
    let unknown = own.count { !$0.isKnown }
    if unknown > 0 { said += "; \(unknown) clones could not be looked at, as said above" }
    if let until = resting[name] {
      said +=
        "; its quota is spent, and it is tried again at \(reviewTimeFormat().string(from: until)), or by the next run "
        + "where that begins before"
    } else if taken >= reviewer.atOnce, own.contains(where: { isDueAndNotUnderWay($0, at: now) }) {
      said +=
        "; a range is due and no place is free: \"at-once\" in the machine's file is what bounds it"
    }
    return said
  }

  private func isDueAndNotUnderWay(_ one: WhatWaits, at now: Date) -> Bool {
    guard let range = one.range, range.due <= now, !range.startsNoReviewer else { return false }
    return !leftToTheNextRun.contains(one.pair) && !turns.contains { $0.pair == one.pair }
  }

  private func mayBegin(_ reviewer: String, at now: Date) -> Bool {
    guard let until = resting[reviewer] else { return true }
    return until <= now && trials[reviewer] == nil
  }

  private func hasAnswered(_ reviewer: String, on commit: String, of clone: String) -> Bool {
    plans.contains { $0.clone == clone && $0.commit == commit && $0.answers[reviewer] != nil }
  }

  /// Keeps who is asked about each plan that a look found, by the first look that did: a later one lists those alone that
  /// have noted nothing yet.
  mutating func see(_ waiting: [WhatWaits]) {
    for one in waiting {
      for commit in one.plans
      where !plans.contains(where: { $0.clone == one.clone && $0.commit == commit }) {
        let asked = waiting.filter { $0.clone == one.clone && $0.plans.contains(commit) }
          .map(\.pair.reviewer)
        plans.append(PlanOfARun(clone: one.clone, commit: commit, asked: asked))
      }
    }
  }

  mutating func begin(_ turn: ReviewTurn) {
    turns.append(turn)
    if turn.takesAPlace, resting[turn.pair.reviewer] != nil { trials[turn.pair.reviewer] = turn }
  }

  /// `now` is when the end came. A review that was under way before the quota was spent says nothing of whether it is back.
  mutating func end(_ turn: ReviewTurn, as end: EndOfATurn, at now: Date) {
    let reviewer = turn.pair.reviewer
    if let at = turns.firstIndex(of: turn) { turns.remove(at: at) }
    if case .plan(let commit) = turn.kind,
      let at = plans.firstIndex(where: { $0.clone == turn.clone && $0.commit == commit })
    {
      if case .answered(let answer) = end { plans[at].answers[reviewer] = answer }
      if end == .notTold { plans[at].answers[reviewer] = .finished }
    }
    switch end {
    case .quotaSpent, .answered(.quotaSpent):
      resting[reviewer] = now.addingTimeInterval(quotaRest)
      trials[reviewer] = nil
      return
    case .notNoted: leftToTheNextRun.insert(turn.pair)
    case .done, .failed, .notTold, .answered: break
    }
    if trials[reviewer] == turn { (trials[reviewer], resting[reviewer]) = (nil, nil) }
  }

  /// The plans that every one of `reviewers` has answered that was asked and still can: what did not finish is to be noted now.
  /// One whose quota was spent on another review is not waited for, and what it answers once it is tried again is noted then;
  /// nor is one that the machine's file gives no more.
  func plansAnswered(by reviewers: [String]) -> [PlanOfARun] {
    plans.filter { plan in
      !plan.leftToNote.isEmpty
        && plan.asked.allSatisfy { reviewer in
          let isUnderWay = turns.contains {
            $0.clone == plan.clone && $0.pair.reviewer == reviewer
              && $0.kind == .plan(commit: plan.commit)
          }
          return plan.answers[reviewer] != nil
            || ((resting[reviewer] != nil || !reviewers.contains(reviewer)) && !isUnderWay)
        }
    }
  }

  /// The plans that a reviewer read without finishing and another was still to read: nothing says so on origin, as what is
  /// noted of the first would speak for the other.
  func plansLeftUnnoted() -> [PlanOfARun] {
    plans.filter { !$0.leftToNote.isEmpty }
  }

  mutating func setNoted(_ plan: PlanOfARun) {
    guard let at = plans.firstIndex(where: { $0.clone == plan.clone && $0.commit == plan.commit })
    else { return }
    plans[at].noted.formUnion(plan.answers.keys)
  }
}
