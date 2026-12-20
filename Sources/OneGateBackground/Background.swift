import Foundation
import OneGate

/// The first OneGate whose gate takes `--note` and names its systems.
private let oldestPin = "0.25.0"
/// The first OneGate with `gate reads`, which the schedule runs on Linux after a pass.
private let oldestPinThatReads = "0.26.0"
/// The background's folder in a machine's home, where `gate test-main` keeps what it knows and writes its sign of
/// life, which another machine's `--watch` reads there over ssh.
public let backgroundFolderInHome = ".cache/onegate/background"
/// The file of the folder that holds the sign of life.
let signOfLife = "sign"
/// Origin's refs/notes/gate/<system> and refs/notes/gate-failed, in refs of this program's own.
private let notesOfCI = "refs/notes/onegate-ci"
/// For a gate that hangs: each program it starts has a bound of its own, and its wait for an agent's run counts too.
private let longestRun = 3 * 3600
/// A gate that is ended gives its own programs 10 seconds, the run in a container 30, kills them, and cleans up.
private let graceOfAGate = 120
private let logsKept: TimeInterval = 14 * 24 * 3600

/// Runs `gate test --all` on the tip of origin's main of each repository of a folder that has a gate, one at a time,
/// in a worktree of its own, whose records the repository's other checkouts read.
public struct Background: Sendable {
  let projects: String
  /// Where the worktrees, the logs and what is known of each repository are kept.
  let folder: String
  /// Delivers a text to a repository's session: `<tell> --from OneGate <repository> <text>`.
  let tell: String
  /// Delivers a text to the user: `<alert> <text>`.
  let alert: String
  /// The ssh name of the machine whose schedule this one watches.
  let watched: String?
  /// The clones that are not in the folder, each by its own folder's name.
  let outside: [String: String]
  /// The repositories whose runs on GitHub's machines this machine tells of, by name, or `all` that it has.
  let ci: Set<String>
  /// The `gate` launcher on the PATH.
  var gate = "gate"
  var ssh = "ssh"
  /// False in a test, which the load of its machine has no say in.
  var isEverBusy = true

  public static let usage =
    "gate test-main <folder of the repositories> --tell <program> --alert <program> "
    + "[--watch <ssh host>] [--repository <folder of one elsewhere>]… [--ci all|<repository>]…"

  /// Reads the program's words.
  public init(words arguments: [String], folder: String) throws {
    var left = arguments[...]
    var given: [String: [String]] = [:]
    guard let projects = left.popFirst(), projects.hasPrefix("/") else {
      throw Refused("the folder of the repositories is given first, from the root: \(Self.usage)")
    }
    while let name = left.popFirst() {
      guard ["--tell", "--alert", "--watch", "--repository", "--ci"].contains(name),
        let value = left.popFirst()
      else { throw Refused("no such word, or no value after it: \(name): \(Self.usage)") }
      given[name, default: []].append(value)
    }
    guard let tell = given["--tell"], tell.count == 1, let alert = given["--alert"],
      alert.count == 1, given["--watch", default: []].count <= 1
    else {
      throw Refused("--tell and --alert are each given once, --watch at most once: \(Self.usage)")
    }
    var outside: [String: String] = [:]
    for path in given["--repository", default: []] {
      let name = (path as NSString).lastPathComponent
      guard path.hasPrefix("/"), Self.isClone(path) else {
        throw Refused(
          "--repository takes a clone's folder, from the root, and \(path) is none: \(Self.usage)")
      }
      // it is told of, and kept, by its name alone
      guard outside[name] == nil, !Self.isClone("\(projects)/\(name)") else {
        throw Refused(
          "--repository \(path) has the name of another repository, \(name): give one of them alone"
        )
      }
      outside[name] = path
    }
    self.projects = projects
    self.folder = folder
    self.tell = tell[0]
    self.alert = alert[0]
    watched = given["--watch"]?.first
    self.outside = outside
    ci = Set(given["--ci", default: []])
  }

  /// A worktree's .git is a file, and its clone is looked at itself.
  private static func isClone(_ path: String) -> Bool {
    var isFolder: ObjCBool = false
    return unsafe FileManager.default.fileExists(atPath: "\(path)/.git", isDirectory: &isFolder)
      && isFolder.boolValue
  }

  private func clone(of name: String) -> String { outside[name] ?? "\(projects)/\(name)" }

