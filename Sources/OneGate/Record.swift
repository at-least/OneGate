import Foundation

/// What `one-gate test` was asked by its words that start with `--`.
struct Asked: Equatable {
  var run: Run
  var givesWay = false
  var notes = false
}

enum Run: Sendable, Equatable {
  case all
  case changed
  /// Every step under strace, when each ran noted in the file.
  case traced(to: String)

  /// The flag by which `one-gate reads` starts its own traced run, before the file.
  static let stepsTo = "--steps-to="

  /// The word that has a whole gate's failure noted as its pass is, for a run nobody watches.
  static let unattended = "--unattended"

  /// What `one-gate test`'s words ask for, `--all` for every step and `--give-way` and `--note` beside it. Any other word
  /// is refused, as a mistyped one would run the changed steps unseen.
  static func asked(by arguments: [String]) throws -> Asked {
    let noted = arguments.first { $0.hasPrefix(stepsTo) }.map {
      String($0.dropFirst(stepsTo.count))
    }
    if let unknown = arguments.first(where: {
      !["--all", "--give-way", "--note", unattended].contains($0) && !$0.hasPrefix(stepsTo)
    }) {
      throw noSuchWord(unknown)
    }
    if arguments.contains(unattended), Set(arguments) != ["--all", "--note", unattended] {
      throw Refused(
        "one-gate test takes \(unattended) with --all and --note alone, as it notes how the commit's whole gate ended, a "
          + "failure too, and gives way to nobody: one-gate test --all --note \(unattended)")
    }
    let all = arguments.contains("--all")
    if !all, let alone = arguments.first {
      throw Refused(
        "one-gate test \(alone) is for a run of every step, as --give-way ends one when another run waits for its lock and "
          + "--note tells of its pass: one-gate test --all \(alone), or one-gate test alone")
    }
    return Asked(
      run: noted.map { .traced(to: $0) } ?? (all ? .all : .changed),
      givesWay: arguments.contains("--give-way"), notes: arguments.contains("--note"))
  }

  private static func noSuchWord(_ word: String) -> Refused {
    Refused(
      "one-gate test takes no \(word): --all runs every step (one-gate test --all), and with none the steps that read a "
        + "change run (one-gate test): \(usage(of: "test"))")
  }
}

/// The version of a release, `6.4.3`. Each snapshot of a branch says the same one, `6.5-dev`, so the commit of Swift it was
/// built from, which it says too, stands after it: a pass of one is none of another's. One that does not say its commit is
/// refused, as nothing would tell a pass of it from one of another snapshot, a machine's own Swift too where a whole run is
/// of the container's, as the machine's other runs are of its own. `command` is what printed it.
func swiftVersion(
  in printed: String, by command: String = "swift --version"
) throws(Refused) -> String? {
  guard let start = printed.range(of: "Swift version ") else { return nil }
  let said = printed[start.upperBound...].prefix { !$0.isNewline }
  guard let version = said.split(separator: " ").first else { return nil }
  guard version.hasSuffix("-dev") else { return String(version) }
  guard let commit = said.firstMatch(of: /Swift ([0-9a-f]+)\)/) else {
    throw Refused(
      "\(command) names a snapshot, \(version), and no commit of Swift it was built from, so a pass of it could not be "
        + "told from one of another snapshot: use a release, or a snapshot whose first line ends as swift.org's do, "
        + "(LLVM <commit>, Swift <commit>), on the PATH, or in \(containerFile) where docker was asked. It printed: \(printed)"
    )
  }
  return "\(version)-\(commit.output.1)"
}

func toolchain(printedBy words: [String] = ["swift", "--version"]) throws -> String {
  // its errors taken too, and dropped where it answers: the Swift of macOS writes its driver's version there, with no
  // newline, and the gate's own output would carry it
  let (end, printed, errors) = try attemptWithErrorsApart(words)
  guard end == .exited(0) else {
    throw Refused("\(words.joined(separator: " ")) ended with \(end): \(errors)")
  }
  guard let version = try swiftVersion(in: printed, by: words.joined(separator: " ")) else {
    throw Refused(
      "swift --version printed no Swift version, which the record is kept for: \(printed)")
  }
  // a pass on one system says nothing of the other, whose parts differ
  let on = "\(GateSystem.current.rawValue), Swift \(version)"
  // what a step does is OneGate's own too, so a pass holds for the program that ran it
  return "\(on), OneGate \(oneGateVersion) (\(try hashOfTheProgram.get()))"
}

/// The start of the program's own SHA-256, read once for the process: two builds of one version, as of a commit that is
/// not tagged yet, may do a step otherwise.
private let hashOfTheProgram = Result { String(try sha256(of: try ownProgram()).prefix(12)) }

/// The seconds git has to fetch or push a note.
let networkBound = 120

/// A commit every step passed for, and how many commits of HEAD came after it.
struct Pass {
  let commit: String
  let tree: String
  let after: Int
}

/// What a look for the last commit every step passed for came to.
struct LookForAPass {
  let pass: Pass?
  /// The commits it was looked for among, as a line that none was found says it: the last as many as the look's bound, or,
  /// where HEAD's history is shorter, all of it this clone holds, as a shallow one holds a part.
  let among: String
}

struct Repository {
  let root: String

  init(holding folder: String) throws {
    do {
      root = try answer(git(["rev-parse", "--show-toplevel"]), in: folder)
    } catch let error as Refused {
      // git ran and said no; one that cannot start, or ran past its bound, says why itself
      guard case .exited? = error.end else { throw error }
      throw Refused(
        "no git repository holds \(folder): run the gate in the repository's checkout (git rev-parse: \(error))"
      )
    }
  }

