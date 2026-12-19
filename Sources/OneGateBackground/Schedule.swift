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

/// How long the reads of a gate that did not change are taken to be whole: a test may come to open another file.
let readsHoldFor: TimeInterval = 7 * 24 * 3600
/// How long until reads that could not be judged are tried, and told of, once more.
let readsTriedAgainAfter: TimeInterval = 24 * 3600

/// How long a commit may be without an end of GitHub's run: a schedule of once a day, which GitHub may begin late, its
/// machines' queue and the run.
let longestWaitForCI: TimeInterval = 30 * 3600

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

/// What GitHub's runs of a commit came to, by the notes on it.
enum EndOnCI: Equatable {
  case passed(String)
  case failed(String)
}

/// The end of the newest of the commits that has one, the newest given first. A pass noted after a failure, as of a run
/// begun again, stands over it.
func newestEnd(
  of commits: [String], passed: (String) -> Bool, failed: (String) -> Bool
) -> EndOnCI? {
  for commit in commits {
    if passed(commit) { return .passed(commit) }
    if failed(commit) { return .failed(commit) }
  }
  return nil
}

/// The steps the gate's last lines name, or where it came to none, the last line printed, so that two failures of no
/// step are not taken for one.
func whatFailedOnCI(_ note: String) -> String {
  let lines = note.split(separator: "\n").map(String.init)
  let ends = lines.filter { $0.hasPrefix("gate: failed at ") || $0.hasPrefix("gate: stopped at ") }
    .map { String($0.dropFirst("gate: ".count)) }
  if ends.isEmpty { return "no step it names, its last line: \(lines.last ?? "none")" }
  return Set(ends).sorted().joined(separator: "; ")
}

extension RunEnd {
  /// Which failure it is, the same for the same steps on a later commit; nil for an end that is none.
  var failure: String? {
    switch self {
    case .passed, .notForThisSystem: nil
    case .passedAtTheSecondRun(let failed): "once: \(failed)"
    case .failed(let steps): steps
    }
  }
}

enum RunEnd: Codable, Equatable {
  case passed
  /// The gate says that it runs on other systems alone.
  case notForThisSystem
  /// The steps that failed passed when they ran once more.
  case passedAtTheSecondRun(failed: String)
  case failed(at: String)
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
  /// The last run of gate reads that came to its end.
  struct Reads: Codable, Equatable {
    /// The tree of Gate/, where the steps declare them.
    var gate: String
    var at: Date
    /// False where the run ended before it held every step.
    var judged: Bool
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
      self.failure = failure
      alerted = waiting?.failure == failure && waiting?.alerted == true
    }

    init(text: String, since: Date) {
      (self.text, self.since) = (text, since)
    }
  }

  var tip = ""
  var tipSince = Date.distantPast
  /// When the first commit no full run has ended for was seen.
  var waitingSince: Date?
  var ran: Ran?
  var lastPassed: String?
  /// The commit that passed and has no note of it on origin yet.
  var owedNote: String?
  var reads: Reads?
  var told: Told?
  /// A failure of the background's run, or of GitHub's.
  var undelivered: Undelivered?
  /// That GitHub's run has no end: a failure of its own, which stands beside one of GitHub's runs that ended before.
  var undeliveredNoEnd: Undelivered?
  /// What gate reads found, of its own: a later pass ends a failure and mends no reads.
  var undeliveredReads: Undelivered?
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

  mutating func seeCI(_ ended: EndOnCI?, tip: String, at now: Date) {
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

/// Whether the steps' reads are to be held against what they open: of a commit that passed, where the gate changed
/// since they were, or `readsHoldFor` went by. Beside the pass and never in it, as a program may end otherwise when traced.
func readsAreDue(for known: Known, gate: String, at now: Date) -> Bool {
  guard let ran = known.ran, ran.commit == known.tip, ran.end == .passed else { return false }
  guard let reads = known.reads, reads.gate == gate else { return true }
  return now.timeIntervalSince(reads.at) >= (reads.judged ? readsHoldFor : readsTriedAgainAfter)
}

enum Decision: Equatable {
  case run(why: String, givesWay: Bool)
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
    return .leave(
      why: "\(commit) came \(minutes(still)) min ago, and main is to be quiet \(inWords(quiet))")
  }
  if let busy { return .leave(why: "\(commit) waits: \(busy)") }
  return .run(
    why: "\(commit) is run now, as main has been quiet \(minutes(still)) min", givesWay: true)
}