  /// Looks at every repository, and again after each run, until none is to be run now.
  public func run() throws {
    raiseOpenFiles()
    if GateSystem.current != .linux, !ci.isEmpty {
      log(
        "--ci is passed over: GitHub's machines run Linux alone, and the background on Linux tells of their runs"
      )
    }
    for name in ["worktrees", "logs", "known"] {
      try FileManager.default.createDirectory(
        atPath: "\(folder)/\(name)", withIntermediateDirectories: true)
    }
    try removeOldLogs(now: Date())
    watch()
    // a look may take hours
    Thread.detachNewThread {
      while true {
        sleep(300)
        watch()
      }
    }
    var ranNow: Set<String> = []
    while let repository = try next(passingOver: ranNow) {
      ranNow.insert(repository)
    }
  }

  /// Runs the first repository that is to be run and answers it; nil when there is none. One that ran in this look is
  /// passed over, as one that gave way would be run again at once.
  private func next(passingOver ran: Set<String>) throws -> String? {
    let names = try FileManager.default.contentsOfDirectory(atPath: projects) + outside.keys
    for name in names.sorted() where !ran.contains(name) && Self.isClone(clone(of: name)) {
      try refuseIfInterrupted()
      var known = Known()
      let ranIt: Bool
      do {
        known = try read(name)
        ranIt = try look(at: name, &known)
        known.fault = nil
      } catch {
        // as it was, so that the run is begun again
        try refuseIfInterrupted()
        log("\(name): not looked at: \(error)")
        known.fault = known.fault ?? Known.Undelivered(text: "\(error)", since: Date())
        ranIt = false
      }
      // before what may take minutes, so that a run that ended is not run again
      try write(known, of: name)
      deliver(&known, of: name)
      try write(known, of: name)
      if ranIt { return name }
    }
    return nil
  }

  private func look(at name: String, _ known: inout Known) throws -> Bool {
    let clone = self.clone(of: name)
    if (try? answer(git(["remote", "get-url", "origin"]), in: clone)) == nil {
      log("\(name): left out, as it has no origin")
      return false
    }
    // into a ref of its own, with no refmap, as origin/main is the agents' to move
    _ = try answer(
      git([
        "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--refmap=", "origin",
        "+refs/heads/main:\(backgroundsMain)",
      ]), in: clone, stoppingAfter: 120)
    let tip = try answer(git(["rev-parse", backgroundsMain]), in: clone)
    known.see(tip, at: Date())
    // before GitHub's run is told of, whose mend is told in the words of its own program
    if (try? answer(git(["cat-file", "-e", "\(tip):\(descriptionFile)"]), in: clone)) != nil {
      log(
        "\(name): left out, as its main has an \(descriptionFile), which onegate test-main looks at"
      )
      // what waits to be told names the gate that went
      known.undelivered = nil
      known.undeliveredNoEnd = nil
      known.undeliveredReads = nil
      return false
    }
    let resolved = try? answer(git(["show", "\(tip):Gate/Package.resolved"]), in: clone)
    let pinned = resolved.flatMap(oneGatePinned(in:))
    // before the pin is asked for, as a gate with none fails there and is to be told. GitHub's machines run Linux
    // alone: on macOS the gate of a repository with a workflow is run here, as one with none
    if GateSystem.current == .linux,
      let workflow = try? answer(git(["show", "\(tip):\(gateWorkflow)"]), in: clone)
    {
      try lookAtCI(of: name, tip: tip, workflow: workflow, &known)
      // a gate that names macOS alone has no gate reads
      guard let pinned, try systemsOfTheGateCall(workflow).contains(.linux) else { return false }
      return try judgeReadsWhenDue(name, tip: tip, pinned: pinned, busy: busy(), &known)
    }
    known.seeNoCI()
    guard let pinned else {
      log("\(name): left out, as its main has no Gate/ that pins OneGate")
      return false
    }
    if isOlder(pinned, than: oldestPin) {
      log("\(name): left out, as it pins OneGate \(pinned) and the background needs \(oldestPin)")
      return false
    }
    if known.owedNote == tip {
      // the steps are recorded, so this runs none
      let again = try test(
        [gate, "test", "--all", "--note"], of: name,
        in: try worktree(of: name, at: tip))
      if again.end == .exited(0) { known.owedNote = nil }
      log(
        "\(name): \(known.owedNote == nil ? "its pass is noted now" : "its pass is still not noted")"
      )
    }
    let busy = try busy()
    switch decision(for: known, busy: busy, at: Date()) {
    case .leave(let why):
      log("\(name): \(why)")
      return try judgeReadsWhenDue(name, tip: tip, pinned: pinned, busy: busy, &known)
    case .run(let why, let givesWay):
      log("\(name): \(why)")
      try run(name, tip: tip, givesWay: givesWay, &known)
      return true
    }
  }

