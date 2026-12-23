package import Foundation

/// Where a look puts what it fetches of origin: refs of its own, as origin/main is the agents' to move and the clone's
/// notes are its commands' to fetch and prune, and apart for each program, as git refuses one of two fetches that move
/// one ref at a time.
package struct RefsOfALook: Sendable {
  let main: String
  /// In place of `refs/notes/gate`, with which origin's notes begin.
  let notes: String

  package static let ofTestMain = RefsOfALook(
    main: backgroundsMain, notes: "refs/notes/one-gate-ci")
  package static let ofDue = RefsOfALook(
    main: "refs/one-gate/due", notes: "refs/notes/one-gate-due")
}

/// How many of main's commits a look reads the notes of GitHub's runs on, the newest first: back to the last that passed,
/// so that a failure main left behind before the look is met too.
private let mainsCommitsRead = 200

/// How long the reads of a gate that did not change are taken to be whole: a test may come to open another file.
package let readsHoldFor: TimeInterval = 7 * 24 * 3600
/// How long until reads that could not be judged are tried, and told of, once more.
package let readsTriedAgainAfter: TimeInterval = 24 * 3600

/// How long a commit may be without an end of GitHub's run: a schedule of once a day, which GitHub may begin late, its
/// machines' queue and the run.
package let longestWaitForCI: TimeInterval = 30 * 3600

/// Fetches origin's main into the clone and answers its commit; with no refmap, which would move origin/main too.
package func fetchedMain(in clone: String, to refs: RefsOfALook) throws -> String {
  _ = try answer(
    git([
      "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--refmap=", "origin",
      "+refs/heads/main:\(refs.main)",
    ]), in: clone, stoppingAfter: networkBound)
  return try answer(git(["rev-parse", refs.main]), in: clone)
}

