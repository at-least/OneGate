import Foundation
import OneGate

/// How long main has no new commit before its full run begins, so that the commits of one piece of work share a run.
let quiet: TimeInterval = 30 * 60
/// How long a commit may wait for a full run: past it the run begins though main still moves or the machine is busy,
/// and gives way to nobody.
let longestWait: TimeInterval = 6 * 3600
/// How long the same steps may fail before their session is told once more.
let toldAgainAfter: TimeInterval = 24 * 3600
/// How long a failure told to nobody, or a repository that cannot be run, waits before the user is told.
let alertAfter: TimeInterval = 3 * 3600

/// A duration as a message to a session says it: "30 min", "3 hours", "a day", so that each message takes the value
/// from its constant above.
func inWords(_ duration: TimeInterval) -> String {
  let minutes = Int(duration / 60)
  if minutes % (24 * 60) == 0 {
    return minutes == 24 * 60 ? "a day" : "\(minutes / (24 * 60)) days"
  }
  if minutes % 60 == 0 { return minutes == 60 ? "an hour" : "\(minutes / 60) hours" }
  return "\(minutes) min"
}

/// The same as an alert to the user says it, in Traditional Chinese: "30 分鐘", "3 小時", "1 天".
func inChinese(_ duration: TimeInterval) -> String {
  let minutes = Int(duration / 60)
  if minutes % (24 * 60) == 0 { return "\(minutes / (24 * 60)) 天" }
  if minutes % 60 == 0 { return "\(minutes / 60) 小時" }
  return "\(minutes) 分鐘"
}

extension RunEnd {
  /// Which failure it is, the same for the same steps on a later commit; nil for an end that is none.
  var failure: String? {
    switch self {
    case .passed, .notForThisSystem: nil
    case .passedAtTheSecondRun(let failed), .foundAPass(let failed): "once: \(failed)"
    case .failed(let steps): steps
    }
  }
}

/// How old the sign of life of the other machine's schedule may be, or how long it may not be reached.
let silentAtMost: TimeInterval = 2 * 3600

/// What is known of the other machine's schedule between two reads of its sign of life.
struct Watched: Codable, Equatable {
  /// The first of the reads that failed, with none since that did not.
  var unreadSince: Date?
  var alerted = false
  /// An alert to the user that did not go, sent again at each read of the sign until it goes: that this file could not
  /// be read and was begun anew.
  var unsentAlert: String?

  /// Why the schedule is taken for stopped, from the sign just read, nil when it could not be; nil when it may be at
  /// work.
  mutating func whyStopped(sign: Date?, at now: Date) -> String? {
    if let sign {
      unreadSince = nil
      let age = now.timeIntervalSince(sign)
      return age > silentAtMost ? "its last sign is \(minutes(age)) min old" : nil
    }
    let since = unreadSince ?? now
    unreadSince = since
    let silent = now.timeIntervalSince(since)
    return silent > silentAtMost ? "its sign was not read for \(minutes(silent)) min" : nil
  }
}

/// What is known of a repository between two looks, kept in a file.
struct Known: Codable, Equatable {
  struct Ran: Codable, Equatable {
    var commit: String
    var end: RunEnd
  }
  struct Told: Codable, Equatable {
    var what: String
    var at: Date
  }
  struct Undelivered: Codable, Equatable {
    var text: String
    var since: Date
    /// The user was told of this failure: set only once an alert of it is delivered.
    var alerted = false
    /// Which failure it tells, the same for a reminder of it `toldAgainAfter` later; nil for a `fault`, which keeps its first
    /// message and mark while it stands, and in a file an older version wrote.
    var failure: String?

    /// A failure's message, in place of `waiting`, one nobody took yet: it has waited since that one's time. It is
    /// alerted as that one was where it tells the same failure again (a reminder), and not yet where it tells another,
    /// as the user was told of that failure and not of this one.
    init(_ text: String, of failure: String, replacing waiting: Undelivered?) {
      self.init(text: text, since: waiting?.since ?? Date())
      let failure = withoutKeys(failure)
      self.failure = failure
      alerted = waiting?.failure == failure && waiting?.alerted == true
    }