  /// Reads what GitHub's runs of OneGate's workflow noted on main's commits, and runs nothing.
  private func lookAtCI(
    of name: String, tip: String, workflow: String, _ known: inout Known
  ) throws {
    let clone = self.clone(of: name)
    _ = try answer(
      git([
        "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--refmap=", "--prune", "origin",
        "+refs/notes/gate*:\(notesOfCI)*",
      ]), in: clone, stoppingAfter: 120)
    /// The commits a ref has a note on; none where origin has no such ref yet.
    func noted(_ ref: String) -> Set<String> {
      let list = (try? answer(git(["notes", "--ref=\(notesOfCI)\(ref)", "list"]), in: clone)) ?? ""
      return Set(
        list.split(separator: "\n").compactMap { $0.split(separator: " ").last.map(String.init) })
    }
    // the call's own systems: a comment that names one is no system GitHub runs
    let systems = try systemsOfTheGateCall(workflow)
    let passes = systems.map { noted("/\($0.rawValue.lowercased())") }
    let failures = noted("-failed")
    // back to the last that passed, so that a failure main left behind before this look is met too
    let commits = try answer(
      git(["rev-list", "--first-parent", "-n", "200", tip]), in: clone
    ).split(separator: "\n").map(String.init)
    func passed(_ commit: String) -> Bool {
      !passes.isEmpty && passes.allSatisfy { $0.contains(commit) }
    }
    let ended = newestEnd(of: commits, passed: passed, failed: failures.contains)
    // by the notes first, as a commit may pass and main move on between two looks
    let before = commits.first(where: passed) ?? known.lastPassed
    known.seeCI(ended, tip: tip, at: Date())
    let told = ci.contains("all") || ci.contains(name)
    let teller = told ? "" : ", which the machine whose schedule has --ci for it tells of"
    switch ended {
    case .passed(let commit)?:
      log("\(name): \(commit.prefix(12)) passed on GitHub's machines")
    case .failed(let commit)?:
      let text =
        (try? answer(git(["notes", "--ref=\(notesOfCI)-failed", "show", commit]), in: clone))
        ?? "its note cannot be read"
      let at = whatFailedOnCI(text)
      log("\(name): \(commit.prefix(12)) failed on GitHub's machines\(teller): \(at)")
      if told, known.isToTell(failureOnCI: at, at: Date()) {
        known.undelivered = Known.Undelivered(
          """
          GitHub's gate test --all on \(name)'s main at \(commit.prefix(12)) did not pass: \(at)
          Mend it before new work: gate test runs the steps that failed here, and what is no step's, as a package GitHub's \
          machine lacks, is mended in \(containerFile). Once the mend is on main, GitHub runs main again.
          The same failure is told again only after \(inWords(toldAgainAfter)).
          \(self.commits(of: name, since: before, to: commit))
          \(text)
          """, of: "GitHub's run: \(at)", replacing: known.undelivered)
      }
    case nil: break
    }
    guard let since = known.unendedOnCI else { return }
    log("\(name): \(tip.prefix(12)) has no end yet on GitHub's machines\(teller)")
    if told, known.isToTellOfNoEnd(at: Date()) {
      known.undeliveredNoEnd = Known.Undelivered(
        """
        GitHub ended no run of gate test --all on \(name)'s main since \(since.formatted(.iso8601)), its tip now \
        \(tip.prefix(12)), so nobody knows whether main passes.
        gh run list --workflow \((gateWorkflow as NSString).lastPathComponent) in the repository shows whether one began. The reason is in \(gateWorkflow), in the \
        organization's Actions settings, or in what it has left to spend, which the user alone can change.
        This is told again each time \(inWords(toldAgainAfter)) goes by until a run ends.
        """, of: "GitHub's run has no end", replacing: known.undeliveredNoEnd)
    }
  }

  private func judgeReadsWhenDue(
    _ name: String, tip: String, pinned: String, busy: String?, _ known: inout Known
  ) throws -> Bool {
    let gate = try answer(git(["rev-parse", "\(tip):Gate"]), in: clone(of: name))
    // strace is Linux's, and an older gate has no such command
    guard GateSystem.current == .linux, !isOlder(pinned, than: oldestPinThatReads), busy == nil,
      readsAreDue(for: known, gate: gate, at: Date())
    else { return false }
    try judgeReads(name, tip: tip, gate: gate, &known)
    return true
  }