  /// Written through an index of its own, so that the repository's stays as it is.
  func writeTree() throws -> LookAtTheFiles {
    try inFolder { scratch in
      let index = "\(scratch)/index"
      let own = try read(["rev-parse", "--path-format=absolute", "--git-path", "index"])
      // a copy keeps what git knows of each file's times, so files that did not change are not read again
      if FileManager.default.fileExists(atPath: own) {
        // with its time: git reads again a file written in the second its index was, which a newer copy would hide. By
        // cp, as Foundation rounds a time in a second's last microsecond to one the system refuses
        try passing(["cp", "-p", own, index], fix: "git's index \(own) cannot be copied")
      }
      // every file git can add is added, so the tree is written of the rest
      let (end, said) = try attempt(
        git(
          ["-c", "advice.addEmbeddedRepo=false", "add", "--all", "--ignore-errors"], index: index),
        in: root)
      let id = try read(["write-tree"], index: index)
      let staged = paths(try read(["ls-files", "--stage", "-z"], index: index))
      let tagged = paths(try read(["ls-files", "-v", "-z"], index: index))
      return (id, untrustedBecause(added: (end, said.asOneLog), staged: staged, tagged: tagged))
    }
  }

  /// The tree of `commit`, nil when it names no commit.
  func tree(of commit: String) throws -> String? {
    try readWhereItPasses(["rev-parse", "--verify", "--quiet", "\(commit)^{commit}^{tree}"])
  }

  /// HEAD, nil when the files are not all as it has them.
  func commitOfTheFiles() throws -> String? {
    let (tree, untrusted) = try writeTree()
    guard untrusted == nil, try tree == self.tree(of: "HEAD") else { return nil }
    return try commit("HEAD")
  }

  /// The id of each file and folder of the tree, by its path; before one that can be run or is a link its mode, as a
  /// script no longer to be run is another file, though it holds the same.
  func ids(in tree: String) throws -> [String: String] {
    var ids: [String: String] = [:]
    for line in paths(try read(["ls-tree", "-r", "-t", "-z", tree])) {
      let halves = line.split(separator: "\t", maxSplits: 1)
      if halves.count == 2, let id = halves[0].split(separator: " ").last {
        let mode = halves[0].prefix { $0 != " " }
        ids[String(halves[1])] = ["100644", "040000"].contains(mode) ? String(id) : "\(mode) \(id)"
      }
    }
    return ids
  }

  /// In git's own folder, which every worktree of this clone shares and no commit holds.
  func recordFile(of tree: String) throws -> String {
    "\(try recordFolder())/\(tree)"
  }

  /// Where a run of all keeps what its steps ship, a folder for each tree and system, beside the records.
  func shippedFolder() throws -> String {
    "\(try read(["rev-parse", "--path-format=absolute", "--git-common-dir"]))/gate-shipped"
  }

  func recordFolder() throws -> String {
    "\(try read(["rev-parse", "--path-format=absolute", "--git-common-dir"]))/gate-records"
  }

  /// The newest of HEAD's last `bound` commits that `entry` passed for, by the record of its tree or by the note of it, as
  /// GitHub's run leaves one, that this clone holds; and how many commits came after it. No pass when none has, or there
  /// is no commit.
  func lastPass(entry: String, amongTheLast bound: Int = commitsLookedBack) throws -> LookForAPass {
    let history = "HEAD's history in this clone"
    guard try commit("HEAD") != nil else { return LookForAPass(pass: nil, among: history) }
    let folder = try recordFolder()
    // a commit's note follows its ids, and a NUL each commit
    let commits = paths(
      try read(
        [
          "log", "-z", "--format=%H %T %N", "--notes=\(noteRef(of: .current))", "-n",
          "\(bound)",
          "HEAD",
        ]))
    let among = commits.count < bound ? history : "the last \(bound)"
    func found(_ pass: Pass?) -> LookForAPass { LookForAPass(pass: pass, among: among) }
    for (after, line) in commits.enumerated() {
      let words = line.split(separator: " ", maxSplits: 2).map(String.init)
      guard words.count >= 2 else { continue }
      let note = words.count == 3 ? words[2].split(separator: "\n").map(String.init) : []
      if note.contains(where: { isPass(ofAnyBuild($0), of: ofAnyBuild(entry)) }) {
        return found(Pass(commit: words[0], tree: words[1], after: after))
      }
      if try passRecorded(in: "\(folder)/\(words[1])", for: entry) != nil {
        return found(Pass(commit: words[0], tree: words[1], after: after))
      }
    }
    return found(nil)
  }

  /// Whether `pass` is older than the newest commit of origin's main that HEAD holds, of which origin may have a note.
  func mayHaveANewerPass(than pass: Pass?) throws -> Bool {
    guard let shared = try readWhereItPasses(["merge-base", "refs/remotes/origin/main", "HEAD"])
    else { return false }
    guard let pass else { return true }
    return try shared != pass.commit
      && readWhereItPasses(["merge-base", "--is-ancestor", pass.commit, shared]) != nil
  }

  func changed(from tree: String, to other: String) throws -> [String] {
    paths(try read(["diff-tree", "-r", "--name-only", "-z", "--no-renames", tree, other]))
  }

  /// Each file that differs between two trees, as `changed a/x`, `deleted b` or `added c`.
  func changesSaid(from tree: String, to other: String) throws -> [String] {
    let words = paths(
      try read(["diff-tree", "-r", "--name-status", "-z", "--no-renames", tree, other]))
    // git writes the letter of what became of a file, then its path
    return stride(from: 0, to: words.count - 1, by: 2).map { at in
      let became = ["A": "added", "D": "deleted"][words[at]] ?? "changed"
      return "\(became) \(words[at + 1])"
    }
  }

