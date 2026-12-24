import Foundation
import Synchronization

/// How many clones a look fetches side by side. A fetch mostly waits for origin, so twenty one after another take a minute;
/// and an ssh server begins to turn connections away at ten that have not signed in yet (sshd's MaxStartups), among which it
/// counts the fetches and pushes of the reviews under way.
let clonesLookedAtAtOnce = 6

/// `one-gate review waiting --each <folder of clones> [--repository <folder>]…`, for the timer of the machine that
/// reviews: what waits in the clones is reviewed side by side, each review on a thread of its own, as many of a reviewer at
/// once as its `at-once` says. The thread that runs the command alone owns what is under way: it looks at the clones, begins
/// what `ReviewsUnderWay.whatBegins` gives, waits until a review ends, takes its end as a value and looks again, until
/// nothing is under way and nothing begins. A spent quota ends that reviewer's reviews of the run, as each turn of it would
/// be spent too, and no other's.
/// A clone `whyNothingIsReviewed` names a reason for is passed over before anything of it is fetched, and said. A clone that
/// cannot be looked at, or a review that fails, is said and the rest go on; it ends refused where any did. After a signal
/// nothing more begins, and the run ends once each review under way has.
func reviewWaiting(
  _ words: [String], from folder: String, home: String, say: @escaping @Sendable (Line) -> Void
) throws {
  let machine = try ReviewMachineFile(home: home)
  let reviewers = try machine.reviewersWithinTheMemory()
  try refuseWhatIsMissing(for: reviewers, shown: machine.shown, home: home)
  let clones = try clones(named: words, from: folder, command: "one-gate review waiting")
  var run = RunOfReviews(
    machine: machine, reviewers: reviewers, clones: clones, home: home, say: say)
  try run.goOn()
}

/// What the threads of a run send to the thread that runs the command, which alone takes it out. Its lock is held for one
/// append or one taking out: a thread that runs no task can await no stream or actor. It holds the end of each review under
/// way at the most.
private final class EndsSent: Sendable {
  private let sent = Mutex<[EndSent]>([])
  private let came = DispatchSemaphore(value: 0)

  func send(_ one: EndSent) {
    sent.withLock { $0.append(one) }
    came.signal()
  }

  /// Each that came since the last call, one at the least, for which it waits.
  func next() -> [EndSent] {
    while true {
      came.wait()
      let all = sent.withLock { sent in
        defer { sent = [] }
        return sent
      }
      // the signals of several that were taken out together are left over
      if !all.isEmpty { return all }
    }
  }
}

private struct EndSent: Sendable {
  let turn: ReviewTurn
  let end: EndOfATurn
}

/// A run of `one-gate review waiting`, owned by the thread that runs the command.
private struct RunOfReviews {
  let machine: ReviewMachineFile
  let reviewers: [Reviewer]
  let clones: [String]
  let home: String
  let say: @Sendable (Line) -> Void

  private let began = ContinuousClock.now
  private let ends = EndsSent()
  private var underWay = ReviewsUnderWay()
  /// Each once, in the order they failed.
  private var failed: [String] = []
  /// What the last look said, of which the next says nothing again.
  private var saidLast: Set<String> = []
  private var looks = 0
  /// How many turns each reviewer had, by what they were of.
  private var turnsHad: [String: [String: Int]] = [:]

  init(
    machine: ReviewMachineFile, reviewers: [Reviewer], clones: [String], home: String,
    say: @escaping @Sendable (Line) -> Void
  ) {
    self.machine = machine
    self.reviewers = reviewers
    self.clones = clones
    self.home = home
    self.say = say
  }

  /// Throws once nothing is under way any more, and never before.
  mutating func goOn() throws {
    while true {
      lookAndBegin()
      // what a signal ends is waited for too, as each deletes what it made
      guard !underWay.turns.isEmpty else { break }
      for one in ends.next() { take(one.end, of: one.turn) }
      noteWhatWasAnswered()
    }
    if let status = interruptedStatus { throw Refused("ended by a signal", end: .exited(status)) }
    try sayTheEnd()
  }

  private func sayTheEnd() throws {
    let had = reviewers.map { reviewer in
      let turns = (turnsHad[reviewer.name] ?? [:]).sorted { $0.key < $1.key }
        .map { "\($0.key) \($0.value)" }.joined(separator: ", ")
      return "\(reviewer.name): \(turns.isEmpty ? "nothing begun" : turns)"
        + (underWay.quotaSpent.contains(reviewer.name)
          ? ", and its quota is spent, so the next run tries again" : "")
    }
    let summary =
      "\(clones.count) clones looked at \(looks) time\(looks == 1 ? "" : "s"); \(had.joined(separator: "; ")) "
      + "(\(seconds(since: began))s)"
    guard failed.isEmpty else {
      throw Refused("\(summary); failed: \(failed.joined(separator: ", ")), each said above")
    }
    say(.passed("one-gate review: \(summary)"))
  }

  /// `what` failed, whose reason is said or was.
  private mutating func fails(_ what: String) {
    if !failed.contains(what) { failed.append(what) }
  }

