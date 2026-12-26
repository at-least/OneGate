import Foundation

/// Where a look (`one-gate due`) puts origin's main in a clone, a ref of its own, as origin/main is the agents' to move:
/// what it holds is origin's though origin/main lags.
let mainOfALook = "refs/one-gate/due"
/// Where it puts origin's notes, in place of `refs/notes/gate`, with which they begin there: the clone's own are its
/// commands' to fetch and prune.
private let notesOfALook = "refs/notes/one-gate-due"

/// How many of main's commits a look reads the notes of GitHub's runs on, the newest first: back to the last that passed,
/// so that a failure main left behind before the look is met too.
private let mainsCommitsRead = 200

/// How long the reads of a gate that did not change are taken to be whole: a test may come to open another file.
let readsHoldFor: TimeInterval = 7 * 24 * 3600
/// How long until reads that could not be judged are tried, and told of, once more.
let readsTriedAgainAfter: TimeInterval = 24 * 3600

/// How long a commit may be without an end of GitHub's run: a schedule of once a day, which GitHub may begin late, its
/// machines' queue and the run.
let longestWaitForCI: TimeInterval = 30 * 3600

/// Fetches origin's main into the clone and answers its commit; with no refmap, which would move origin/main too.
func fetchedMain(in clone: String) throws -> String {
  _ = try answer(
    git([
      "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--refmap=", "origin",
      "+refs/heads/main:\(mainOfALook)",
    ]), in: clone, stoppingAfter: networkBound)
  return try answer(git(["rev-parse", mainOfALook]), in: clone)
}

/// What origin's notes say of main's commits, as a look fetched them into `clone`.
struct MainsNotes {
  let clone: String
  /// The commits a ref asked for has a note on, where those are no more than `commitsAtOnce`: one list of it holds for the
  /// whole look.
  private var listed: [String: Set<String>] = [:]

  init(
    fetchedInto clone: String
  ) throws {
    self.clone = clone
    _ = try answer(
      git([
        "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--refmap=", "--prune", "origin",
        "+refs/notes/gate*:\(notesOfALook)*",
      ]), in: clone, stoppingAfter: networkBound)
  }

  /// Where the fetch put origin's `ref`.
  private func fetched(_ ref: String) -> String {
    notesOfALook + ref.dropFirst("refs/notes/gate".count)
  }

  /// The commits origin's `ref` has a note on, those of `commits` among them at the least, none where origin has no such
  /// ref yet; and how many notes the ref has. Of a ref with more than `commitsAtOnce` git lists them all at each call, and
  /// those on `commits` alone are kept.
  private mutating func noted(
    _ commits: [String], in ref: String
  ) throws -> (commits: Set<String>, ofNotes: Int) {
    if let known = listed[ref] { return (known, known.count) }
    let asked = Set(commits)
    var noted: Set<String> = []
    var all: Set<String> = []
    var notes = 0
    try eachLine(printedBy: git(["notes", "--ref=\(fetched(ref))", "list"]), in: clone) { line in
      // <the note's contents> <the commit>
      guard let space = line.utf8.lastIndex(of: UInt8(ascii: " ")) else { return false }
      let commit = String(line[line.utf8.index(after: space)...])
      notes += 1
      if notes <= commitsAtOnce { all.insert(commit) }
      if asked.contains(commit) { noted.insert(commit) }
      return false
    }
    if notes > commitsAtOnce { return (noted, notes) }
    listed[ref] = all
    return (all, notes)
  }

  /// Nil where the commit has none.
  mutating func note(of commit: String, in ref: String) throws -> String? {
    try noted([commit], in: ref).commits.contains(commit)
      ? contents(ofTheNoteOn: commit, in: ref) : nil
  }

  /// Of a note that git lists.
  private func contents(ofTheNoteOn commit: String, in ref: String) throws -> String {
    try answer(git(["notes", "--ref=\(fetched(ref))", "show", commit]), in: clone)
  }

  /// The failure noted on a commit of `noted`, by GitHub's run or a machine of one's own.
  private func failure(of commit: String, noted: Set<String>) throws -> FailureNote? {
    noted.contains(commit)
      ? FailureNote(try contents(ofTheNoteOn: commit, in: failuresRef)) : nil
  }

  /// The newest commit of main with a pass noted on `system`, GitHub's or a machine's of one's own; nil where none has.
  mutating func newestPassed(on system: GateSystem, tip: String) throws -> String? {
    var newest: String?
    try walkMain(from: tip, in: clone) { commits in
      let passes = try noted(commits, in: noteRef(of: system)).commits
      newest = commits.first(where: passes.contains)
      return newest != nil
    }
    return newest
  }