  /// The commit's whole id, nil when `name` names none.
  func commit(_ name: String) throws -> String? {
    try commitNamed(name, whichTells: "whether \(name) is a commit", in: root)
  }

  /// Makes this clone's refs of the notes what origin holds now, one that origin does not have gone: those whose name
  /// begins with one of `beginnings`. They are named by a pattern, as a fetch of one ref that origin does not hold is refused.
  func fetchNotes(
    _ beginnings: [String] = [notesFolder], stoppingAfter seconds: Int = networkBound
  ) throws {
    try read(
      [
        "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--prune", "--refmap=", "origin",
      ] + beginnings.map { "+\($0)*:\($0)*" }, stoppingAfter: seconds)
  }

  /// Origin's folder, where it is one of this machine and no address.
  func originThatIsAFolder() throws -> String? {
    guard let origin = try readWhereItPasses(["remote", "get-url", "origin"]) else { return nil }
    let path = origin.hasPrefix("file://") ? String(origin.dropFirst("file://".count)) : origin
    var isFolder: ObjCBool = false
    let whole = path.hasPrefix("/") ? path : "\(root)/\(path)"
    return unsafe FileManager.default.fileExists(atPath: whole, isDirectory: &isFolder)
      && isFolder.boolValue ? path : nil
  }

  func note(of commit: String, in ref: String) throws -> String? {
    try readWhereItPasses(["notes", "--ref=\(ref)", "show", commit])
  }

  /// Git's id of a file as the commit has it, nil where it has none.
  func blob(_ path: String, of commit: String) throws -> String? {
    try readWhereItPasses(["rev-parse", "--verify", "--quiet", "\(commit):\(path)"])
  }

  /// The newest of the `commitsLookedBack` commits before `commit` that has a note in `ref`, nil when none has.
  func newestCommit(with ref: String, before commit: String) throws -> String? {
    paths(
      try read([
        "log", "-z", "--format=%H %N", "--notes=\(ref)", "-n", "\(commitsLookedBack)", commit,
      ])
    )
    .map { $0.split(separator: " ", maxSplits: 1).map(String.init) }
    .first { $0.count == 2 && $0[0] != commit && !$0[1].allSatisfy(\.isWhitespace) }?[0]
  }

  /// The notes in `ref` of HEAD's last `commitsLookedBack` commits that have one, the newest commit's first.
  func notes(in ref: String) throws -> [String] {
    if try commit("HEAD") == nil { return [] }
    return paths(
      try read(["log", "-z", "--format=%N", "--notes=\(ref)", "-n", "\(commitsLookedBack)", "HEAD"])
    )
    .filter { !$0.isEmpty }
  }

  /// Gives the commit the note that `text` makes of the one origin's `ref` has, as last fetched, nil where that is to
  /// stay, pushes it and answers it. It is read from a ref of this run's own and built there, as any fetch of the notes
  /// in this clone moves `ref` meanwhile: a note made of the older one would take the place of the newer. Refused when
  /// origin's has moved.
  @discardableResult
  func pushNote(
    of commit: String, to ref: String, say: (Line) -> Void, _ text: (_ noted: String?) -> String?
  ) throws -> String? {
    let own = "refs/notes/gate-unpushed/\(UUID().uuidString)"
    // before anything writes it: the wait for a git that wrote it throws where a signal came
    defer { deleteAWrittenRef(own, in: root, say: say) }
    if let fetched = try readWhereItPasses(["rev-parse", "--verify", "--quiet", ref]) {
      try read(["update-ref", own, fetched])
    }
    guard let wanted = text(try note(of: commit, in: own)) else { return nil }
    try read(["notes", "--ref=\(own)", "add", "--force", "--message", wanted, commit])
    try read(["push", "--quiet", "origin", "\(own):\(ref)"], stoppingAfter: networkBound)
    return wanted
  }

  /// Every path a step may read is one of them or a folder of them. One that git lists and the checkout lacks, as it is
  /// deleted and that not yet committed, or left out of a sparse checkout, is none.
  func files() throws -> [String] {
    paths(try read(["ls-files", "--cached", "--others", "--exclude-standard", "-z"]))
      // a link that leads nowhere is there
      .filter { (try? FileManager.default.attributesOfItem(atPath: "\(root)/\($0)")) != nil }
  }

  /// A failure is named by its git words, not by what runs git.
  @discardableResult
  private func read(
    _ words: [String], index: String? = nil, stoppingAfter seconds: Int = programBound
  ) throws -> String {
    do {
      return try answer(git(words, index: index), in: root, stoppingAfter: seconds)
    } catch {
      throw failure(of: words, error)
    }
  }

  /// What git answers a question, nil where it refuses it, as of a commit or a note there is none of. It throws where git
  /// gave no answer, as `answerWhereItPasses` has it: once a signal came no git is started, and that is no "there is none".
  private func readWhereItPasses(_ words: [String]) throws -> String? {
    do {
      return try answerWhereItPasses(git(words), in: root)
    } catch {
      try refuseIfInterrupted()
      throw failure(of: words, error)
    }
  }

  private func failure(of words: [String], _ error: any Error) -> Refused {
    Refused("git \(words.joined(separator: " ")) failed in \(root): \(error)")
  }

  private func paths(_ output: String) -> [String] {
    output.split(separator: "\0").map(String.init)
  }
}

/// Seconds that git is given to delete a ref, one small file, for whose lock it waits a second at the most.
private let refDeletedWithin = 60

/// Deletes the ref a note was built in once it is pushed or given up, and says where it is left (`tellOfWhatIsLeft`). Git
/// refuses none that was never written.
func deleteAWrittenRef(_ ref: String, in root: String, say: (Line) -> Void) {
  let end = attemptOfACleanup(
    git(["update-ref", "-d", ref]), in: root, stoppingAfter: refDeletedWithin)?.end
  if end != .exited(0) {
    tellOfWhatIsLeft(
      "the ref \(ref) of \(root): git update-ref -d \(ref) deletes it", say: say)
  }
}