    /// A key in it is told by its kind, in the background's file too, where it waits.
    init(text: String, since: Date) {
      (self.text, self.since) = (withoutKeys(text), since)
    }
  }

  /// A message of which it is not known whether its session took it, and why.
  struct MaybeTaken: Codable, Equatable {
    var text: String
    var why: String
    /// The number of its last refusal by the program that alerts the user, one more than any that stood among the others
    /// then; nil where it was never refused, and in a file an older version wrote.
    var refusal: Int?
  }

  var tip = ""
  var tipSince = Date.distantPast
  /// When the first commit no full run has ended for was seen.
  var waitingSince: Date?
  var ran: Ran?
  var lastPassed: String?
  /// What was said last of a wait for main to be quiet, so that the looks of one wait say it once.
  var waitSaid: String?
  /// The commit that passed and has no note of it on origin yet.
  var owedNote: String?
  var reads: ReadsLook?
  var told: Told?
  /// A failure of the background's run, or of GitHub's.
  var undelivered: Undelivered?
  /// That GitHub's run has no end: a failure of its own, which stands beside one of GitHub's runs that ended before.
  var undeliveredNoEnd: Undelivered?
  /// What one-gate reads found, of its own: a later pass ends a failure and mends no reads.
  var undeliveredReads: Undelivered?
  /// Each message that is kept for the repository's session until it takes it.
  static var messages: [WritableKeyPath<Known, Undelivered?>] {
    [\.undelivered, \.undeliveredNoEnd, \.undeliveredReads]
  }
  /// The messages that are not sent again, as their session may have them, the oldest first: each stands until the user is
  /// told of it, whatever failure or pass comes after, which may take the place of one that waits to be sent. An older
  /// version's file holds none.
  private(set) var maybeTaken: [MaybeTaken]?
  /// How many of those are kept at the most: past them the oldest is dropped, as where the program that alerts the user has
  /// failed for weeks.
  static let maybeTakenAtMost = 20

  /// Those, as a look tries them: the ones never refused first, the oldest of them before the others, and then the refused,
  /// the one whose last refusal is the longest ago first. So those refused for what they hold, at each look anew, keep
  /// none from its turn, and `maybeTaken` stays in the order in which its bound drops them.
  var maybeTakenInTurn: [MaybeTaken] {
    let all = maybeTaken ?? []
    return all.filter { $0.refusal == nil }
      + all.filter { $0.refusal != nil }.sorted { $0.refusal ?? 0 < $1.refusal ?? 0 }
  }

  /// Puts one of them, which the program that alerts the user refused, behind the others.
  mutating func putBehindTheOthers(_ message: MaybeTaken) {
    guard let at = maybeTaken?.firstIndex(of: message) else { return }
    let last = maybeTaken?.compactMap(\.refusal).max() ?? 0
    maybeTaken?[at].refusal = last + 1
  }

  /// Keeps `message`, and answers the one that is dropped for it.
  mutating func keep(_ message: MaybeTaken) -> MaybeTaken? {
    maybeTaken = (maybeTaken ?? []) + [message]
    return maybeTaken.map(\.count) ?? 0 > Self.maybeTakenAtMost ? maybeTaken?.removeFirst() : nil
  }

  /// This, with `message` kept beside all the others, for the file to hold while it is under way.
  func keeping(_ message: MaybeTaken) -> Known {
    var kept = self
    kept.maybeTaken = (maybeTaken ?? []) + [message]
    return kept
  }

  /// Drops one of them, as the user is told of it.
  mutating func dropTheMaybeTaken(_ message: MaybeTaken) {
    guard let at = maybeTaken?.firstIndex(of: message) else { return }
    maybeTaken?.remove(at: at)
    if maybeTaken?.isEmpty == true { maybeTaken = nil }
  }