  /// What the runs of `system`, which GitHub does not run, came to on main's commits.
  mutating func onOwnMachines(running system: GateSystem, tip: String) throws -> OnOwnMachines {
    var ends = OnOwnMachines()
    var newest: EndOfACommit?
    try walkMain(from: tip, in: clone) { commits in
      let passes = try noted(commits, in: noteRef(of: system)).commits
      // once a page had the newest end, nothing more is asked of those after it than which commit passed last
      if newest == nil {
        let failures = try noted(commits, in: failuresRef).commits
        newest = try newestEnd(of: commits, passed: passes.contains) { commit in
          let note = try failure(of: commit, noted: failures)
          ends.failed = note?.whatFailed(on: system).map {
            OnOwnMachines.Failure(
              commit: commit, what: $0, isOfGitHub: note?.isOfGitHub(on: system) == true)
          }
          return ends.failed != nil
        }
        // a run that decided nothing is no end, so one before the newest end is over, and one after it ends no failure
        let undecided = try noted(commits, in: undecidedRef(of: system)).commits
        for commit in commits.prefix(while: { $0 != newest?.commit })
        where ends.leftUndecided == nil && undecided.contains(commit) {
          let runs = undecidedEnds(
            in: try contents(ofTheNoteOn: commit, in: undecidedRef(of: system)))
          if runs.count >= undecidedAtMost, let last = runs.last {
            ends.leftUndecided = (commit, runs.count, last)
          }
        }
      }
      ends.lastPassed = commits.first(where: passes.contains)
      return ends.lastPassed != nil
    }
    return ends
  }

  /// When the note `ref` has on `commit` came to be as it is, by the commits of the notes' ref, as a pass's note holds no
  /// time. No contents are read, so a clone that holds none asks origin for nothing.
  func timeOfTheNote(of commit: String, in ref: String) throws -> Date {
    // git keeps a note at its commit's id, and puts a folder of two characters more before the rest of it as the notes
    // grow many
    let paths = (0..<commit.count / 2).map { folders in
      (0..<folders).map { commit.dropFirst($0 * 2).prefix(2) + "/" }.joined()
        + commit.dropFirst(folders * 2)
    }
    let mark = "noted "
    let log = try answer(
      git(
        ["log", "--format=\(mark)%ct", "--raw", "--no-abbrev", "--no-renames", fetched(ref), "--"]
          + paths), in: clone)
    for change in log.components(separatedBy: mark).dropFirst() {
      let lines = change.split(separator: "\n")
      // :<mode before> <mode after> <contents before> <contents after> <letter>\t<path>
      let files = lines.dropFirst().map { $0.split(separator: " ") }
      // the commit that spread the names over folders took the note from one path to another, and is not when it was added
      if files.count == 2, files.allSatisfy({ $0.count == 5 }),
        Set(files.map { $0[2] }) == Set(files.map { $0[3] })
      {
        continue
      }
      guard let time = lines.first.flatMap({ TimeInterval($0) }) else { break }
      return Date(timeIntervalSince1970: time)
    }
    throw Refused(
      "git lists a note on \(commit) in \(fetched(ref)) and git log of that ref names no commit that added it, so when it was "
        + "noted is not known: look at git log --raw \(fetched(ref)) in \(clone)")
  }

  /// What GitHub's runs of `systems` came to on main's last commits.
  mutating func onGitHub(running systems: [GateSystem], tip: String) throws -> OnGitHub {
    // by the first parent alone, as a branch's commits that were never main's tip would count as waiting for GitHub
    let commits = try answer(
      git(["rev-list", "--first-parent", "-n", "\(mainsCommitsRead)", tip]), in: clone
    ).split(separator: "\n").map(String.init)
    let passes = try systems.map { try noted(commits, in: noteRef(of: $0)).commits }
    let failures = try noted(commits, in: failuresRef).commits
    func passed(_ commit: String) -> Bool {
      !passes.isEmpty && passes.allSatisfy { $0.contains(commit) }
    }
    // the newest end's alone is read, and before it those a machine of one's own left, which are no end of GitHub's
    var noteOfTheEnd: String?
    let ended = try newestEnd(of: commits, passed: passed) { commit in
      noteOfTheEnd = try failure(of: commit, noted: failures)?.ofGitHub
      return noteOfTheEnd != nil
    }
    return OnGitHub(
      commits: commits, ended: ended, noteOfTheEnd: noteOfTheEnd)
  }

  /// The last look of `one-gate reads --note` at main's commits, nil where none is noted. However many came after it, as
  /// the newest commit that passed, which it was at, may lie as far back. The last by its time, which need not be on the
  /// newest commit, so the walk ends once each commit with a look was met.
  mutating func lastLookAtTheReads(before tip: String) throws -> ReadsLook? {
    var last: ReadsLook?
    var met = 0
    try walkMain(from: tip, in: clone) { commits in
      let (looked, ofNotes) = try noted(commits, in: readsRef)
      let toRead = commits.filter(looked.contains)
      met += toRead.count
      for from in stride(from: 0, to: toRead.count, by: looksReadAtOnce) {
        let these = toRead[from..<min(from + looksReadAtOnce, toRead.count)]
        let notes = try answer(
          git(["log", "--no-walk", "--format=%N", "--notes=\(fetched(readsRef))"] + these),
          in: clone)
        last = (ReadsLook.read(notes) + (last.map { [$0] } ?? [])).max { $0.at < $1.at }
      }
      return met == ofNotes
    }
    return last
  }
}