/// The tree of the files as git wrote it, and why it may not be them. Each such look reads every file git does not know or
/// knows as another whole, so one look is handed to what asks next to it.
typealias LookAtTheFiles = (id: String, untrustedBecause: UntrustedTree?)

/// Why the tree git wrote may not be the files.
enum UntrustedTree: Equatable, CustomStringConvertible {
  /// `git add` ended otherwise than with 0, so the tree lacks what it had not come to.
  case notAdded(by: End, said: String)
  case repositoryAmongTheFiles(said: String)
  case takenAsUnchanged(said: String)

  var description: String {
    switch self {
    case .notAdded(_, let said), .repositoryAmongTheFiles(let said), .takenAsUnchanged(let said):
      said
    }
  }
}

/// Whether a step changed files of a run that began with `tree`, as git looks at them once it has ended. A `git add` ends
/// with 1 for a file it cannot read, which a step then made so; ended otherwise, as by the kernel for memory, it says
/// nothing of the files, and nor does a tree written after it.
func haveFilesChanged(since tree: String, now: String, untrustedBecause untrusted: UntrustedTree?)
  -> Bool
{
  switch untrusted {
  case .notAdded(let end, _): end == .exited(1)
  case .repositoryAmongTheFiles: true
  case .takenAsUnchanged, nil: now != tree
  }
}

func untrustedBecause(
  added: (end: End, text: String), staged: [String], tagged: [String]
) -> UntrustedTree? {
  guard added.end == .exited(0) else {
    // one that a signal ended may have printed nothing
    let said = added.text.isEmpty ? "git add ended with \(added.end)" : added.text
    return .notAdded(by: added.end, said: "git cannot add every file to the tree: \(said)")
  }
  if let inner = staged.first(where: { $0.hasPrefix("160000 ") }) {
    let path = inner.split(separator: "\t").last ?? ""
    return .repositoryAmongTheFiles(
      said:
        "\(path) is a repository inside the files, whose files no tree holds (where a tool left it, remove it: rm -rf "
        + "\(path); where it is to stay, ignore it in .gitignore)")
  }
  if let unread = tagged.first(where: { $0.first.map { $0.isLowercase || $0 == "S" } == true }) {
    return .takenAsUnchanged(
      said:
        "git is told to take \(unread.dropFirst(2)) as unchanged (assume-unchanged or skip-worktree; undone by git "
        + "update-index --no-assume-unchanged --no-skip-worktree \(unread.dropFirst(2)))")
  }
  return nil
}

/// The variables a git hook sets, which would have git read another repository than the folder's: every git OneGate
/// and its tests' fixtures start has them unset, and `preparedEnvironment` takes them from what the program
/// itself was started with.
package let gitVariablesOfAHook = [
  "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY",
]

/// The one place where a git of OneGate's and of its background's is written. A hook's GIT_DIR and its like would name
/// another repository, and a subfolder for the root. An object is read as it is and not as refs/replace has it in this
/// clone alone, as a push sends the object itself.
package func git(_ words: [String], index: String? = nil) -> [String] {
  ["env"] + gitVariablesOfAHook.flatMap { ["-u", $0] }
    + (index.map { ["GIT_INDEX_FILE=\($0)"] } ?? [])
    + ["git", "--no-replace-objects"] + words
}

/// The files of a repository as a run began, by which it says at its end which of them changed meanwhile: what it says is
/// then of no one tree. That is told alone, and the run ends as it did.
struct FilesAsARunBegan {
  private let repository: Repository
  let look: LookAtTheFiles

  init(in folder: String) throws {
    repository = try Repository(holding: folder)
    look = try repository.writeTree()
  }

  /// `last` is the look the run ended with, nil where it had none. Where git cannot be trusted with the files that is said,
  /// as none is compared. Nothing is said after a signal, whose own line is the last.
  func sayWhichChanged(asOf last: LookAtTheFiles? = nil, _ say: (Line) -> Void) {
    if isInterrupted { return }
    let notTold = "gate: whether files changed while it ran is not known, as"
    if let untrusted = look.untrustedBecause { return say(.passed("\(notTold) \(untrusted)")) }
    do {
      let (now, untrustedNow) = try last ?? repository.writeTree()
      if let untrustedNow { return say(.passed("\(notTold) \(untrustedNow) since it began")) }
      if now == look.id { return }
      say(
        .passed(
          "gate: files changed while it ran, so what it says is of no one tree: "
            + (try repository.changesSaid(from: look.id, to: now)).joined(separator: ", ")))
    } catch {
      if isInterrupted { return }
      say(.passed("\(notTold) git gives no answer: \(error)"))
    }
  }
}

func runGate(
  _ parts: [Part], repository: String, run: Run, secondTry: SecondTry? = nil,
  since began: FilesAsARunBegan? = nil,
  say: @escaping (Line) -> Void = say
) -> Int32 {
  do {
    if let why = parts.lazy.compactMap({ nameRefusal($0.name, of: "part") }).first {
      throw Refused(why)
    }
    let repository = try Repository(holding: repository)
    let status =
      switch run {
      case .all: try runAll(parts, in: repository, secondTry: secondTry, say: say)
      case .changed:
        try runChanged(parts, in: repository, secondTry: secondTry, since: began, say: say)
      case .traced(let file): try runTraced(parts, in: repository, notedIn: file, say: say)
      }
    // a signal while the pass was recorded is an end of the run too
    try refuseIfInterrupted()
    return status
  } catch {
    if let status = interruptedStatus { return status }
    began?.sayWhichChanged(say)
    say(.failed("gate: \(saidOfAnEnd(by: error))"))
    if case .traced(let noted) = run { TracedEnd.write(refusal: error, beside: noted, say: say) }
    return 1
  }
}

