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
  /// An error came before a reviewer was started, as of a fetch that met no origin.
  case notBegun
  /// The review was made and its end is not on origin, so it would be due at once again.
  case notNoted
  /// Of a plan's review, whose failure or spent quota is noted once each reviewer has answered.
  case answered(AnswerOnAPlan)
  /// Its end is on origin, and something failed after that, as the telling of a plan's points.
  case failedOnceNoted
  /// The command that the review was given to started nothing, or its end did not come here, where the review may go on: it
  /// is no failure of the run and no answer, and says nothing of a quota.
  case noEndCame

  /// What it is of a plan's review, nil where it answers nothing.
  var answerOnAPlan: AnswerOnAPlan? {
    switch self {
    case .answered(let answer): answer
    case .done, .failed, .failedOnceNoted: .finished
    case .quotaSpent: .quotaSpent
    case .notBegun, .notNoted: .notNoted
    case .noEndCame: nil
    }
  }
}

/// How far a turn came, told by what makes it as it comes there, by which an error that ends it is known for one that cost no
/// review, one that lost the end of a review, or one that lost nothing.
enum StageOfATurn: Equatable, Sendable {
  case beforeTheReviewer
  /// Its reviewer is started, or has ended.
  case reviewing
  /// What came of it, points or an end, is being written on origin, which may have it or not. `isOfAReviewer` is false where
  /// none was started, as of a range that asks nobody anything or of findings that stood with no note.
  case writing(isOfAReviewer: Bool)
  /// Its end is on origin.
  case noted

  /// The stage as what came of the turn is written.
  var asItWrites: StageOfATurn {
    switch self {
    case .beforeTheReviewer: .writing(isOfAReviewer: false)
    case .reviewing: .writing(isOfAReviewer: true)
    case .writing, .noted: self
    }
  }

  /// How a turn ended that an error ended here.
  var endByAnError: EndOfATurn {
    switch self {
    case .beforeTheReviewer, .writing(isOfAReviewer: false): .notBegun
    case .reviewing, .writing(isOfAReviewer: true): .notNoted
    case .noted: .failedOnceNoted
    }
  }
}

/// How long a reviewer begins nothing once its quota was found spent, in seconds: a review that is tried costs a sandbox and a
/// copy of the repository for a refusal that comes in seconds, and most quotas are given back after hours, so that an hour
/// is little of what is waited anyway and leaves most of a place unused where the quota is back at once.
let quotaRest: TimeInterval = 60 * 60

/// How long a run leaves alone what an error ended, in seconds, which a test makes small. A run goes on for days, so what
/// it left to the next one would wait for days.
struct RestsAfterAnError: Equatable, Sendable {
  /// Where no reviewer was started: such an error, as of a network that was gone, is over soon and cost seconds, and each
  /// try that meets it again says it again, so that an hour, as after a spent quota, is little beside the day a range waits.
  var ofNoReview: TimeInterval = 60 * 60
  /// Where the review was made and its end is not on origin: it is made anew, which costs a whole review, so it waits as
  /// long as one that failed.
  var ofALostEnd = rangeWait
  /// Where the command that a review was given to started nothing, or its end did not come (`EndOfATurn.noEndCame`): of all
  /// that the reviewer has to review of the repository, so that the command is not asked without a pause.
  var ofNoEnd = TimeInterval(lookAgainAfter)
}

/// What an error ended a turn of, which the reviewer begins again once its time has come.
struct LeftAfterAnError: Hashable, Sendable {
  let pair: ReviewerOfARepository
  /// The commit of the plan, nil for the ranges and the parts of the repository.
  let plan: String?
}

/// A plan that a run has given to a reviewer, whose failure or spent quota is noted once each has answered (`reviewPlan`).
struct PlanOfARun: Equatable, Sendable {
  let clone: String
  let repository: String
  let commit: String
  /// The reviewers that had not reviewed it when the run first saw it.
  let asked: [String]
  /// The last of each, `notNoted` where an error left it on origin in no note.
  var answers: [String: AnswerOnAPlan] = [:]
  /// The reviewers whose command gave no end of its review, which may go on: what they did is known to nobody, so that
  /// each is waited for, whatever else ends.
  var ofNoEnd: Set<String> = []
  /// The reviewers whose answer was noted with all that there were.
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
  private let rests: RestsAfterAnError
  /// When each is begun again that an error ended, whose end is on origin nowhere: it would be begun at each look else.
  private var again: [LeftAfterAnError: Date] = [:]
  /// When the reviewer has something of the repository again for which a command gave no end.
  private var noEndUntil: [ReviewerOfARepository: Date] = [:]
  private(set) var plans: [PlanOfARun] = []