  func run(_ name: String, tip: String, givesWay: Bool, _ known: inout Known) throws {
    // kept though this run is ended by a signal
    try write(known, of: name)
    let worktree = try worktree(of: name, at: tip)
    let (asked, systems) = try attempt(
      [gate, "systems"], in: worktree.path, environment: worktree.variables)
    // one that does not answer fails as the run does, and is told so
    if asked == .exited(0),
      !systems.split(whereSeparator: \.isWhitespace).contains(where: {
        $0 == GateSystem.current.rawValue
      })
    {
      log("\(name): its gate runs on \(systems) alone")
      _ = known.note(.notForThisSystem, of: tip, at: Date())
      return
    }
    let all = [gate, "test", "--all", "--note"] + (givesWay ? ["--give-way"] : [])
    let first = try test(all, of: name, in: worktree)
    if first.gaveWay { return }
    let end: RunEnd
    var failures: [Failure] = []
    var logs = [first.log]
    known.owedNote = first.end == .exited(passedWithNoNote) ? tip : nil
    if first.end == .exited(0) || known.owedNote != nil {
      end = .passed
      if known.owedNote != nil { log("\(name): it passed, and is noted at a later look") }
    } else if case .stopped(let seconds) = first.end {
      let bound = "its bound of \(seconds)s, where it was ended"
      failures = [Failure(key: bound, told: bound, printed: nil)]
      end = .failed(at: bound)
    } else {
      let failed = failure(of: first)
      failures = [failed]
      // gate test runs the steps that failed, and no other that passed; after a check, no step has run. A run that named
      // no step is run again too: a file that is not there and a docker that does not answer end it with the same exit
      // status, and docker may answer by then. Never with --note: a pass at the second run is left to chance, and GitHub
      // is not to take it as a pass
      let again =
        failed.key.hasPrefix("failed at ")
        ? [gate, "test"] : [gate, "test", "--all"] + (givesWay ? ["--give-way"] : [])
      let second = try test(again, of: name, in: worktree)
      if second.gaveWay { return }
      logs.append(second.log)
      if second.end == .exited(0) {
        end = .passedAtTheSecondRun(failed: failed.key)
      } else {
        let failedAgain = failure(of: second)
        failures.append(failedAgain)
        end = .failed(at: failedAgain.key)
      }
    }
    let text = message(
      of: end, failures: failures, name, tip: tip, since: known.lastPassed, logs: logs)
    if let failure = known.note(end, of: tip, at: Date()) {
      known.undelivered = Known.Undelivered(text, of: failure, replacing: known.undelivered)
    } else {
      log("\(name): \(end == .passed ? "passed" : "failed as it did before, so nobody is told")")
    }
  }

  func judgeReads(_ name: String, tip: String, gate tree: String, _ known: inout Known) throws {
    log("\(name): the reads of its steps are held against the files they open")
    let run = try test(
      [gate, "reads", "--give-way"], of: name,
      in: try worktree(of: name, at: tip))
    if run.gaveWay { return }
    let said = text(run.log)
    // from the first step's line on
    let found = said.range(
      of: #"(?m)^\S+ reads files its reads do not name"#, options: .regularExpression
    )
    .map { said[$0.lowerBound...] }
    let judged = run.end == .exited(0) || found != nil
    known.reads = Known.Reads(gate: tree, at: Date(), judged: judged)
    if run.end == .exited(0) {
      known.undeliveredReads = nil
      return
    }
    let told = """
      gate reads on \(name)'s main at \(tip.prefix(12)) ended with \(run.end). The commit's pass stands. \(judged
        ? "A path missing from a step's reads lets gate test skip the step when that file changes: add it."
        : "It did not hold every step's reads against the files the step opens, for the reason below, and is tried again in \(inWords(readsTriedAgainAfter)).")
      \(String(found ?? said.suffix(3000)).prefix(6000))
      All it printed: \(run.log)
      """
    // the steps and the paths they miss, without the times a run prints
    let failure =
      found.map { lines in
        "gate reads: "
          + lines.split(separator: "\n").filter {
            $0.hasPrefix("  ") || $0.contains(" reads files its reads do not name")
          }.joined(separator: "\n")
      } ?? "gate reads, not judged: \(whatFailed(run, saidIn: lastLineOfTheGate))"
    known.undeliveredReads = Known.Undelivered(
      told, of: failure, replacing: known.undeliveredReads)
  }

