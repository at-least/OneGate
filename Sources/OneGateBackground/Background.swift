import Foundation
import OneGate

/// The background's folder in a machine's home, where `one-gate test-main` keeps what it knows and writes its sign of
/// life, which another machine's `--watch` reads there over ssh.
package let backgroundFolderInHome = ".cache/one-gate/test-main"
/// The file of the folder that holds the sign of life.
let signOfLife = "sign"

/// Runs `one-gate test --all` on the tip of origin's main of each repository of a folder that has a `one-gate.json` and
/// no longer the former program's description (`whyLeftOutForTheFormerDescription`), one at a time, in a worktree of its
/// own, whose records the repository's other checkouts read.
package struct Background: Sendable {
  let projects: String
  /// Where the worktrees, the logs and what is known of each repository are kept.
  let folder: String
  /// Delivers a text to a repository's session of the system whose gate it is about, as sessions are held on machines of
  /// both: `<tell> linux|macos --from one-gate <repository> <text>`.
  let tell: String
  /// The seconds that `tell` has for one message.
  var boundOfAMessage = 300
  /// Delivers a text to the user: `<alert> <text>`.
  let alert: String
  /// The seconds that `alert` has for one text.
  var boundOfAnAlert = 300
  /// The ssh name of the machine whose schedule this one watches.
  let watched: String?
  /// The clones that are not in the folder, each by its own folder's name.
  let outside: [String: String]
  /// The repositories whose runs on GitHub's machines this machine tells of, by name, or `all` that it has.
  let ci: Set<String>
  /// The program that runs a gate: the file of this one, so that the version that looks is the one that runs.
  let oneGate: String
  var ssh = "ssh"
  var say: @Sendable (Line) -> Void = OneGate.say
  /// Whether the machine is busy, as a test says it, in which the machine's own gates, load and memory have no say; nil
  /// where they tell it.
  var isBusyInATest: Bool?

  static var usage: String { OneGate.usage(of: "test-main") }

  /// Reads the program's words.
  package init(words arguments: [String], folder: String, oneGate: String) throws {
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
      guard path.hasPrefix("/"), isClone(path) else {
        throw Refused(
          "--repository takes a clone's folder, from the root, and \(path) is none: \(Self.usage)")
      }
      // it is told of, and kept, by its name alone
      guard outside[name] == nil, !isClone("\(projects)/\(name)") else {
        throw Refused(
          "--repository \(path) has the name of another repository, \(name): give one of them alone"
        )
      }
      outside[name] = path
    }
    self.projects = projects
    self.folder = folder
    self.oneGate = oneGate
    self.tell = tell[0]
    self.alert = alert[0]
    watched = given["--watch"]?.first
    self.outside = outside
    ci = Set(given["--ci", default: []])
  }

  private func clone(of name: String) -> String { outside[name] ?? "\(projects)/\(name)" }

  /// Looks at every repository, and again after each run, until none is to be run now.
  package func run() throws {
    // the line whose absence testMain's first one tells of, before a fetch or a folder's listing that may take long
    log(
      "one-gate test-main: its files are open, and it looks at the clones now, in "
        + ([projects] + outside.values.sorted()).joined(separator: ", "))
    if GateSystem.current != .linux, !ci.isEmpty {
      log(
        "--ci is passed over: GitHub's machines run Linux alone, and the background on Linux tells of their runs"
      )
    }
    for name in ["worktrees", "logs", "known"] {
      try FileManager.default.createDirectory(
        atPath: "\(folder)/\(name)", withIntermediateDirectories: true)
    }
    try removeOldLogs(in: "\(folder)/logs", now: Date())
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
    for name in names.sorted() where !ran.contains(name) && isClone(clone(of: name)) {
      try refuseIfInterrupted()
      var known = Known()
      let end: EndOfALook
      do {
        known = try read(name)
        end = try look(at: name, &known)
        if case .leftOut(.holdsBoth) = end {
          // it stands until somebody mends it, so it takes the place of an earlier fault, as of an origin that did not
          // answer, of which the user may have been told
          let why = "\(LeftOutForTheFormerDescription.holdsBoth)"
          if known.fault?.text != why { known.fault = Known.Undelivered(text: why, since: Date()) }
        } else {
          known.fault = nil
        }
      } catch {
        // as it was, so that the run is begun again
        try refuseIfInterrupted()
        log("\(name): not looked at: \(error)")
        known.fault = known.fault ?? Known.Undelivered(text: "\(error)", since: Date())
        end = .ranNothing
      }
      // before what may take minutes, so that a run that ended is not run again
      try write(known, of: name)
      try deliver(&known, of: name, messagesToo: !end.keepsItsMessages)
      try write(known, of: name)
      if end == .ran { return name }
    }
    return nil
  }

  private enum EndOfALook: Equatable {
    case ran
    case ranNothing
    case leftOut(LeftOutForTheFormerDescription)

    /// Where its main holds the former program's description its session is told nothing.
    var keepsItsMessages: Bool {
      if case .leftOut = self { true } else { false }
    }
  }

  private func look(at name: String, _ known: inout Known) throws -> EndOfALook {
    let clone = self.clone(of: name)
    if try answerWhereItPasses(git(["remote", "get-url", "origin"]), in: clone) == nil {
      log("\(name): left out, as it has no origin")
      return .ranNothing
    }
    let tip = try fetchedMain(in: clone, to: .ofTestMain)
    known.see(tip, at: Date())
    func has(_ path: String) throws -> Bool {
      try answerWhereItPasses(git(["cat-file", "-e", "\(tip):\(path)"]), in: clone) != nil
    }
    if let why = try whyLeftOutForTheFormerDescription(where: has) {
      log("\(name): left out, as \(why)")
      // its commands run nothing there before it has moved, and are told then
      for kept in Known.messages {
        guard let message = known[keyPath: kept] else { continue }
        let line = message.text.split(whereSeparator: \.isNewline).first ?? ""
        log(
          "\(name): what its session has not taken yet is kept until \(formerDescriptionFile) is gone from its main: \(line)"
        )
      }
      return .leftOut(why)
    }
    let isDescribed = try has(descriptionFile)
    // before the description is asked for, as a run with none fails there and is to be told. GitHub's machines run Linux
    // alone: on macOS the gate of a repository with a workflow is run here, as one with none
    if GateSystem.current == .linux,
      let workflow = try answerWhereItPasses(git(["show", "\(tip):\(gateWorkflow)"]), in: clone)
    {
      try lookAtCI(of: name, tip: tip, workflow: workflow, &known)
      // a gate that names macOS alone has no one-gate reads
      guard isDescribed, try systemsOfTheGateCall(workflow).contains(.linux) else {
        return .ranNothing
      }
      return try judgeReadsWhenDue(name, tip: tip, busy: busy(), &known)
    }
    known.seeNoCI()
    guard isDescribed else {
      log("\(name): left out, as its main has no \(descriptionFile)")
      return .ranNothing
    }
    if known.owedNote == tip {
      // no step runs where the pass is recorded, as it is but where git could not read HEAD or the record; where the
      // container's file fixes no Swift, every step runs once the image has another than the one that passed
      let again = try test(
        [oneGate, "test", "--all", "--note"], of: name,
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
      return try judgeReadsWhenDue(name, tip: tip, busy: busy, &known)
    case .wait(let what):
      if known.waitSaid != what { log("\(name): \(what)") }
      known.waitSaid = what
      return try judgeReadsWhenDue(name, tip: tip, busy: busy, &known)
    case .run(let why, let givesWay):
      log("\(name): \(why)")
      try run(name, tip: tip, givesWay: givesWay, &known)
      return .ran
    }
  }

  /// Reads what GitHub's runs of OneGate's workflow noted on main's commits, and runs nothing.
  private func lookAtCI(
    of name: String, tip: String, workflow: String, _ known: inout Known
  ) throws {
    // the call's own systems: a comment that names one is no system GitHub runs
    let notes = try MainsNotes(
      fetchedInto: clone(of: name), to: .ofTestMain,
      // a failure whose note git does not give is told all the same, in the note's place that it cannot be read
      refused: { _ in })
    let ends = try notes.onGitHub(running: systemsOfTheGateCall(workflow), tip: tip)
    // by the notes first, as a commit may pass and main move on between two looks
    let before = ends.lastPassed ?? known.lastPassed
    known.seeCI(ends.ended, tip: tip, at: Date())
    let told = ci.contains("all") || ci.contains(name)
    let teller = told ? "" : ", which the machine whose schedule has --ci for it tells of"
    switch ends.ended {
    case .passed(let commit)?:
      log("\(name): \(commit.prefix(12)) passed on GitHub's machines")
    case .failed(let commit)?:
      let text = ends.noteOfTheFailure(commit)
      let at = whatFailedOnCI(text)
      log("\(name): \(commit.prefix(12)) failed on GitHub's machines\(teller): \(at)")
      if told, known.isToTell(failureOnCI: at, at: Date()) {
        known.undelivered = Known.Undelivered(
          """
          GitHub's one-gate test --all on \(name)'s main at \(commit.prefix(12)) did not pass: \(at)
          Mend it before new work: one-gate test runs the steps that failed here, and what is no step's, as a package GitHub's \
          machine lacks, is mended in \(containerFile). Once the mend is on main, GitHub runs main again.
          The same failure is told again only after \(inWords(toldAgainAfter)).
          \(commits(of: name, since: before, to: commit))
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
        GitHub ended no run of one-gate test --all on \(name)'s main since \(since.formatted(.iso8601)), its tip now \
        \(tip.prefix(12)), so nobody knows whether main passes.
        gh run list --workflow \((gateWorkflow as NSString).lastPathComponent) in the repository shows whether one began. The reason is in \(gateWorkflow), in the \
        organization's Actions settings, or in what it has left to spend, which the user alone can change.
        This is told again each time \(inWords(toldAgainAfter)) goes by until a run ends.
        """, of: "GitHub's run has no end", replacing: known.undeliveredNoEnd)
    }
  }

  private func judgeReadsWhenDue(
    _ name: String, tip: String, busy: String?, _ known: inout Known
  ) throws -> EndOfALook {
    let description = try answer(
      git(["rev-parse", "\(tip):\(descriptionFile)"]), in: clone(of: name))
    // strace is Linux's
    guard GateSystem.current == .linux, busy == nil,
      readsAreDue(for: known, gate: description, at: Date())
    else { return .ranNothing }
    try judgeReads(name, tip: tip, gate: description, &known)
    return .ran
  }

  func run(_ name: String, tip: String, givesWay: Bool, _ known: inout Known) throws {
    // kept though this run is ended by a signal
    try write(known, of: name)
    let worktree = try worktree(of: name, at: tip)
    let (asked, systems, _) = try attemptWithErrorsApart(
      [oneGate, "systems"], in: worktree.path,
      environment: .ofThisProcess(adding: worktree.variables))
    // before a gate is said to have begun
    try refuseIfInterrupted()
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
    guard
      let run = try wholeRun(
        by: oneGate, recordBefore: RecordBefore(in: worktree.path), givesWay: givesWay,
        firstEnded: { known.owedNote = $0 ? tip : nil },
        { try test($0, of: name, in: worktree, adding: $1) })
    else { return }
    let end = run.end
    if run.isNotNoted { log("\(name): it passed, and is noted at a later look") }
    let text = message(
      of: run,
      by: ToldBy(
        run: "The background's one-gate test --all on \(name)'s main at \(tip.prefix(12))",
        onceMended: "the background tries main again by itself", inPlaceOfAMend: nil,
        whatGivesAPass: "one-gate test --all --note gives it one.",
        also: "The same failure is told again only after \(inWords(toldAgainAfter)).",
        readFrom: .itsTop),
      commits: commits(of: name, since: known.lastPassed, to: tip))
    if let failure = known.note(end, of: tip, at: Date()) {
      known.undelivered = Known.Undelivered(text, of: failure, replacing: known.undelivered)
    } else {
      log("\(name): \(end == .passed ? "passed" : "failed as it did before, so nobody is told")")
    }
  }

  func judgeReads(_ name: String, tip: String, gate tree: String, _ known: inout Known) throws {
    log("\(name): the reads of its steps are held against the files they open")
    let run = try test(
      [oneGate, "reads", "--give-way"], of: name,
      in: try worktree(of: name, at: tip))
    if run.gaveWay { return }
    let said = String(
      decoding: FileManager.default.contents(atPath: run.log) ?? Data(), as: UTF8.self)
    // from the first step's line on
    let found = said.range(
      of: #"(?m)^\S+ reads files its reads do not name"#, options: .regularExpression
    )
    .map { said[$0.lowerBound...] }
    let judged = run.end == .exited(0) || found != nil
    known.reads = ReadsLook(gate: tree, at: Date(), judged: judged)
    if run.end == .exited(0) {
      known.undeliveredReads = nil
      return
    }
    let shown =
      found.map { cutWithoutKeys(String($0), to: .firstCharacters(6000)) }
      ?? cutWithoutKeys(said, to: .lastCharacters(3000))
    let told = """
      one-gate reads on \(name)'s main at \(tip.prefix(12)) ended with \(run.end). The commit's pass stands. \(judged
        ? "A path missing from a step's reads lets one-gate test skip the step when that file changes: add it."
        : "It did not hold every step's reads against the files the step opens, for the reason below, and is tried again in \(inWords(readsTriedAgainAfter)).")
      \(shown.text)
      \(lineOfTheFiles([run.log]))
      """
    // the steps and the paths they miss, without the times a run prints
    let failure =
      found.map { lines in
        "one-gate reads: "
          + lines.split(separator: "\n").filter {
            $0.hasPrefix("  ") || $0.contains(" reads files its reads do not name")
          }.joined(separator: "\n")
      } ?? "one-gate reads, not judged: \(whatFailed(run) { _ in lastLineOfTheGate(said) })"
    known.undeliveredReads = Known.Undelivered(
      told, of: failure, replacing: known.undeliveredReads)
  }

  private func test(
    _ words: [String], of name: String, in worktree: Worktree,
    adding variables: [String: String] = [:]
  ) throws -> GateRun {
    try runOfAGate(
      words, of: name, in: worktree.path,
      environment: worktree.variables.merging(variables) { $1 }, logs: "\(folder)/logs", say: say)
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
    let (end, listed, errors) = try attemptWithErrorsApart(
      git(["config", "--name-only", "--get-regexp", #"^(filter|diff)\.git-crypt(-[^.]+)?\."#]),
      in: clone)
    // git config ends with 1 where no name matches
    if end == .exited(1) { return [:] }
    guard end == .exited(0) else {
      throw Refused("git config in \(clone) ended with \(end): \(errors)")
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

  /// The folder that holds the objects, branches and notes of a clone, which each of its worktrees shares.
  private func gitFolder(of place: String) throws -> String {
    try answer(
      git(["rev-parse", "--path-format=absolute", "--git-common-dir"]), in: place)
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
      // one of another clone, as each is once the clones moved to another folder, would leave its gate's records in that
      // clone's git folder
      let ofTheWorktree = try gitFolder(of: path)
      let ofTheClone = try gitFolder(of: clone)
      guard ofTheWorktree == ofTheClone else {
        throw Refused("it is a worktree of \(ofTheWorktree), and \(name)'s clone is \(ofTheClone)")
      }
      _ = try answer(
        git(["reset", "--quiet", "--hard", commit]), in: path,
        environment: .ofThisProcess(adding: variables))
    } catch {
      try refuseIfInterrupted()
      // none yet, one a cleaner took away, one a killed git left locked, or one of another clone or of one that was made
      // again. git worktree prune would forget the agents' worktrees on a drive that is away
      log("\(name): its worktree is made anew: \(error)")
      if FileManager.default.fileExists(atPath: path) {
        try FileManager.default.removeItem(atPath: path)
      }
      _ = try answer(
        git(["worktree", "add", "--quiet", "--force", "--detach", path, commit]), in: clone,
        environment: .ofThisProcess(adding: variables))
    }
    _ = try answer(
      git(["clean", "--quiet", "-ffd"]), in: path, environment: .ofThisProcess(adding: variables))
    return Worktree(path: path, variables: variables)
  }

  private func commits(of name: String, since passed: String?, to tip: String) -> String {
    commitsSaid(
      since: passed, to: tip, in: clone(of: name),
      none: "No full pass was seen by the background before, so no commit can be named.")
  }

  /// Sends what is not sent yet, and tells the user of what nobody took in `alertAfter`, and at once of what its session
  /// may have taken and may not, which is not sent again.
  private func deliver(_ known: inout Known, of name: String, messagesToo: Bool) throws {
    sendTheUnsentAlert(&known.unsentAlert)
    for kept in Known.messages where messagesToo {
      guard var message = known[keyPath: kept] else { continue }
      known[keyPath: kept] = nil
      // written before it is sent, as this program may be killed, or the machine go down, while the message is under way
      let underWay = Known.MaybeTaken(
        text: message.text, why: "one-gate test-main was ended while \(tell) ran")
      try write(known.keeping(underWay), of: name)
      switch told(message, of: name) {
      case .taken: break
      case .notKnown(let why):
        let maybeTaken = Known.MaybeTaken(
          text: message.text, why: cutWithoutKeys(why, to: .lastCharacters(1000)).text)
        if let dropped = known.keep(maybeTaken) {
          let line = dropped.text.split(whereSeparator: \.isNewline).first ?? ""
          log(
            "\(name): the user was not told that it is not known whether its session took a message, and will not be, as "
              + "\(Known.maybeTakenAtMost) later ones wait for \(alert): the message began: \(line)"
          )
        }
      case .notSent:
        message.alerted = alerted(
          message,
          "\(name) 的背景 gate 有事要修，\(inChinese(alertAfter))內沒有 session 收下通知：\n\(message.text)")
        known[keyPath: kept] = message
      }
    }
    // two one after the other: its program fails whatever the text is, as with no network, and may take long for each
    var refusedInARow = 0
    trying: for message in known.maybeTakenInTurn {
      switch tried([alert, alertText(textOfNotKnown(message.text, of: name, message.why))]) {
      case .went:
        log(
          "\(name): the user is told that it is not known whether its session took a message: \(message.why)"
        )
        known.dropTheMaybeTaken(message)
        refusedInARow = 0
        // written before the next is tried, as this program may be killed while that is under way
        try write(known, of: name)
      // for what this text holds, it may be, so that the next may go, and the next look begins with another
      case .refused:
        known.putBehindTheOthers(message)
        try write(known, of: name)
        refusedInARow += 1
        if refusedInARow == 2 { break trying }
      // the next would wait for the same program, as long again, or not start it either
      case .noAnswer: break trying
      }
    }
    if let fault = known.fault {
      known.fault?.alerted = alerted(
        fault, "\(name) 的背景完整 gate 已經 \(inChinese(alertAfter))無法執行：\n\(fault.text)")
    }
  }

  /// The message sent to its session, and what is known of it then.
  private func told(_ message: Known.Undelivered, of name: String) -> ToldASession {
    let system = GateSystem.current.rawValue.lowercased()
    let words = [tell, system, "--from", "one-gate", name, message.text].map(withoutKeys)
    let end = ToldASession(by: words, stoppingAfter: boundOfAMessage)
    switch end {
    case .taken: log("\(name): what is to be mended was told to its session")
    case .notSent(let why):
      // what a signal kept from its start is sent at the next look, as any other
      if !isInterrupted {
        log("\(name): nothing was sent to its session, and it is at the next look: \(why)")
      }
    case .notKnown(let why):
      let line = message.text.split(whereSeparator: \.isNewline).first ?? ""
      log(
        "\(name): whether its session took what it was told is not known, so it is not sent again, and the user is told "
          + "to look: \(why)\nthe message began: \(line)")
    }
    return end
  }

  private func alerted(_ message: Known.Undelivered, _ text: String) -> Bool {
    if message.alerted || Date().timeIntervalSince(message.since) < alertAfter {
      return message.alerted
    }
    return tried([alert, alertText(text)]) == .went
  }

  /// What an alert to the user came to.
  private enum Alerted {
    case went
    /// Its program ended by itself, and not with 0.
    case refused
    /// Its program came to its bound, did not start, or was kept from its end by a signal to this process.
    case noAnswer
  }

  /// Gives the program that tells the user its message, in which a key, as what a gate printed may hold one, is told by its
  /// kind.
  private func tried(_ program: [String]) -> Alerted {
    do {
      let (end, text) = try attempt(program.map(withoutKeys), stoppingAfter: boundOfAnAlert)
      if end == .exited(0) { return .went }
      log("\(program[0]) ended with \(end): \(text.asOneLog)")
      if case .stopped = end { return .noAnswer }
      return .refused
    } catch {
      // what a signal ended or kept from its start is tried at the next look
      if !isInterrupted { log("\(error)") }
      return .noAnswer
    }
  }

  /// A file with the time, written each minute from here on, the wait for another schedule's run on this machine too: a
  /// look may take hours.
  package func giveSigns() throws {
    try FileManager.default.createDirectory(
      atPath: folder, withIntermediateDirectories: true)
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
      // a signal says nothing of that machine
      if isInterrupted { return }
      log("\(watched): its sign of life was not read: \(error)")
    }
    if let why = known.whyStopped(sign: sign, at: now) {
      log("\(watched): its schedule is taken for stopped: \(why)")
      if !known.alerted {
        known.alerted =
          tried([
            alert,
            "\(watched) 的背景完整 gate 排程超過 \(inChinese(silentAtMost))沒有動靜，可能停了、連不上，或卡在開檔。"
              + "如果是 Mac，先看它的螢幕上有沒有等人回答的權限視窗；都沒有，再看它的排程紀錄最後一行",
          ]) == .went
      }
    } else if sign != nil {
      log("\(watched): its schedule is at work")
      known.alerted = false
    }
    save(known, unwritten: "so an alert may come twice")
  }

  private func busy() throws -> String? {
    if let isBusyInATest { return isBusyInATest ? "a test says that it is" : nil }
    let running = try gatesRunning().count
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
    if tried([alert, text]) == .went {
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

  private func log(_ text: String) { say(.passed(text)) }
}