private func runTraced(
  _ parts: [Part], in repository: Repository, notedIn file: String, say: @escaping (Line) -> Void
) throws -> Int32 {
  let files = try repository.files()
  let ran = try runParts(
    parts, running: .traced(StepsNoted(file: file)), files: files, root: repository.root, say: say)
  // a program a step left running keeps strace from its end, so the run says its own
  try TracedEnd(ends: ran.ends).write(beside: file)
  return ran.ends.isEmpty ? 0 : 1
}

/// Why a run records no pass of the whole nor of a step, and goes by none recorded, so that every step runs; nil where it
/// does both. Under a tracer a program may end otherwise, and a test that starts a tracer of its own skips, so a pass
/// there would have the next run skip a step whose tests did not all run. The run that `one-gate reads` starts is
/// `runTraced`, which has no record to keep from.
///
/// `fix` ends the line that says why, "" where `why` holds what mends it.
private func whyNoPassIsRecorded(
  _ untrusted: UntrustedTree?
) throws -> (why: String, fix: String)? {
  if let untrusted { return ("\(untrusted)", "") }
  return try tracerOfThisGate().map {
    (
      "this process is traced by \($0), and tests may skip or end otherwise under a tracer",
      "; run it where nothing traces it to have its passes recorded"
    )
  }
}

private func runAll(
  _ parts: [Part], in repository: Repository, secondTry: SecondTry?, say: @escaping (Line) -> Void
) throws -> Int32 {
  let names = parts.map(\.name).joined(separator: " ")
  let (tree, untrusted) = try repository.writeTree()
  if let (why, fix) = try whyNoPassIsRecorded(untrusted) {
    say(.passed("gate: no record is read or written, as \(why)\(fix)"))
    guard
      let (_, shipped) = try passed(
        parts, in: repository, named: names, since: nil, passes: nil, say: say)
    else { return 1 }
    if !shipped.isEmpty {
      say(.passed("gate: \(notKept(shipped)), as no pass of this run is recorded"))
    }
    return 0
  }
  let on = try toolchain()
  let entry = entry(of: parts.map(\.name), on: on)
  let record = try repository.recordFile(of: tree)
  let again = try shippedFromAnotherCommit(in: repository, tree: tree)
  if try alreadyPassed(
    names, on: on, tree: tree, record: record, entry: entry, again: again, secondTry: secondTry,
    say: say)
  {
    return 0
  }
  secondTry?.sayWhatItIs(say)
  let since = try repository.lastPass(entry: entry).pass.map { pass in
    (
      commit: String(pass.commit.prefix(12)),
      paths: try repository.changed(from: pass.tree, to: tree)
    )
  }
  let passes = try StepPasses(
    of: tree, in: repository, on: on, recordingPasses: secondTry == nil)
  let allPassed = try passed(
    parts, in: repository, named: names, since: since, passes: passes, say: say)
  keep(passes, say: say)
  guard let (elsewhere, shipped) = allPassed else { return 1 }
  do {
    let (now, untrustedNow) = try repository.writeTree()
    let keptNone = shipped.isEmpty ? "" : ", and \(notKept(shipped))"
    // the files were git's to hold as the run began, so what they are now is what a step made of them
    if haveFilesChanged(since: tree, now: now, untrustedBecause: untrustedNow) {
      sayToTheStarter(.afterItsLastPart(.filesChanged), say: say)
    }
    if let untrustedNow {
      say(
        .passed(
          "gate: the pass is recorded for no tree\(keptNone), as \(untrustedNow) since it began"))
      return 0
    }
    guard now == tree else {
      let files = try repository.changed(from: tree, to: now)
      say(
        .passed(
          "gate: the pass is recorded for no tree\(keptNone), as files changed while it ran: "
            + files.joined(separator: " ")))
      return 0
    }
    if secondTry != nil {
      // looked at though none is kept, as else a commit whose shipped files a later part writes would pass here
      if try haveChanged(shipped, in: repository, say: say) {
        sayToTheStarter(.afterItsLastPart(.shippedFilesChanged), say: say)
        say(
          .failed(
            "gate: every part passed, and that is no pass, as \(StopAfterTheParts.shippedFilesChanged.rawValue): let no "
              + "later part write what a step ships"))
        return 1
      }
      say(
        .passed(
          "gate: every part passed, and the pass is not recorded\(keptNone), as \(SecondTry.whyNoPassIsRecorded)"
        ))
      return 0
    }
    // before the record, so that a keep that fails leaves the tree to run again
    if !shipped.isEmpty {
      do {
        try keepShipped(shipped, of: repository, tree: tree, entry: entry, say: say)
      } catch {
        if isInterrupted { throw error }
        if try haveChanged(shipped, in: repository, say: say) {
          sayToTheStarter(.afterItsLastPart(.shippedFilesChanged), say: say)
        }
        say(
          .failed(
            "gate: every part passed, and the pass is not recorded, as "
              + "\(shipped.flatMap(\.files).map(\.path).joined(separator: " ")) cannot be kept for one-gate shipped: \(error)"
          ))
        return 1
      }
    }
    try add(entry + leftToAnother(elsewhere), toRecord: record)
    sayToTheStarter(.onceItsPassWasRecorded, say: say)
    tellOfTheRecord("every part, for the tree \(tree)")
  } catch {
    // a signal is no failure to record: the gate ends with it
    if isInterrupted { throw error }
    say(
      .passed(
        "gate: the pass is recorded for no tree, as recording it failed: \(error)"
          + (shipped.isEmpty
            ? ""
            : "; one-gate shipped gives none of what its steps shipped, as it is no recorded run's")
      )
    )
    return 0
  }
  say(.passed("gate: recorded for the tree \(tree)"))
  return 0
}