/// What origin's notes say of main's commits, as a look fetched them into `clone`.
package struct MainsNotes {
  let clone: String
  private let refs: RefsOfALook
  private let refused: (Refused) throws -> Void
  /// The commits each ref asked for has a note on: one list of a ref holds for the whole look.
  private var listed: [String: Set<String>] = [:]

  /// `refused` is told where git does not list the notes of a ref, or does not give one it lists, and may throw it: a
  /// look that goes on takes the ref for one with no notes, and a note for one that cannot be read.
  package init(
    fetchedInto clone: String, to refs: RefsOfALook, refused: @escaping (Refused) throws -> Void
  ) throws {
    self.clone = clone
    self.refs = refs
    self.refused = refused
    _ = try answer(
      git([
        "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--refmap=", "--prune", "origin",
        "+refs/notes/gate*:\(refs.notes)*",
      ]), in: clone, stoppingAfter: networkBound)
  }

  /// Where the fetch put origin's `ref`.
  private func fetched(_ ref: String) -> String {
    refs.notes + ref.dropFirst("refs/notes/gate".count)
  }

  /// The commits origin's `ref` has a note on; none where origin has no such ref yet.
  mutating func noted(in ref: String) throws -> Set<String> {
    if let known = listed[ref] { return known }
    let list =
      try answerWhereItPasses(
        git(["notes", "--ref=\(fetched(ref))", "list"]), in: clone, refused: refused) ?? ""
    let commits = Set(
      list.split(separator: "\n").compactMap { $0.split(separator: " ").last.map(String.init) })
    listed[ref] = commits
    return commits
  }

  /// Nil where the commit has none; one that cannot be read, as where a clone that holds no blobs cannot fetch it, says
  /// neither, and reads as `noteNotRead` where `refused` lets the look go on.
  mutating func note(of commit: String, in ref: String) throws -> String? {
    guard try noted(in: ref).contains(commit) else { return nil }
    return try answerWhereItPasses(
      git(["notes", "--ref=\(fetched(ref))", "show", commit]), in: clone, refused: refused)
      ?? noteNotRead
  }

  /// The failure noted on a commit, by GitHub's run or a machine of one's own.
  mutating func failure(of commit: String) throws -> FailureNote? {
    try note(of: commit, in: failuresRef).map(FailureNote.init)
  }

  /// Every commit of main, the newest first: by every parent, as main's tip from before is the second one of a merge main
  /// was fast-forwarded to; each tip of main descends from the one before, and this order gives a commit before those it
  /// descends from whatever their clocks said.
  private func commits(ofMainAt tip: String) throws -> [String] {
    try answer(git(["rev-list", "--date-order", tip]), in: clone)
      .split(separator: "\n").map(String.init)
  }

  /// The newest commit of main with a pass noted on `system`, GitHub's or a machine's of one's own; nil where none has.
  mutating func newestPassed(on system: GateSystem, tip: String) throws -> String? {
    let passes = try noted(in: noteRef(of: system))
    return try commits(ofMainAt: tip).first(where: passes.contains)
  }

  /// What the runs of `system`, which GitHub does not run, came to on main's commits.
  mutating func onOwnMachines(running system: GateSystem, tip: String) throws -> OnOwnMachines {
    let passes = try noted(in: noteRef(of: system))
    let commits = try commits(ofMainAt: tip)
    var failure: OnOwnMachines.Failure?
    let ended = try newestEnd(of: commits, passed: passes.contains) { commit in
      let note = try self.failure(of: commit)
      failure = note?.whatFailed(on: system).map {
        OnOwnMachines.Failure(
          commit: commit, what: $0, isOfGitHub: note?.isOfGitHub(on: system) == true)
      }
      return failure != nil
    }
    var ends = OnOwnMachines(failed: failure, lastPassed: commits.first(where: passes.contains))
    // a run that decided nothing is no end, so one before the newest end is over, and one after it ends no failure
    for commit in commits.prefix(while: { $0 != ended?.commit }) {
      let undecided = undecidedEnds(in: try note(of: commit, in: undecidedRef(of: system)))
      if undecided.count >= undecidedAtMost, let last = undecided.last {
        ends.leftUndecided = (commit, undecided.count, last)
        break
      }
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
  package mutating func onGitHub(running systems: [GateSystem], tip: String) throws -> OnGitHub {
    let passes = try systems.map { try noted(in: noteRef(of: $0)) }
    // by the first parent alone, as a branch's commits that were never main's tip would count as waiting for GitHub
    let commits = try answer(
      git(["rev-list", "--first-parent", "-n", "\(mainsCommitsRead)", tip]), in: clone
    ).split(separator: "\n").map(String.init)
    func passed(_ commit: String) -> Bool {
      !passes.isEmpty && passes.allSatisfy { $0.contains(commit) }
    }
    // the newest end's alone is read, and before it those a machine of one's own left, which are no end of GitHub's
    var noteOfTheEnd: String?
    let ended = try newestEnd(of: commits, passed: passed) { commit in
      noteOfTheEnd = try failure(of: commit)?.ofGitHub
      return noteOfTheEnd != nil
    }
    return OnGitHub(
      commits: commits, ended: ended, lastPassed: commits.first(where: passed),
      noteOfTheEnd: noteOfTheEnd)
  }

  /// The last look of `one-gate reads --note` at main's commits, nil where none is noted. However many came after it, as
  /// the newest commit that passed, which it was at, may lie as far back.
  mutating func lastLookAtTheReads(before tip: String) throws -> ReadsLook? {
    let looked = try noted(in: readsRef)
    let commits = try commits(ofMainAt: tip).filter(looked.contains)
    // git log given no commit would read HEAD's
    if commits.isEmpty { return nil }
    let notes = try answer(
      git(["log", "--no-walk", "--format=%N", "--notes=\(fetched(readsRef))"] + commits), in: clone)
    return ReadsLook.read(notes).max { $0.at < $1.at }
  }
}

/// What GitHub's runs came to on main's last commits.
package struct OnGitHub {
  /// The newest first.
  let commits: [String]
  package let ended: EndOfACommit?
  package let lastPassed: String?
  /// What GitHub's run noted on the commit, where `ended` is a failure.
  fileprivate let noteOfTheEnd: String?

  /// What GitHub's run noted on the commit `ended` says failed.
  package func noteOfTheFailure(_ commit: String) -> String {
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
  let failed: Failure?
  /// The newest commit after the newest end that `undecidedAtMost` runs decided nothing of: how many did, and what the
  /// note says of the last.
  var leftUndecided: (commit: String, runs: Int, last: String)?
  let lastPassed: String?
}

/// What a note that git lists and does not give is told as.
let noteNotRead = "its note cannot be read"

/// What the whole gate's runs of a commit came to, GitHub's or those of a machine of one's own, by the notes on it.
package enum EndOfACommit: Equatable {
  case passed(String)
  case failed(String)

  var commit: String {
    switch self {
    case .passed(let commit), .failed(let commit): commit
    }
  }
}

/// The end of the newest of the commits that has one, the newest given first. A pass noted after a failure, as of a run
/// begun again, stands over it.
package func newestEnd(
  of commits: [String], passed: (String) -> Bool, failed: (String) throws -> Bool
) rethrows -> EndOfACommit? {
  for commit in commits {
    if passed(commit) { return .passed(commit) }
    if try failed(commit) { return .failed(commit) }
  }
  return nil
}

/// The last run of one-gate reads that came to its end, as `one-gate test-main` keeps it and `one-gate reads --note` notes
/// it.
package struct ReadsLook: Codable, Equatable {
  /// Git's id of `one-gate.json`, where the steps declare them.
  package var gate: String
  package var at: Date
  /// False where the run ended before it held every step.
  package var judged: Bool

  package init(gate: String, at: Date, judged: Bool) {
    self.gate = gate
    self.at = at
    self.judged = judged
  }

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
package func readsAreDue(after last: ReadsLook?, gate: String, at now: Date) -> Bool {
  guard let last, last.gate == gate else { return true }
  return now.timeIntervalSince(last.at) >= (last.judged ? readsHoldFor : readsTriedAgainAfter)
}