  init(rests: RestsAfterAnError = RestsAfterAnError()) { self.rests = rests }

  func placesTaken(by reviewer: String) -> Int {
    turns.count { $0.pair.reviewer == reviewer && $0.takesAPlace }
  }

  /// What begins now, for each reviewer in its free places: the plans first, as a plan holds work back, then the ranges
  /// that are due, the one due longest first, and where no range is left that could have the place the parts of paths,
  /// alike. A repository that the reviewer has a review under way of is passed over, one of which a command gave no end until
  /// its time has come, and so is what an error ended. A range that asks nothing of a reviewer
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
      busy.formUnion(own.map(\.pair).filter { waitsForACommand($0, at: now) }.map(\.repository))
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
          if mayRead(one.pair, commit, of: one.clone, at: now) {
            begin(.plan(commit: commit), of: one)
          }
        }
      }
      let left = own.filter { !waits(LeftAfterAnError(pair: $0.pair, plan: nil), at: now) }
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
    let left = again.filter { $0.key.pair.reviewer == name && $0.value > now }
    if let last = left.values.max() {
      let repositories = Set(left.keys.map(\.pair.repository)).count
      said +=
        "; \(repositories) repositories wait after an error, which was said as it came, until "
        + "\(reviewTimeFormat().string(from: last)) at the latest, or for the next run where that begins before"
    }
    let givenNoEnd = noEndUntil.filter { $0.key.reviewer == name && $0.value > now }
    if let last = givenNoEnd.values.max() {
      said +=
        "; \(givenNoEnd.count) repositories wait as the command that a review was given to gave no end of it, which was "
        + "said as it came, until \(reviewTimeFormat().string(from: last)) at the latest, or for the next run where that "
        + "begins before"
    }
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
    return !waits(LeftAfterAnError(pair: one.pair, plan: nil), at: now)
      && !waitsForACommand(one.pair, at: now) && !turns.contains { $0.pair == one.pair }
  }

  private func waits(_ left: LeftAfterAnError, at now: Date) -> Bool {
    again[left].map { $0 > now } ?? false
  }

  private func waitsForACommand(_ pair: ReviewerOfARepository, at now: Date) -> Bool {
    noEndUntil[pair].map { $0 > now } ?? false
  }

  private func mayBegin(_ reviewer: String, at now: Date) -> Bool {
    guard let until = resting[reviewer] else { return true }
    return until <= now && trials[reviewer] == nil
  }

  /// Not where it has answered, as a look lists the plan until that is noted, unless an error left the answer on origin
  /// nowhere and its time has come.
  private func mayRead(
    _ pair: ReviewerOfARepository, _ commit: String, of clone: String, at now: Date
  ) -> Bool {
    if let until = again[LeftAfterAnError(pair: pair, plan: commit)] { return until <= now }
    return !plans.contains {
      $0.clone == clone && $0.commit == commit && $0.answers[pair.reviewer] != nil
    }
  }

  /// Keeps who is asked about each plan that a look found, by the first look that did: a later one lists those alone that
  /// have noted nothing yet.
  mutating func see(_ waiting: [WhatWaits]) {
    for one in waiting {
      for commit in one.plans
      where !plans.contains(where: { $0.clone == one.clone && $0.commit == commit }) {
        let asked = waiting.filter { $0.clone == one.clone && $0.plans.contains(commit) }
          .map(\.pair.reviewer)
        plans.append(
          PlanOfARun(
            clone: one.clone, repository: one.pair.repository, commit: commit, asked: asked))
      }
    }
  }

  mutating func begin(_ turn: ReviewTurn) {
    turns.append(turn)
    again[turn.leftAfterAnError] = nil
    noEndUntil[turn.pair] = nil
    if let at = place(ofThePlanOf: turn) {
      // it reads the plan anew, and is waited for as if it had not answered
      plans[at].answers[turn.pair.reviewer] = nil
      plans[at].ofNoEnd.remove(turn.pair.reviewer)
      plans[at].noted.remove(turn.pair.reviewer)
    }
    if turn.takesAPlace, resting[turn.pair.reviewer] != nil { trials[turn.pair.reviewer] = turn }
  }

  private func place(ofThePlanOf turn: ReviewTurn) -> Int? {
    guard case .plan(let commit) = turn.kind else { return nil }
    return plans.firstIndex { $0.clone == turn.clone && $0.commit == commit }
  }

  /// `now` is when the end came. A review that was under way before the quota was spent says nothing of whether it is back.
  mutating func end(_ turn: ReviewTurn, as end: EndOfATurn, at now: Date) {
    let reviewer = turn.pair.reviewer
    if let at = turns.firstIndex(of: turn) { turns.remove(at: at) }
    if let at = place(ofThePlanOf: turn) {
      plans[at].answers[reviewer] = end.answerOnAPlan
      if end == .noEndCame { plans[at].ofNoEnd.insert(reviewer) }
    }
    switch end {
    case .quotaSpent, .answered(.quotaSpent):
      resting[reviewer] = now.addingTimeInterval(quotaRest)
      trials[reviewer] = nil
      return
    case .notBegun: again[turn.leftAfterAnError] = now.addingTimeInterval(rests.ofNoReview)
    case .notNoted: again[turn.leftAfterAnError] = now.addingTimeInterval(rests.ofALostEnd)
    case .noEndCame: noEndUntil[turn.pair] = now.addingTimeInterval(rests.ofNoEnd)
    case .done, .failed, .failedOnceNoted, .answered: break
    }
    guard trials[reviewer] == turn else { return }
    trials[reviewer] = nil
    // else nobody has asked the reviewer yet whether its quota is back
    if end != .notBegun, end != .noEndCame { resting[reviewer] = nil }
  }

  /// The plans that every one of `reviewers` has answered that was asked and still can: what did not finish is to be noted now.
  /// One whose quota was spent on another review is not waited for, and what it answers once it is tried again is noted then;
  /// nor is one that the machine's file gives no more. But one whose review of the plan was given out and came to no end is.
  func plansAnswered(by reviewers: [String]) -> [PlanOfARun] {
    plans.filter { plan in
      !plan.leftToNote.isEmpty
        && plan.asked.allSatisfy { reviewer in
          let isUnderWay = turns.contains {
            $0.clone == plan.clone && $0.pair.reviewer == reviewer
              && $0.kind == .plan(commit: plan.commit)
          }
          return plan.answers[reviewer] != nil
            || ((resting[reviewer] != nil || !reviewers.contains(reviewer)) && !isUnderWay
              && !plan.ofNoEnd.contains(reviewer))
        }
    }
  }

  /// The plans that a reviewer read without finishing and another was still to read: nothing says so on origin, as what is
  /// noted of the first would speak for the other.
  func plansLeftUnnoted() -> [PlanOfARun] {
    plans.filter { !$0.leftToNote.isEmpty }
  }

  /// The answers of `plan` were to be noted at `now`, and those of the reviewers `notNoted` are on origin nowhere all the same: a
  /// review that failed was made and is lost, and one that a spent quota ended was none.
  mutating func setNoted(_ plan: PlanOfARun, but notNoted: [String] = [], at now: Date) {
    guard let at = plans.firstIndex(where: { $0.clone == plan.clone && $0.commit == plan.commit })
    else { return }
    for reviewer in notNoted where plan.leftToNote[reviewer] != nil {
      let left = LeftAfterAnError(
        pair: ReviewerOfARepository(reviewer: reviewer, repository: plan.repository),
        plan: plan.commit)
      let wasNoReview = plan.answers[reviewer] == .quotaSpent
      again[left] = now.addingTimeInterval(wasNoReview ? rests.ofNoReview : rests.ofALostEnd)
      plans[at].answers[reviewer] = .notNoted
    }
    plans[at].noted.formUnion(Set(plan.answers.keys).subtracting(notNoted))
  }
}

extension ReviewTurn {
  fileprivate var leftAfterAnError: LeftAfterAnError {
    guard case .plan(let commit) = kind else { return LeftAfterAnError(pair: pair, plan: nil) }
    return LeftAfterAnError(pair: pair, plan: commit)
  }
}