  /// What keeps the repository from being run at all.
  var fault: Undelivered?
  /// The newest commit GitHub's runs ended for.
  var endedOnCI: String?
  /// Since when main has moved on with no run of GitHub's ending.
  var unendedOnCI: Date?
  var toldOfNoEnd: Date?
  /// An alert to the user that did not go (its program failed, or a signal ended it), sent again at each look until it
  /// goes: that this file could not be read and was begun anew.
  var unsentAlert: String?

  mutating func see(_ commit: String, at now: Date) {
    if commit != tip {
      tip = commit
      tipSince = now
    }
    if ran?.commit == tip {
      waitingSince = nil
    } else if waitingSince == nil {
      waitingSince = now
    }
  }

  mutating func seeCI(_ ended: EndOfACommit?, tip: String, at now: Date) {
    let commit: String?
    switch ended {
    case .passed(let passed)?:
      commit = passed
      if endedOnCI != passed || lastPassed != passed {
        told = nil
        // a failure nobody was told of is over
        undelivered = nil
      }
      lastPassed = passed
      ran = Ran(commit: passed, end: .passed)
    case .failed(let failed)?:
      commit = failed
      ran = Ran(commit: failed, end: .failed(at: "GitHub's run"))
    case nil: commit = nil
    }
    if commit == tip {
      unendedOnCI = nil
      toldOfNoEnd = nil
      undeliveredNoEnd = nil
    } else if unendedOnCI == nil {
      unendedOnCI = now
      toldOfNoEnd = nil
    } else if let commit, commit != endedOnCI {
      // a run that ended shows that GitHub is at work, though main has moved on; no end seen at all shows nothing, as
      // main was pushed off the commit that had one, or it fell past the commits read
      unendedOnCI = now
      toldOfNoEnd = nil
      undeliveredNoEnd = nil
    }
    endedOnCI = commit ?? endedOnCI
    waitingSince = nil
  }

  /// Main has no workflow of GitHub's now: no run of GitHub's is waited for, and a message nobody took that its run has
  /// no end is over.
  mutating func seeNoCI() {
    unendedOnCI = nil
    toldOfNoEnd = nil
    undeliveredNoEnd = nil
  }

  /// The same failure is told once in `toldAgainAfter`.
  mutating func isToTell(failureOnCI what: String, at now: Date) -> Bool {
    if let told, told.what == what, now.timeIntervalSince(told.at) < toldAgainAfter { return false }
    told = Told(what: what, at: now)
    return true
  }

  mutating func isToTellOfNoEnd(at now: Date) -> Bool {
    guard let unendedOnCI, now.timeIntervalSince(unendedOnCI) >= longestWaitForCI else {
      return false
    }
    if let toldOfNoEnd, now.timeIntervalSince(toldOfNoEnd) < toldAgainAfter { return false }
    toldOfNoEnd = now
    return true
  }

  /// The failure to be told, as `RunEnd.failure` names it: nil for a pass, and for the same failure twice in `toldAgainAfter`.
  mutating func note(_ end: RunEnd, of commit: String, at now: Date) -> String? {
    ran = Ran(commit: commit, end: end)
    waitingSince = nil
    if end == .passed {
      lastPassed = commit
      told = nil
      // a failure nobody was told of is over
      undelivered = nil
    }
    guard let what = end.failure else { return nil }
    if let told, told.what == what, now.timeIntervalSince(told.at) < toldAgainAfter { return nil }
    told = Told(what: what, at: now)
    return what
  }
}

/// Whether the steps' reads of main's tip are to be held against what they open, by the rule of `readsAreDue(after:)`.
func readsAreDue(for known: Known, gate: String, at now: Date) -> Bool {
  guard let ran = known.ran, ran.commit == known.tip, ran.end == .passed else { return false }
  return readsAreDue(after: known.reads, gate: gate, at: now)
}