  private struct Tested {
    let end: End
    let log: String
    /// It ended for another run, or with the machine's SIGTERM, and is begun again at a later look.
    let gaveWay: Bool
  }

  /// What the gate's last lines say of its end, read by `saidIn`; where a signal, the machine or the bound ended it,
  /// what it printed last holds a time or a size, and the end alone is the same each time.
  private func whatFailed(_ run: Tested, saidIn: (String) -> String) -> String {
    switch run.end {
    case .exited(let status) where status <= 128: saidIn(text(run.log))
    case .exited, .signaled, .stopped: "no step it names, as it ended with \(run.end)"
    }
  }

  /// A run's failure, as it is kept and as its message tells it.
  struct Failure {
    /// What `RunEnd` keeps of it.
    let key: String
    let told: String
    /// The end of its output, where the gate ended by itself and named no step.
    let printed: String?
  }

  private func failure(of run: Tested) -> Failure {
    var printed: String?
    let key = whatFailed(run) { log in
      if stepsNamed(inEndOf: log) == nil { printed = endOfOutput(log) }
      return failureKey(inEndOf: log)
    }
    return Failure(key: key, told: printed == nil ? key : noStepNamed, printed: printed)
  }

  private func test(_ words: [String], of name: String, in worktree: Worktree) throws -> Tested {
    let at = Date().formatted(.iso8601.timeSeparator(.omitted))
    let stem =
      "\(folder)/logs/\(name)-\(at)-\(words.contains("--all") ? "all" : words.contains("reads") ? "reads" : "again")"
    // a second run begun in the same second keeps the first one's log
    var path = "\(stem).txt"
    var count = 1
    while FileManager.default.fileExists(atPath: path) {
      count += 1
      path = "\(stem)-\(count).txt"
    }
    log("\(name): \(words.joined(separator: " ")) began, its output in \(path)")
    let began = ContinuousClock.now
    let end = try Running(
      words, in: worktree.path, environment: worktree.variables, output: path,
      endingWithin: graceOfAGate
    ).wait(stoppingAfter: longestRun)
    log("\(name): it ended with \(end) after \((ContinuousClock.now - began).components.seconds)s")
    let gaveWay = words.contains("--give-way") && end == .exited(128 + SIGTERM)
    if gaveWay { log("\(name): it gave way, and is begun again at a later look") }
    return Tested(end: end, log: path, gaveWay: gaveWay)
  }

  /// Gives the gates it runs `openFilesOfARun` open files, or the hard limit where it is lower: launchd starts a job
  /// with 256, too few for tests that open many databases at once. A limit that is higher already is kept.
  private func raiseOpenFiles() {
    #if os(Linux)
      let files = __rlimit_resource_t(RLIMIT_NOFILE.rawValue)
    #else
      let files = RLIMIT_NOFILE
    #endif
    var limit = rlimit()
    guard unsafe getrlimit(files, &limit) == 0 else {
      log(unsafe "the open files' limit cannot be read: \(String(cString: strerror(errno)))")
      return
    }
    guard let raised = openFiles(raisedFrom: limit.rlim_cur, hard: limit.rlim_max) else {
      return log("the gates may open \(limit.rlim_cur) files, as this look was given")
    }
    let before = limit.rlim_cur
    limit.rlim_cur = raised
    if unsafe setrlimit(files, &limit) == 0 {
      log("the gates may open \(limit.rlim_cur) files, raised from \(before)")
    } else {
      log(
        unsafe "the gates may open \(before) files, as the limit could not be raised to \(limit.rlim_cur): "
          + "\(String(cString: strerror(errno)))")
    }
  }

  /// The soft limit of open files a look sets, nil where it keeps the one it has.
  func openFiles(raisedFrom soft: rlim_t, hard: rlim_t) -> rlim_t? {
    let wanted = rlim_t(openFilesOfARun)
    return soft < wanted ? min(wanted, hard) : nil
  }

  /// A worktree the background runs a gate in, and the variables git and the gate are run with there.
  struct Worktree {
    let path: String
    let variables: [String: String]
  }