/// The line that says the files shipped are not kept, so that `one-gate shipped` gives none.
func notKept(_ shipped: [ShippedFiles]) -> String {
  "\(shipped.flatMap(\.files).map(\.path).joined(separator: " ")) not kept, so one-gate shipped gives none of them"
}

/// Whether nothing is to run, as `record` holds `entry`, a pass of every step for the files as they are, and no other
/// commit's shipped files are to be built again (`again` says why they are, and the steps run); each said, and the first
/// to the program that started this gate too. In a second try a pass from before the first is none (`SecondTry`).
func alreadyPassed(
  _ names: String, on: String, tree: String, record: String, entry: String, again: String?,
  secondTry: SecondTry?, say: (Line) -> Void
) throws -> Bool {
  let before = secondTry?.linesNotCounted(of: tree) ?? 0
  guard try passRecorded(in: record, for: entry, after: before) != nil else { return false }
  if let again {
    say(.passed("gate: \(names) passed on \(on) for the tree \(tree), and \(again)"))
    return false
  }
  say(
    .passed(
      "gate: \(names) already passed on \(on) for the tree \(tree), so nothing ran: delete \(record) to run "
        + "them again"))
  sayToTheStarter(.atARecordedPass, say: say)
  return true
}

/// The toolchain of a whole run here that this clone recorded for the files as they are, where nothing is to run, which
/// is said; nil where the steps are to run, and where they run again for what they ship, that is said. It is asked before
/// a container is begun, as its image takes minutes to build, so a pass of any Swift counts, where the container's file,
/// which is among the files, fixes the Swift. Where it does not (`whatFixesNoSwift`), that is said, and `runInAContainer`
/// looks for a pass of the image's own Swift once it is built.
func passedInAnEarlierRun(
  _ names: [String], in repository: Repository, secondTry: SecondTry? = nil, say: (Line) -> Void
) throws -> String? {
  let (tree, untrusted) = try repository.writeTree()
  // with no such file the run is refused with the one to write
  guard untrusted == nil,
    FileManager.default.fileExists(atPath: "\(repository.root)/\(containerFile)"),
    let pass = try recordedPass(of: names, repository: repository.root, secondTry: secondTry)
  else { return nil }
  let again = try shippedFromAnotherCommit(in: repository, tree: tree)
  // where the steps run again for what they ship, they do so whatever Swift the image has
  if again == nil, let open = try whatFixesNoSwift(repository: repository.root) {
    say(
      .passed(
        "gate: \(names.joined(separator: " ")) passed on \(pass.on) for the tree \(tree), and \(open) fixes no Swift, so "
          + "the image is built and asked for its Swift, and nothing more runs where a pass of that one is recorded"
      ))
    return nil
  }
  let passed = try alreadyPassed(
    names.joined(separator: " "), on: pass.on, tree: tree,
    record: try repository.recordFile(of: tree), entry: entry(of: names, on: pass.on),
    again: again, secondTry: secondTry, say: say)
  return passed ? pass.on : nil
}

/// The last line of a run whose parts did not pass, and before it the same for the program that started it. Of `ends`
/// those that name no check and no step, which `stopped` lacks, are the folders the parts left. `needARunOfAll` is as
/// `WhereAGateStopped.parts` has it.
private func sayTheEnds(
  _ ends: [String], naming stopped: [String], needARunOfAll: Bool, say: (Line) -> Void
) {
  sayToTheStarter(
    stopped.isEmpty
      ? .afterItsLastPart(.folderLeft) : .parts(stopped, needARunOfAll: needARunOfAll), say: say
  )
  say(.failed("gate: \(ends.joined(separator: "; "))"))
}

/// Writes where the gate stopped for the program that started it: where that cannot be written, it is said, and the run
/// ends as it would.
private func sayToTheStarter(_ stopped: WhereAGateStopped, say: (Line) -> Void) {
  do {
    try stopped.writeForTheStarter()
  } catch {
    say(
      .failed(
        "gate: where it stopped cannot be written for the program that started it, which then knows of no step: \(error)"
      ))
  }
}

/// Whether a file that shipped is no more the one that passed, as a later part wrote or deleted it: what keeps it from
/// being kept is else the machine's, as a full disk is. It throws for a signal alone: where the files cannot be read
/// again, that is said, and none is taken for changed.
private func haveChanged(
  _ shipped: [ShippedFiles], in repository: Repository, say: (Line) -> Void
) throws -> Bool {
  do {
    return try shipped.flatMap(\.files).contains { file in
      try sha256(ofWhatIsLeftOf: file.path, in: repository.root) != file.sha256
    }
  } catch {
    if isInterrupted { throw error }
    say(
      .failed(
        "gate: what is left of the files shipped cannot be read, so whether a later part wrote them is not known: \(error)"
      ))
    return false
  }
}

/// What was left to the other system when every part passed; nil when one failed.
private func passed(
  _ parts: [Part], in repository: Repository, named names: String,
  since: (commit: String, paths: [String])?, passes: StepPasses?, say: @escaping (Line) -> Void
) throws -> (elsewhere: [(name: String, system: GateSystem)], shipped: [ShippedFiles])? {
  let ran = try runParts(
    parts, running: .all(sinceLastPass: since), files: try repository.files(),
    root: repository.root,
    passes: passes, say: say)
  guard ran.ends.isEmpty else {
    sayTheEnds(ran.ends, naming: ran.named, needARunOfAll: ran.needARunOfAll, say: say)
    return nil
  }
  let here = parts.filter { part in !ran.elsewhere.contains { $0.name == part.name } }.map(\.name)
  say(
    .passed(
      "gate: every part run here passed, none of its steps skipped: \(here.joined(separator: " "))"
        + leftToAnother(ran.elsewhere)))
  return (ran.elsewhere, ran.shipped)
}