private func minutes(_ seconds: TimeInterval) -> Int { Int(seconds / 60) }

/// Why the machine is busy: an agent's gate is under way, twice as much waits for its cores as they take, or it has not
/// the memory a run begins with, which the gate would wait for itself.
func whyBusy(gatesRunning: Int, load: Double, cores: Int, freeMemory: Int) -> String? {
  if gatesRunning > 0 { return "\(gatesRunning) other gate test runs are under way" }
  if load > Double(2 * cores) {
    return "the machine's load is \(Int(load)), over twice its \(cores) cores"
  }
  if freeMemory < memoryForARun {
    return
      "\(gigabytes(freeMemory)) of memory is free, under the \(gigabytes(memoryForARun)) a run begins with"
  }
  return nil
}

/// Where the gate's last line says it ended: `failed at server/unit site/screens`, `stopped at server/build`; nil where
/// it names no step.
func stepsNamed(inEndOf log: String) -> String? {
  let lines = log.split(separator: "\n")
  // the gate's own lines alone, at their start: a step's output may quote one
  for line in lines.reversed()
  where line.hasPrefix("gate: failed at ") || line.hasPrefix("gate: stopped at ") {
    return String(line.dropFirst("gate: ".count))
  }
  return nil
}

/// What a run is said to have failed at where its last lines name no step: refused before any, or after the last.
let noStepNamed = "no step it names"

/// Which failure a run's end is, as it is compared with a later commit's: the steps it names, else the last line
/// printed, which need not be the cause (a message tells that by `endOfOutput`): the lines before it may name a file of
/// that run alone.
func failureKey(inEndOf log: String) -> String {
  stepsNamed(inEndOf: log)
    ?? "\(noStepNamed), its last line: \(log.split(separator: "\n").last ?? "none")"
}

/// How much of the end of a run's output a message holds.
let charactersOfOutputTold = 6000

/// The end of what a run printed, `charactersOfOutputTold` at most, from a line's start where one is among them; what is
/// before it is said to be left out.
func endOfOutput(_ log: String) -> String {
  let whole = log.trimmingCharacters(in: .newlines)
  if whole.isEmpty { return "nothing" }
  let end = whole.suffix(charactersOfOutputTold)
  if end.startIndex == whole.startIndex { return whole }
  let lines = end.firstIndex(of: "\n").map { end[end.index(after: $0)...] } ?? end
  return "(what it printed before this is left out)\n\(lines)"
}

/// How much of a message an alert to the user holds: Telegram refuses a text of over 4096 characters, and an alert
/// refused for its length would be refused at each look.
let charactersOfAnAlert = 3500

/// The start of an alert's text, where a message names what failed and the files that hold the output, and that the
/// rest is left out.
func alertText(_ text: String) -> String {
  text.utf16.count <= charactersOfAnAlert
    ? text
    : String(decoding: text.utf16.prefix(charactersOfAnAlert), as: UTF16.self) + "\n（後面太長，已省略）"
}

/// The last line the gate printed of its own, `gate: ` and why it ended, which holds no time where it is a refusal of
/// a gate that ended by itself; where it printed none, as a gate that did not build, the last line printed.
func lastLineOfTheGate(_ log: String) -> String {
  let lines = log.split(whereSeparator: \.isNewline)
  return String(
    lines.last { $0.hasPrefix("gate: ") }
      ?? lines.last.map { "no line of the gate's own, its last line: \($0)" } ?? "nothing printed")
}

/// The OneGate a repository's gate pins, from its Package.resolved.
func oneGatePinned(in resolved: String) -> String? {
  struct Resolved: Decodable {
    struct Pin: Decodable {
      struct State: Decodable { let version: String? }
      let identity: String
      let state: State
    }
    let pins: [Pin]
  }
  let read = try? JSONDecoder().decode(Resolved.self, from: Data(resolved.utf8))
  return read?.pins.first { $0.identity == "onegate" }?.state.version
}

func isOlder(_ version: String, than other: String) -> Bool {
  version.compare(other, options: .numeric) == .orderedAscending
}