enum Decision: Equatable {
  case run(why: String, givesWay: Bool)
  /// Main is to be quiet first: `what` is the same at each look until main moves or the run begins.
  case wait(what: String)
  case leave(why: String)
}

/// `busy` says why the machine is not to be given a run now, nil when it may.
func decision(for known: Known, busy: String?, at now: Date) -> Decision {
  let commit = known.tip.prefix(12)
  guard let waitingSince = known.waitingSince else {
    let ended =
      switch known.ran?.end {
      case .passed?: "passed"
      case .notForThisSystem?: "its gate does not run on this system"
      case .passedAtTheSecondRun(let failed)?: "passed at the second run (\(failed))"
      case .foundAPass(let failed)?: "a pass was recorded once it had failed (\(failed))"
      case .failed(let steps)?: steps
      case nil: "never ran"
      }
    return .leave(why: "\(commit) was run already: \(ended)")
  }
  let waited = now.timeIntervalSince(waitingSince)
  if waited >= longestWait {
    return .run(
      why: "\(commit) is run now, as main has waited \(minutes(waited)) min", givesWay: false)
  }
  let still = now.timeIntervalSince(known.tipSince)
  if still < quiet {
    let until = known.tipSince.addingTimeInterval(quiet).formatted(.iso8601)
    let latest = waitingSince.addingTimeInterval(longestWait).formatted(.iso8601)
    return .wait(
      what:
        "\(commit) waits until \(until), as main is to have no new commit for \(inWords(quiet)) before its full "
        + "run; it is run by \(latest) though main still moves")
  }
  if let busy { return .leave(why: "\(commit) waits: \(busy)") }
  return .run(
    why: "\(commit) is run now, as main has been quiet \(minutes(still)) min", givesWay: true)
}

private func minutes(_ seconds: TimeInterval) -> Int { Int(seconds / 60) }

/// Why the machine is busy: an agent's gate is under way, twice as much waits for its cores as they take, or it has not
/// the memory a run begins with, which the gate would wait for itself.
func whyBusy(gatesRunning: Int, load: Double, cores: Int, freeMemory: Int) -> String? {
  if gatesRunning > 0 {
    return "a gate runs on this machine already, as one-gate running lists: \(gatesRunning)"
  }
  if load > Double(2 * cores) {
    return "the machine's load is \(Int(load)), over twice its \(cores) cores"
  }
  if freeMemory < memoryForARun {
    return
      "\(gigabytes(freeMemory)) of memory is free, under the \(gigabytes(memoryForARun)) a run begins with"
  }
  return nil
}

/// How much of a message an alert to the user holds: Telegram refuses a text of over 4096 characters, and an alert
/// refused for its length would be refused at each look.
let charactersOfAnAlert = 3500

/// What the user is told of a message that a session may have taken and may not.
func textOfNotKnown(_ message: String, of name: String, _ why: String) -> String {
  """
  \(name) 的背景 gate 有事要修，但不知道它的 session 有沒有收到通知，所以不會再送一次。請先看那個 session 是不是已經在處理，還沒有的話再把通知轉給它。
  送通知的程式說：\(why)
  通知內容：
  \(message)
  """
}

/// The start of an alert's text, where a message names what failed and the files that hold the output, and that the
/// rest is left out.
func alertText(_ text: String) -> String {
  let (start, leavesOut) = cutWithoutKeys(text, to: .firstCharacters(charactersOfAnAlert))
  return leavesOut ? "\(start)\n（後面太長，已省略）" : start
}

/// The last line the gate printed of its own, `gate: ` and why it ended, which holds no time where it is a refusal of
/// a gate that ended by itself; where it printed none, as one that did not start, the last line printed.
func lastLineOfTheGate(_ log: String) -> String {
  if let own = log.split(whereSeparator: \.isNewline).last(where: { $0.hasPrefix("gate: ") }) {
    return String(own)
  }
  let last = cutWithoutKeys(log, to: .lastLines(1)).text
  return last.isEmpty ? "nothing printed" : "no line of the gate's own, its last line: \(last)"
}