/// A step whose pass is not recorded runs again: said, and no failure.
/// Answers the look at the files it took, if any.
@discardableResult
private func keep(_ passes: StepPasses, say: (Line) -> Void) -> LookAtTheFiles? {
  do {
    return try passes.record()
  } catch {
    if !isInterrupted {
      say(.passed("gate: what each step passed for is not recorded, so it runs again: \(error)"))
    }
    return nil
  }
}

func entry(of names: [String], on toolchain: String) -> String {
  "\(toolchain): \(names.joined(separator: " "))"
}

func add(_ line: String, toRecord file: String) throws {
  try append(line, to: file)
}

/// The lines of a tree's record, none where it has none: what each run that passed added at its end.
func linesOfARecord(_ record: String) throws -> [String] {
  guard FileManager.default.fileExists(atPath: record) else { return [] }
  return try String(contentsOfFile: record, encoding: .utf8).split(separator: "\n").map(String.init)
}

func recordHolds(_ record: String, entry: String) throws -> Bool {
  try linesOfARecord(record).contains(entry)
}

/// The newest line of a run of all for `entry` after the first `lines` of the record, which ends with what that run left
/// to the other system; nil when there is none.
func passRecorded(in record: String, for entry: String, after lines: Int = 0) throws -> String? {
  try linesOfARecord(record).dropFirst(lines).last { isPass($0, of: entry) }
}

/// The line of a tree's record that says its files met the standard of OneGate's `version` with the toolchain: one of
/// another version is no pass, as a new OneGate may hold the files to more.
func standardEntry(on toolchain: String, version: String = oneGateVersion) -> String {
  "\(toolchain): \(theStandard)\(version)"
}

private let theStandard = "the standard of OneGate "