  private mutating func lookAndBegin() {
    if isInterrupted { return }
    looks += 1
    let (machine, reviewers, home, isTheFirst, now) = (
      machine, reviewers, home, looks == 1, Date()
    )
    let looked = eachOnAThread(clones, atMost: clonesLookedAtAtOnce) { clone in
      look(
        at: clone, for: reviewers, of: machine, home: home, now: now, isTheFirst: isTheFirst)
    }
    // what a signal ended says nothing of the clones
    if isInterrupted { return }
    var saidNow: Set<String> = []
    for one in looked {
      for line in one.said where saidNow.insert(line).inserted && !saidLast.contains(line) {
        say(.passed("one-gate review: \(line)"))
      }
      for failure in one.failed {
        let line = "\(failure.what): \(failure.why)"
        if saidNow.insert(line).inserted, !saidLast.contains(line) {
          say(.failed("one-gate review: \(line)"))
        }
        fails(failure.what)
      }
    }
    saidLast = saidNow
    let waiting = looked.flatMap(\.waiting)
    underWay.see(waiting)
    let places = reviewers.map { PlacesOfAReviewer(reviewer: $0.name, atOnce: $0.atOnce) }
    for turn in underWay.whatBegins(of: waiting, places: places, at: now) { begin(turn, at: now) }
  }

  private mutating func begin(_ turn: ReviewTurn, at now: Date) {
    guard let reviewer = reviewers.first(where: { $0.name == turn.pair.reviewer }) else { return }
    underWay.begin(turn)
    turnsHad[reviewer.name, default: [:]][turn.kind.counted, default: 0] += 1
    let (shown, home, ends, say) = (machine.shown, home, ends, naming(turn.pair, say))
    let thread = Thread {
      let end = turn.made(by: reviewer, shown: shown, home: home, dueAt: now, say: say)
      ends.send(EndSent(turn: turn, end: end))
    }
    // the main thread's, on which a call by hand reviews, and macOS gives others 512 KB
    thread.stackSize = 8 << 20
    thread.start()
  }

  private mutating func take(_ end: EndOfATurn, of turn: ReviewTurn) {
    underWay.end(turn, as: end)
    switch end {
    case .failed, .notNoted, .notTold, .answered(.notNoted):
      fails("\(turn.clone) by \(turn.pair.reviewer)")
    case .done, .quotaSpent, .answered: break
    }
  }

  /// What did not finish of each plan that every reviewer has answered is noted, by this thread, as that takes seconds.
  private mutating func noteWhatWasAnswered() {
    if isInterrupted { return }
    for plan in underWay.plansAnswered() {
      underWay.setNoted(plan)
      let answers = reviewers.compactMap { reviewer in
        plan.answers[reviewer.name].map { (reviewer: reviewer, answer: $0) }
      }
      do {
        let toReview = try PlanToReview(
          plan.commit, in: plan.clone, of: reviewedName(of: plan.clone))
        let unfinished = try noteWhatDidNotFinish(of: toReview, answers, home: home, say: say)
        for name in unfinished.failed { fails("\(plan.clone) by \(name)") }
      } catch {
        // a signal's own line says what it ended
        if isInterrupted { return }
        say(.failed("one-gate review: \(plan.clone) \(plan.commit.prefix(12)): \(error)"))
        fails(plan.clone)
      }
    }
  }
}

extension ReviewTurn.Kind {
  /// What the last line counts such turns as.
  fileprivate var counted: String {
    switch self {
    case .plan: "plans"
    case .range: "ranges"
    case .rangeOfNoReviewer: "ranges of paths that are not reviewed alone"
    case .part: "parts of paths"
    }
  }
}

extension ReviewTurn {
  /// The turn had, on the thread that calls: every error of it is said here and is its end, a signal's too, whose own last
  /// line is the command's.
  fileprivate func made(
    by reviewer: Reviewer, shown: [String], home: String, dueAt now: Date, say: (Line) -> Void
  ) -> EndOfATurn {
    func failed(_ why: String) -> EndOfATurn {
      say(.failed("one-gate review: \(why)"))
      return .failed
    }
    do {
      switch kind {
      case .plan(let commit):
        let plan = try PlanToReview(commit, in: clone, of: pair.repository)
        return .answered(
          try answerOnAPlan(
            plan, by: reviewer, shown: shown, home: home, unlessNoted: true, say: say))
      case .range, .rangeOfNoReviewer:
        switch try reviewRange(
          of: clone, by: reviewer, shown: shown, home: home, dueAt: now,
          startsAReviewer: kind == .range, say: say)
        {
        case .ended(.failed(_, let why)): return failed(refusal(ofAFailureAs: why))
        case .ended(.quotaSpent): return .quotaSpent
        case .ended(.points), .passedOver, nil: return .done
        }
      case .part:
        let turn = try readNextPart(
          of: clone, by: reviewer, shown: shown, home: home, .due(at: now), say: say)
        if let why = refusal(ofAFailureOf: turn) { return failed(why) }
        if case .quotaSpent? = turn?.end { return .quotaSpent }
        return .done
      }
    } catch let notTold as PointsNotTold {
      // after a signal too, as nothing else tells anyone to send them
      say(.failed("one-gate review: \(notTold)"))
      return .notTold
    } catch {
      if !isInterrupted {
        say(
          .failed(
            "one-gate review: \(error); this run does not try it again, as it would at once and without end, and the next "
              + "one does"))
      }
      if case .plan = kind { return .answered(.notNoted) }
      return .notNoted
    }
  }
}