  /// git's variables that keep the bytes as they are through each git-crypt filter of the clone (`git-crypt`, and
  /// `git-crypt-<key>` of a key with a name), which `git-crypt unlock` writes into the clone's config: it fails in a
  /// worktree, whose git folder holds no key. Its files there are as committed, the secrets in ciphertext, as on a
  /// machine with no key. None for a clone with no such filter.
  func gitCryptTurnedOff(in clone: String) throws -> [String: String] {
    let (end, listed) = try attempt(
      git(["config", "--name-only", "--get-regexp", #"^(filter|diff)\.git-crypt(-[^.]+)?\."#]),
      in: clone)
    // git config ends with 1 where no name matches
    if end == .exited(1) { return [:] }
    guard end == .exited(0) else {
      throw Refused("git config in \(clone) ended with \(end): \(listed)")
    }
    let turnedOff: [(String, String)] = listed.split(separator: "\n").compactMap { line in
      let name = String(line)
      if name.hasSuffix(".smudge") || name.hasSuffix(".clean") { return (name, "cat") }
      if name.hasSuffix(".required") { return (name, "false") }
      // diff's textconv would decrypt for git diff
      if name.hasSuffix(".textconv") { return (name, "cat") }
      return nil
    }
    var variables = ["GIT_CONFIG_COUNT": "\(turnedOff.count)"]
    for (number, (name, value)) in turnedOff.enumerated() {
      variables["GIT_CONFIG_KEY_\(number)"] = name
      variables["GIT_CONFIG_VALUE_\(number)"] = value
    }
    return variables
  }

  /// The worktree at the commit, with nothing in it but the commit's files and what git ignores, the builds.
  func worktree(of name: String, at commit: String) throws -> Worktree {
    let path = "\(folder)/worktrees/\(name)"
    let clone = self.clone(of: name)
    let variables = try gitCryptTurnedOff(in: clone)
    if !variables.isEmpty {
      log("\(name): its git-crypt files are ciphertext in its worktree, as no key is read there")
    }
    do {
      // without it git would look for a repository above
      guard FileManager.default.fileExists(atPath: "\(path)/.git") else {
        throw Refused("there is none")
      }
      _ = try answer(
        git(["reset", "--quiet", "--hard", commit]), in: path, environment: variables)
    } catch {
      try refuseIfInterrupted()
      // none yet, one a cleaner took away, one a killed git left locked, or one of a clone that was made again. git
      // worktree prune would forget the agents' worktrees on a drive that is away
      log("\(name): its worktree is made anew: \(error)")
      if FileManager.default.fileExists(atPath: path) {
        try FileManager.default.removeItem(atPath: path)
      }
      _ = try answer(
        git(["worktree", "add", "--quiet", "--force", "--detach", path, commit]), in: clone,
        environment: variables)
    }
    _ = try answer(git(["clean", "--quiet", "-ffd"]), in: path, environment: variables)
    return Worktree(path: path, variables: variables)
  }

  func message(
    of end: RunEnd, failures: [Failure], _ name: String, tip: String, since passed: String?,
    logs: [String]
  ) -> String {
    let failed = failures.map(\.told).joined(separator: "; run once more, it ended so: ")
    let namesNoStep = failures.last?.printed != nil
    let what: String
    let wanted: String
    switch end {
    case .passed, .notForThisSystem: return ""
    case .passedAtTheSecondRun:
      what =
        "\(failed), and the same files passed when \(namesNoStep ? "every step" : "those steps") ran once more"
      wanted =
        (namesNoStep
          ? "So what it printed last, below, is left to chance: docker, the network or the machine's load may be its "
            + "cause: find which. "
          : "So a step's end is left to chance, the machine's load or another run beside it: find which from the "
            + "output, and mend the test or what it waits for. ")
        + "The commit has no note of a pass, which a release of it needs: gate test --all --note gives it one."
    case .failed:
      what = failed
      wanted =
        "Mend it before new work: "
        + (namesNoStep
          ? "what it printed last, below, says what to mend, and gate test may pass all the same, as gate test --all "
            + "alone asks for some of it. "
          : "gate test runs those steps until they pass. ")
        + "Once the mend is on main, the background tries main again by itself."
    }
    return """
      The background's gate test --all on \(name)'s main at \(tip.prefix(12)) did not pass: \(what).
      \(wanted)
      The same failure is told again only after \(inWords(toldAgainAfter)).
      All it printed: \(logs.joined(separator: " and "))
      \(commits(of: name, since: passed, to: tip))\(printedLast(failures))
      """
  }

  /// What each run that named no step printed last, said once where both printed the same.
  private func printedLast(_ failures: [Failure]) -> String {
    if failures.count == 2, let printed = failures[0].printed, printed == failures[1].printed {
      return "\nBoth runs printed last:\n\(printed)"
    }
    return zip(["first", "second"], failures).compactMap { run, failure in
      failure.printed.map { "\nThe \(run) run printed last:\n\($0)" }
    }.joined()
  }

  private func commits(of name: String, since passed: String?, to tip: String) -> String {
    guard let passed else {
      return "No full pass was seen by the background before, so no commit can be named."
    }
    // a commit main left behind may be gone from the clone
    let list =
      (try? answer(
        git(["log", "--format=%h %s", "-n", "30", "\(passed)..\(tip)"]), in: clone(of: name)))
      ?? "git cannot list them"
    return "Commits since the last full pass, \(passed.prefix(12)), the newest first:\n\(list)"
  }

  /// Sends what is not sent yet, and tells the user of what nobody took in `alertAfter`.
  private func deliver(_ known: inout Known, of name: String) {
    sendTheUnsentAlert(&known.unsentAlert)
    for kept in [\Known.undelivered, \Known.undeliveredNoEnd, \Known.undeliveredReads] {
      guard let message = known[keyPath: kept] else { continue }
      if tried([tell, "--from", "OneGate", name, message.text]) {
        log("\(name): what is to be mended was told to its session")
        known[keyPath: kept] = nil
      } else {
        known[keyPath: kept]?.alerted = alerted(
          message,
          "\(name) 的背景 gate 有事要修，\(inChinese(alertAfter))內沒有 session 收下通知：\n\(message.text)")
      }
    }
    if let fault = known.fault {
      known.fault?.alerted = alerted(
        fault, "\(name) 的背景完整 gate 已經 \(inChinese(alertAfter))無法執行：\n\(fault.text)")
    }
  }

  private func alerted(_ message: Known.Undelivered, _ text: String) -> Bool {
    if message.alerted || Date().timeIntervalSince(message.since) < alertAfter {
      return message.alerted
    }
    return tried([alert, alertText(text)])
  }

  private func tried(_ program: [String]) -> Bool {
    do {
      let (end, text) = try attempt(program, stoppingAfter: 300)
      if end == .exited(0) { return true }
      log("\(program[0]) ended with \(end): \(text)")
    } catch {
      log("\(error)")
    }
    return false
  }

  /// A file with the time, written each minute from here on, the wait for another schedule's run on this machine too: a
  /// look may take hours.
  package func giveSigns() throws {
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let path = "\(folder)/\(signOfLife)"
    Thread.detachNewThread {
      while true {
        do {
          try Data("\(Int(Date().timeIntervalSince1970))".utf8).write(
            to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
          say(.failed("the sign of life is not written: \(error)"))
        }
        sleep(60)
      }
    }
  }

  /// Tells the user once when the other machine's schedule gave no sign for `silentAtMost`, or was not reached for as long,
  /// and again only after it was back. What goes wrong here is said, and keeps no repository from its run.
  func watch(at now: Date = Date()) {
    guard let watched else { return }
    let path = "\(folder)/known/.watched.json"
    var known = Watched()
    /// `known` written, or `unwritten` said with the error when it cannot be.
    func save(_ known: Watched, unwritten: String) {
      do {
        try JSONEncoder().encode(known).write(to: URL(fileURLWithPath: path), options: .atomic)
      } catch {
        log("\(path) is not written, \(unwritten): \(error)")
      }
    }
    if FileManager.default.fileExists(atPath: path) {
      do {
        known = try JSONDecoder().decode(
          Watched.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
      } catch {
        do {
          let kept = try keptAside(path)
          log(
            "\(path) cannot be read (\(error)), so it is kept as \(kept) and \(watched)'s schedule is watched anew: "
              + "a silence told before may be told again")
          known.unsentAlert = "\(watched) 的背景排程監看紀錄讀不了，已改名為 \(kept)，重新開始，之前通知過的沒有動靜可能再通知一次：\(error)"
        } catch {
          // written over below, it would be lost untold
          log(
            "\(path) cannot be read nor kept aside (\(error)), so \(watched)'s schedule is not watched in this look"
          )
          return
        }
        // written before the alert is tried, so that a look that ends then leaves it to be sent at the next
        save(known, unwritten: "before the alert, so a look that ends while it runs loses it")
      }
    }
    if known.unsentAlert != nil {
      sendTheUnsentAlert(&known.unsentAlert)
      // written as gone before the sign is read, so a look that ends while ssh or a silence's alert runs sends it once
      if known.unsentAlert == nil {
        save(
          known,
          unwritten:
            "after the alert went, so a look that ends before the next write sends it again")
      }
    }
    var sign: Date?
    do {
      // the same place in that machine's home; its output alone, as ssh may warn beside it
      let said = try answer(
        [
          ssh, "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", watched,
          "cat \(backgroundFolderInHome)/\(signOfLife)",
        ], stoppingAfter: 60)
      guard let seconds = Int(said) else { throw Refused("its sign of life is no time: \(said)") }
      sign = Date(timeIntervalSince1970: TimeInterval(seconds))
    } catch {
      log("\(watched): its sign of life was not read: \(error)")
    }
    if let why = known.whyStopped(sign: sign, at: now) {
      log("\(watched): its schedule is taken for stopped: \(why)")
      if !known.alerted {
        known.alerted = tried([
          alert, "\(watched) 的背景完整 gate 排程超過 \(inChinese(silentAtMost))沒有動靜，可能停了或連不上",
        ])
      }
    } else if sign != nil {
      log("\(watched): its schedule is at work")
      known.alerted = false
    }
    save(known, unwritten: "so an alert may come twice")
  }

  private func busy() throws -> String? {
    if !isEverBusy { return nil }
    // as the `gate` launcher starts each gate, from its repository's root, and as onegate runs a moved one's
    let program = gateProgram.replacing(".", with: #"\."#)
    let (end, found) = try attempt([
      "pgrep", "-f", "^(\(program)|([^ ]*/)?onegate) (test|reads)( |$)",
    ])
    let running = end == .exited(0) ? found.split(separator: "\n").count : 0
    var load = [0.0, 0.0]
    guard unsafe getloadavg(&load, 2) == 2 else { throw Refused("the system gives no load") }
    return whyBusy(
      gatesRunning: running, load: load[1], cores: ProcessInfo.processInfo.activeProcessorCount,
      freeMemory: try freeMemory())
  }

  func read(_ name: String) throws -> Known {
    let path = "\(folder)/known/\(name).json"
    guard FileManager.default.fileExists(atPath: path) else { return Known() }
    do {
      return try JSONDecoder().decode(
        Known.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    } catch {
      let kept = try keptAside(path)
      log(
        "\(name): \(path) cannot be read (\(error)), so it is kept as \(kept) and \(name) is looked at anew, from "
          + "nothing: a failure told before may be told again")
      var known = Known()
      known.unsentAlert = "\(name) 的背景 gate 紀錄讀不了，已改名為 \(kept)，從頭重新開始，之前通知過的失敗可能再通知一次：\(error)"
      // written before the alert is tried, so that a signal that ends the look then leaves it to be sent at the next
      try write(known, of: name)
      sendTheUnsentAlert(&known.unsentAlert)
      if known.unsentAlert == nil { try write(known, of: name) }
      return known
    }
  }

  /// A file that cannot be read, moved to a name of its own for a person to read, so that the look goes on from nothing
  /// and loses nothing: written over, it would be lost untold. Each such file keeps a name of its own, as one kept
  /// before stays.
  private func keptAside(_ path: String) throws -> String {
    let stamp = Date().formatted(
      .iso8601.year().month().day().time(includingFractionalSeconds: false)
    )
    .replacingOccurrences(of: ":", with: "")
    var kept = "\(path).unreadable-\(stamp)"
    var number = 1
    while FileManager.default.fileExists(atPath: kept) {
      number += 1
      kept = "\(path).unreadable-\(stamp)-\(number)"
    }
    try FileManager.default.moveItem(atPath: path, toPath: kept)
    return kept
  }

  /// Sends the alert and forgets it once it went; one that did not go is kept, to be sent at the next look.
  private func sendTheUnsentAlert(_ unsent: inout String?) {
    guard let text = unsent else { return }
    if tried([alert, text]) {
      unsent = nil
    } else {
      log("an alert to the user did not go, and is sent again at the next look: \(text)")
    }
  }

  func write(_ known: Known, of name: String) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(known).write(
      to: URL(fileURLWithPath: "\(folder)/known/\(name).json"), options: .atomic)
  }

  private func removeOldLogs(now: Date) throws {
    for name in try FileManager.default.contentsOfDirectory(atPath: "\(folder)/logs") {
      let path = "\(folder)/logs/\(name)"
      let made = try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date
      if let made, now.timeIntervalSince(made) > logsKept {
        try FileManager.default.removeItem(atPath: path)
      }
    }
  }

  /// What is not UTF-8 in a gate's output reads as marks.
  private func text(_ path: String) -> String {
    String(decoding: FileManager.default.contents(atPath: path) ?? Data(), as: UTF8.self)
  }

  private func log(_ text: String) { say(.passed(text)) }

  private func git(_ words: [String]) -> [String] { ["git"] + words }
}