/// A note's or an entry's line without the program's own SHA-256. The programs of two machines differ in their bytes,
/// and each that notes a pass on origin is of its version's tag, as GitHub's run builds it, so the version says what
/// passed. In this clone's own record the program counts, as one built from no tag writes there too.
private func ofAnyBuild(_ line: String) -> String {
  line.replacing(#/ \([0-9a-f]{12}\): /#, with: ": ", maxReplacements: 1)
}

/// A line of this clone's record, or the start or the whole of the one looked for there, as a whole run of this machine
/// is found by it: on Linux without its Swift, as the run is in a container, whose Swift is its image's and may be another than the machine's.
func ofAWholeRunHere(_ line: String) -> String {
  GateSystem.current == .linux
    ? line.replacing(#/, Swift [^,]+/#, with: "", maxReplacements: 1) : line
}

/// The lines of a tree's record that are passes of a whole run here (`ofAWholeRunHere`) with the toolchain, the
/// standard's pass left out, and the first `lines` too.
func runsOfAll(in record: String, on toolchain: String, after lines: Int = 0) throws -> [String] {
  try linesOfARecord(record).dropFirst(lines)
    .filter { line in
      let (line, toolchain) = (ofAWholeRunHere(line), ofAWholeRunHere(toolchain))
      return line.hasPrefix("\(toolchain): ")
        && !line.hasPrefix(standardEntry(on: toolchain, version: ""))
    }
}

/// Whether a line of a record, or a note, is of a run of all for `entry`, whatever it left to the other system.
func isPass(_ line: String, of entry: String) -> Bool {
  line == entry || line.hasPrefix("\(entry)\(leftMark)")
}

/// What a run of all recorded of the parts asked for.
package struct RecordedPass: Equatable, Sendable {
  /// The system, the Swift and the OneGate it passed on, as its record has them.
  package let on: String
  /// What that run left to the other system and nobody ran here: a part by its name, a step as `<part>/<step>`.
  package let leftToTheOtherSystem: [String]
}

/// The pass of the parts named that a run of all recorded on this system for the files as they are; nil when there is none. What it left to the other system
/// did not pass here: a release of it asks there, or `one-gate passed`. On Linux a pass of any Swift counts
/// (`ofAWholeRunHere`), and `on` says which it was: where the container's file fixes none (`whatFixesNoSwift`), it is of
/// the Swift of its day, as the image alone tells today's.
package func recordedPass(
  of names: [String], repository: String
) throws -> RecordedPass? {
  try recordedPass(of: names, repository: repository, secondTry: nil)
}

/// The same, where in a second try a pass from before the first is none.
private func recordedPass(
  of names: [String], repository: String, secondTry: SecondTry?
) throws -> RecordedPass? {
  if let why = names.lazy.compactMap({ nameRefusal($0, of: "part") }).first { throw Refused(why) }
  let repository = try Repository(holding: repository)
  let (tree, untrusted) = try repository.writeTree()
  if let untrusted {
    throw Refused(
      "no pass is recorded for the files of \(repository.root), as \(untrusted): no run records one until "
        + "that is mended")
  }
  let on = try toolchain()
  let entry = ofAWholeRunHere(entry(of: names, on: on))
  let passes = try runsOfAll(
    in: try repository.recordFile(of: tree), on: on,
    after: secondTry?.linesNotCounted(of: tree) ?? 0)
  guard let pass = passes.last(where: { isPass(ofAWholeRunHere($0), of: entry) }) else {
    return nil
  }
  return RecordedPass(
    on: String(pass.prefix { $0 != ":" }), leftToTheOtherSystem: leftToTheOther(in: pass))
}

/// The line and its newline in one write at the file's end (`O_APPEND`), as another gate, of this worktree or another,
/// may write its own line at the same time: a seek to the end and a write after it would write over the other's line.
func append(_ line: String, to path: String) throws {
  try FileManager.default.createDirectory(
    at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
  let descriptor = unsafe open(path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o644)
  guard descriptor >= 0 else {
    throw Refused(unsafe "cannot open \(path): \(String(cString: strerror(errno)))")
  }
  defer { close(descriptor) }
  let bytes = Array("\(line)\n".utf8)
  guard unsafe write(descriptor, bytes, bytes.count) == bytes.count else {
    throw Refused(unsafe "cannot write \(path): \(String(cString: strerror(errno)))")
  }
}

/// Makes the file, empty, where none is; one another process made in the meantime is kept as it is.
func createIfMissing(_ path: String) throws {
  try FileManager.default.createDirectory(
    at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true)
  let descriptor = unsafe open(path, O_WRONLY | O_CREAT | O_CLOEXEC, 0o644)
  guard descriptor >= 0 else {
    throw Refused(unsafe "cannot open \(path): \(String(cString: strerror(errno)))")
  }
  close(descriptor)
}

/// How many of HEAD's commits are read for a pass of every step or a note, newest first: more than a clone sees between
/// two runs of all, and few enough that git log reads them in a moment.
let commitsLookedBack = 1000

/// Origin's notes are fetched where they may tell of a newer pass than this clone knows, some two seconds: a pass of
/// GitHub's run is in no clone's record.
private func lastPass(
  entry: String, in repository: Repository, say: (Line) -> Void
) throws -> LookForAPass {
  let known = try repository.lastPass(entry: entry)
  guard try repository.mayHaveANewerPass(than: known.pass) else { return known }
  do {
    try repository.fetchNotes(stoppingAfter: 20)
  } catch {
    try refuseIfInterrupted()
    say(
      .passed(
        "gate: origin's notes of passes are not fetched, so those fetched before count: \(error)"))
    return known
  }
  return try repository.lastPass(entry: entry)
}

private func runChanged(
  _ parts: [Part], in repository: Repository, secondTry: SecondTry?,
  since began: FilesAsARunBegan?, say: @escaping (Line) -> Void
) throws -> Int32 {
  let files = try repository.files()
  let (tree, untrusted) = try repository.writeTree()
  let unrecorded = try whyNoPassIsRecorded(untrusted)
  let on = try toolchain()
  let entry = entry(of: parts.map(\.name), on: on)
  let look = try lastPass(entry: entry, in: repository, say: say)
  let pass = look.pass
  // from the last pass, so commits made after it with no run of their own (a merge, a stage committed on main) are
  // changed too
  let since = try pass.map {
    (commit: String($0.commit.prefix(12)), paths: try repository.changed(from: $0.tree, to: tree))
  }
  if unrecorded == nil,
    try alreadyPassed(
      parts.map(\.name).joined(separator: " "), on: on, tree: tree,
      record: try repository.recordFile(of: tree), entry: entry,
      // one-gate test keeps no shipped files
      again: nil, secondTry: secondTry, say: say)
  {
    began?.sayWhichChanged(say)
    return 0
  }
  secondTry?.sayWhatItIs(say)
  let failed = secondTry?.steps ?? []
  // of files git cannot be trusted with, one may have changed unseen, and under a tracer a pass is asked for anew
  if let (why, fix) = unrecorded {
    say(.passed("gate: no pass is recorded, as \(why), so every test step runs\(fix)"))
  } else if pass == nil {
    say(
      .passed(
        "gate: no commit of \(look.among) has every step passed for it on this system, so each test step runs that has "
          + "not passed for the files it reads, whatever changed"
      ))
  }
  let passes =
    unrecorded == nil
    ? try StepPasses(of: tree, in: repository, on: on, recordingPasses: secondTry == nil) : nil
  let ran = try runParts(
    parts,
    running: unrecorded == nil
      ? .changed(sinceLastPass: since, runningAgain: Set(failed)) : .all(sinceLastPass: nil),
    files: files, root: repository.root, passes: passes, say: say)
  let lookAtTheFiles = passes.flatMap { keep($0, say: say) }
  // before the last line, which names the steps that failed
  began?.sayWhichChanged(asOf: lookAtTheFiles, say)
  guard ran.ends.isEmpty else {
    sayTheEnds(ran.ends, naming: ran.named, needARunOfAll: ran.needARunOfAll, say: say)
    return 1
  }
  // as of a description that a step wrote anew: that is an error of the run's, which says nothing of the commit
  let notRun = failed.filter { !ran.passed.contains($0) }
  guard notRun.isEmpty else {
    say(
      .failed(
        "gate: \(notRun.joined(separator: " ")) failed in the first try and did not run in this one, as no part has such "
          + "a step now, so whether it passes is not known"))
    return 1
  }
  let last: String
  if let pass {
    let commit = pass.commit.prefix(12)
    last =
      pass.after == 0
      ? "\(commit), HEAD, is the last commit every step passed for"
      : "\(pass.after) commits since \(commit), the last one every step passed for"
  } else {
    // the steps that ran are why this line is read, so it says that it is of the time before them
    last =
      "before this run no commit of \(look.among) had every step passed for it on this system"
  }
  say(
    .passed(
      "\(beginningOfTheLastLineOfAPassedRun(skipping: ran.skipped))\(leftToAnother(ran.elsewhere)); \(last)"
    ))
  return 0
}

/// The last line of `one-gate test` where it ran its steps and passed begins so; the refusal of a `Gate:` that names the
/// command alone (Trailers.swift) quotes it as the line to write.
func beginningOfTheLastLineOfAPassedRun(skipping skipped: [String]) -> String {
  "gate: passed, "
    + (skipped.isEmpty
      ? "every test step ran"
      : "skipped \(skipped.joined(separator: " ")), each for the reason on its line")
}