/// Gives `isAnswered` the commits of `clone`'s main, the newest first, `commitsAtOnce` at a time, until it answers true,
/// which it does as a rule at the first; none is too far back, as a busy main has hundreds of commits a day. By every
/// parent, as main's tip from before is the second one of a merge main was fast-forwarded to; each tip of main descends
/// from the one before, and this order gives a commit before those it descends from whatever their clocks said.
///
/// Git reads the whole history before it names the first commit in this order, but where the clone has a commit-graph,
/// so it is asked once: each page asked of it by itself (`--skip`) would cost that again.
private func walkMain(
  from tip: String, in clone: String, _ isAnswered: (_ commits: [String]) throws -> Bool
) throws {
  var commits: [String] = []
  var isOver = false
  try eachLine(printedBy: git(["rev-list", "--date-order", tip]), in: clone) { commit in
    commits.append(commit)
    guard commits.count == commitsAtOnce else { return false }
    isOver = try isAnswered(commits)
    commits.removeAll(keepingCapacity: true)
    return isOver
  }
  if !isOver, !commits.isEmpty { _ = try isAnswered(commits) }
}

/// How many of main's commits are in memory at once, and how many of each ref's notes: past them the walk goes on over the
/// commits, and a ref with more notes is listed anew for each of those pages. So many that a look is answered by the first
/// page as a rule.
private let commitsAtOnce = 10_000

/// How many commits' looks at the reads are read by one git, and in memory at once: past them the latest is kept alone.
private let looksReadAtOnce = 100

/// What GitHub's runs came to on main's last commits.
struct OnGitHub {
  /// The newest first.
  let commits: [String]
  let ended: EndOfACommit?
  /// What GitHub's run noted on the commit, where `ended` is a failure.
  fileprivate let noteOfTheEnd: String?

  /// What GitHub's run noted on the commit `ended` says failed.
  func noteOfTheFailure(_ commit: String) -> String {
    guard ended == .failed(commit), let noteOfTheEnd else {
      fatalError("onGitHub(running:tip:) took \(commit) for no failure, or for one with no note")
    }
    return noteOfTheEnd
  }
}

/// What the runs of one system that GitHub does not run came to on main's commits.
struct OnOwnMachines {
  struct Failure {
    let commit: String
    /// What its note says failed.
    let what: String
    /// Noted by a run of GitHub's, from before main's workflow left the system out.
    let isOfGitHub: Bool
  }

  /// The newest commit with an end on the system, where that is a failure.
  var failed: Failure?
  /// The newest commit after the newest end that `undecidedAtMost` runs decided nothing of: how many did, and what the
  /// note says of the last.
  var leftUndecided: (commit: String, runs: Int, last: String)?
  var lastPassed: String?
}

/// What the whole gate's runs of a commit came to, GitHub's or those of a machine of one's own, by the notes on it.
enum EndOfACommit: Equatable {
  case passed(String)
  case failed(String)

  var commit: String {
    switch self {
    case .passed(let commit), .failed(let commit): commit
    }
  }
}

/// The end of the newest of the commits that has one, the newest given first. A pass noted after a failure, as of a run
/// begun again, stands over it. Of commits that come a page at a time it is asked of each page until one has an end.
func newestEnd(
  of commits: [String], passed: (String) -> Bool, failed: (String) throws -> Bool
) rethrows -> EndOfACommit? {
  for commit in commits {
    if passed(commit) { return .passed(commit) }
    if try failed(commit) { return .failed(commit) }
  }
  return nil
}

/// The last run of one-gate reads that came to its end, as `one-gate reads --note` notes it.
struct ReadsLook: Codable, Equatable {
  /// Git's id of `one-gate.json`, where the steps declare them.
  var gate: String
  var at: Date
  /// False where the run ended before it held every step.
  var judged: Bool

  func line() throws -> String {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    return String(decoding: try encoder.encode(self), as: UTF8.self)
  }

  /// Those of notes' lines; one that a later OneGate wrote in another shape is left out.
  static func read(_ notes: String) -> [ReadsLook] {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return notes.split(separator: "\n").compactMap {
      try? decoder.decode(ReadsLook.self, from: Data($0.utf8))
    }
  }
}

/// Where `one-gate reads --note` notes its look on the commit it was at: a line for each, as `ReadsLook` has it.
let readsRef = "refs/notes/gate-reads"

/// Whether the steps' reads of a commit that passed are to be held against what they open: where the gate changed since
/// the last look, or `readsHoldFor` went by. Beside the pass and never in it, as a program may end otherwise when
/// traced.
func readsAreDue(after last: ReadsLook?, gate: String, at now: Date) -> Bool {
  guard let last, last.gate == gate else { return true }
  return now.timeIntervalSince(last.at) >= (last.judged ? readsHoldFor : readsTriedAgainAfter)
}
