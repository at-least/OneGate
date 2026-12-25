import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let bothSystems = describedGate(describedStep("unit", "true"))
private let linuxAlone = describedGate(describedStep("unit", "true"), systems: ["linux"])
private let hour: TimeInterval = 3600
/// When `App.pass` notes a pass, long before the test's other notes.
private let passedAt = Date(timeIntervalSince1970: 1_797_000_000)

/// The repository `app` as origin has it and a clone of it, `clones/app`, in a folder of the test's own.
private struct App {
  let folder: String
  var origin: String { "\(folder)/repository" }
  var clone: String { "\(folder)/clones/app" }

  func tip() throws -> String { try gitAnswer(["rev-parse", "main"], in: origin) }

  /// As another machine or GitHub's run leaves it on origin, at `time`.
  func note(
    _ text: String, in ref: String, on commit: String = "main", at time: Date = Date()
  ) throws {
    try run(
      [
        "env", "GIT_COMMITTER_DATE=\(Int(time.timeIntervalSince1970)) +0000", "git", "-C", origin,
        "-c",
        "user.name=gate", "-c", "user.email=gate@example.com", "notes", "--ref=\(ref)", "add",
        "--force",
        "-m", text, commit,
      ], output: .ofThisProcess, errors: .ofThisProcess)
  }

  func pass(on system: String, of commit: String = "main", at time: Date = passedAt) throws {
    try note("\(system), Swift 6: src", in: "gate/\(system.lowercased())", on: commit, at: time)
  }

  /// As a machine of one's own leaves it.
  func failure(on system: String, at step: String, of commit: String = "main") throws {
    try note(
      "-- \(system)\n\(FailureNote.ofAMachine)0.42.0\ngate: failed at \(step)", in: "gate-failed",
      on: commit)
  }

  /// A commit pushed to main, made `ago` seconds before now.
  @discardableResult
  func push(_ files: [String: String], ago: TimeInterval = 0, amending: Bool = false) throws
    -> String
  {
    try write(files, in: origin)
    try git(["add", "--all"], in: origin)
    let at = "\(Int(Date().timeIntervalSince1970 - ago)) +0000"
    try run(
      [
        "env", "GIT_COMMITTER_DATE=\(at)", "git", "-C", origin, "-c", "user.name=gate", "-c",
        "user.email=gate@example.com", "commit", "--quiet", "--allow-empty", "-m", "a commit",
      ] + (amending ? ["--amend"] : []), output: .ofThisProcess, errors: .ofThisProcess)
    return try tip()
  }

  /// Main fast-forwarded to a branch from the commit before its tip that had merged main: that tip, whose clock was
  /// behind, is the merge's second parent.
  func landABranchThatMergedMain() throws {
    try git(["checkout", "--quiet", "-b", "work", "main~1"], in: origin)
    try git(["commit", "--quiet", "--allow-empty", "-m", "work"], in: origin)
    try git(["merge", "--quiet", "--no-ff", "-m", "merge main", "main"], in: origin)
    try git(["checkout", "--quiet", "main"], in: origin)
    try git(["merge", "--quiet", "--ff-only", "work"], in: origin)
  }

  /// What `one-gate due` prints, says and ends with.
  func due(_ words: String..., at now: Date = Date()) throws -> (
    lines: [String], said: [String], status: Int32
  ) {
    var (lines, said): ([String], [String]) = ([], [])
    let words = words.isEmpty ? ["--each", "\(folder)/clones"] : words
    let status = try sayWhatIsDue(words, from: folder, now: now) { line in
      switch line {
      case .passed(let text): lines.append(text)
      case .failed(let text): said.append(text)
      }
    }
    return (lines, said, status)
  }

  /// The line of a failure on a machine of one's own, as it is printed.
  func failed(on system: String, at step: String, of commit: String) -> String {
    #"{"commit":"\#(commit)","failedOnOwnMachine":"failed at \#(step)","origin":"\#(origin)","repository":"app","system":"\#(system)"}"#
  }

  /// The line of a commit whose runs decided nothing, as it is printed.
  func undecided(on system: String, _ last: String, of commit: String) -> String {
    #"{"commit":"\#(commit)","origin":"\#(origin)","repository":"app","system":"\#(system)","undecidedOnOwnMachine":"\#(last)"}"#
  }

  /// The line of a run of `one-gate reads`, as it is printed.
  func reads(of commit: String) -> String {
    #"{"commit":"\#(commit)","origin":"\#(origin)","repository":"app","run":"one-gate reads --note","system":"Linux"}"#
  }

  /// A look at the reads of a commit as `one-gate reads --note` leaves it on origin.
  func look(of commit: String = "main", judged: Bool = true, at time: Date) throws {
    let gate = try gitAnswer(["rev-parse", "\(commit):one-gate.json"], in: origin)
    try note(
      try ReadsLook(gate: gate, at: time, judged: judged).line(), in: "gate-reads", on: commit)
  }

  /// As a busy main moves on by many commits, whose files are the tip's.
  func pushMany(_ count: Int) throws {
    let commits = (1...count).map { number in
      "commit refs/heads/main\ncommitter gate <gate@example.com> \(Int(Date().timeIntervalSince1970)) +0000\n"
        + "data 1\nx\n" + (number == 1 ? "from refs/heads/main^0\n" : "")
    }
    try write(["commits": commits.joined()], in: folder)
    try run(
      [
        "sh", "-c", "git -C \"$1\" fast-import --quiet <\"$2\"", "sh", origin, "\(folder)/commits",
      ], output: .ofThisProcess, errors: .ofThisProcess)
  }

  /// The line of a run of the whole gate at main's tip, as it is printed; `lastPassed` was noted at `time`.
  func wholeGate(
    on system: String, lastPassed: String? = nil, at time: Date = passedAt
  ) throws -> String {
    let last =
      lastPassed.map { #""lastPassed":"\#($0)","lastPassedAt":"\#(time.formatted(.iso8601))""# }
      ?? #""lastPassed":"none""#
    return
      #"{"commit":"\#(try tip())",\#(last),"origin":"\#(origin)","repository":"app","run":"one-gate test --all --note --unattended","system":"\#(system)"}"#
  }
}

private func withApp(_ files: [String: String], _ work: (App) throws -> Void) throws {
  try inRepository(["src/a": "1"].merging(files) { $1 }) { origin in
    let app = App(folder: URL(fileURLWithPath: origin).deletingLastPathComponent().path)
    try git(["clone", "--quiet", origin, app.clone], in: app.folder)
    try work(app)
  }
}

@Test func mainsTipIsDueOnEachSystemOfItsGateAndNothingOfTheCloneMoves() throws {
  try withApp(["one-gate.json": bothSystems]) { app in
    try write(["src/a": "an agent's work"], in: app.clone)
    let seenByAgents = try gitAnswer(["rev-parse", "origin/main"], in: app.clone)
    try app.push(["src/a": "2"])
    let look = try app.due()
    #expect(look.lines == [try app.wholeGate(on: "Linux"), try app.wholeGate(on: "macOS")])
    #expect(look.status == 0)
    #expect(look.said.count == 1, "\(look.said)")
    #expect(look.said.first?.contains("app: main is at \(try app.tip().prefix(12)); ") == true)
    #expect(try gitAnswer(["rev-parse", "origin/main"], in: app.clone) == seenByAgents)
    #expect(try gitAnswer(["rev-parse", "main"], in: app.clone) == seenByAgents)
    #expect(try gitAnswer(["status", "--porcelain"], in: app.clone) == " M src/a")
    // nothing was kept, so the next look says the same
    #expect(try app.due().lines == look.lines)
  }
}

@Test func aCommitThatPassedOrFailedOnASystemIsNotDueThereUntilMainMoves() throws {
  try withApp(["one-gate.json": bothSystems]) { app in
    try app.pass(on: "Linux")
    try app.note("-- macOS\ngate: failed at src/unit", in: "gate-failed")
    let first = try app.tip()
    let failed = app.failed(on: "macOS", at: "src/unit", of: first)
    // beside the reads, which a pass on Linux makes due
    let look = try app.due()
    #expect(look.lines == [failed, app.reads(of: first)])
    let said = try #require(look.said.first)
    #expect(said.contains("the whole gate on Linux is left out, as it passed"), "\(said)")
    #expect(
      said.contains(
        "the whole gate on macOS is left out until main moves or it is run by hand, as it failed: failed at src/unit"
      ),
      "\(said)")
    try app.push(["src/a": "2"])
    #expect(
      try app.due().lines == [
        try app.wholeGate(on: "Linux", lastPassed: first), failed, try app.wholeGate(on: "macOS"),
        app.reads(of: first),
      ])
  }
}

/// The one message of a night may be lost, so a failure is printed until it is over, as GitHub's is.
@Test func aFailureOnAMachineOfOnesOwnIsPrintedAtEachLookUntilThatCommitPassed() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    try app.failure(on: "Linux", at: "src/unit")
    let failed = app.failed(on: "Linux", at: "src/unit", of: try app.tip())
    let look = try app.due()
    #expect(look.lines == [failed])
    #expect(
      look.said.first?.contains("; \(try app.tip().prefix(12)) failed on Linux; ") == true,
      "\(look.said)")
    #expect(try app.due().lines == [failed])
    try app.pass(on: "Linux")
    #expect(
      try app.due().lines == [app.reads(of: try app.tip())])
  }
}

@Test func aFailureOnAMachineOfOnesOwnIsPrintedUntilALaterCommitEndedOnThatSystem() throws {
  try withApp(["one-gate.json": bothSystems]) { app in
    try app.failure(on: "macOS", at: "src/unit")
    let older = app.failed(on: "macOS", at: "src/unit", of: try app.tip())
    // main moved on, and the end of its tip on the other system is none on this one
    try app.push(["src/a": "2"])
    try app.failure(on: "Linux", at: "src/slow")
    let onLinux = app.failed(on: "Linux", at: "src/slow", of: try app.tip())
    #expect(try app.due().lines == [onLinux, older, try app.wholeGate(on: "macOS")])

    try app.push(["src/a": "3"])
    try app.failure(on: "macOS", at: "src/other")
    let newer = app.failed(on: "macOS", at: "src/other", of: try app.tip())
    #expect(try app.due().lines == [onLinux, try app.wholeGate(on: "Linux"), newer])

    let passed = try app.push(["src/a": "4"])
    try app.pass(on: "macOS")
    try app.push(["src/a": "5"])
    #expect(
      try app.due().lines == [
        onLinux, try app.wholeGate(on: "Linux"), try app.wholeGate(on: "macOS", lastPassed: passed),
      ])
  }
}

/// A landing makes main's tip from before a second parent, which stays the newest commit with an end.
@Test func anEndOnATipOfMainThatIsASecondParentNowIsTheNewest() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    try app.failure(on: "Linux", at: "src/unit")
    let passed = try app.push(["src/a": "2"], ago: hour)
    try app.pass(on: "Linux")
    try app.landABranchThatMergedMain()
    #expect(
      try app.due().lines == [
        try app.wholeGate(on: "Linux", lastPassed: passed), app.reads(of: passed),
      ])
  }
  try withApp(["one-gate.json": linuxAlone]) { app in
    let passed = try app.tip()
    try app.pass(on: "Linux")
    let tip = try app.push(["src/a": "2"], ago: hour)
    try app.failure(on: "Linux", at: "src/unit")
    try app.landABranchThatMergedMain()
    let failed = app.failed(on: "Linux", at: "src/unit", of: tip)
    #expect(
      try app.due().lines == [
        failed, try app.wholeGate(on: "Linux", lastPassed: passed), app.reads(of: passed),
      ])
    try app.pass(on: "Linux")
    #expect(!(try app.due().lines.contains(failed)))
  }
}

/// A busy main has hundreds of commits in a day, after which `none` would be said of a machine that had no room since.
@Test func aPassIsNamedHoweverManyCommitsCameAfterIt() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    let passed = try app.tip()
    try app.pass(on: "Linux")
    // more than any look at the notes of the last commits reads
    try app.pushMany(commitsLookedBack + 1)
    let run = try app.wholeGate(on: "Linux", lastPassed: passed)
    #expect(try app.due().lines == [run, app.reads(of: passed)])
    // nor is its look forgotten, which would be due each night
    try app.look(of: passed, at: Date())
    #expect(try app.due().lines == [run])
  }
}

/// A repository whose workflow is gone has GitHub's failures still, which are none of a machine of one's own.
@Test func aFailureGitHubNotedIsNotPrintedAsOneOfAMachineOfOnesOwn() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    try app.failure(on: "Linux", at: "src/older")
    try app.push(["src/a": "2"])
    try app.note(
      "https://github.com/o/app/actions/runs/7\n-- Linux\ngate: failed at src/unit",
      in: "gate-failed")
    let said = "\(try app.tip().prefix(12)) failed on Linux on GitHub's machines"
    try app.push(["src/a": "3"])
    let look = try app.due()
    // it is an end all the same, so the failure before it is over
    #expect(look.lines == [try app.wholeGate(on: "Linux")])
    #expect(look.said.first?.contains(said) == true, "\(look.said)")
  }
}

/// A machine that never has room for a gate lets none begin for nights, which only the age of the last pass shows. The
/// commit of the notes that spreads their names over folders moves each, and is when none was noted.
@Test func aRunSaysTheLastPassAndWhenItWasNotedWhereverGitKeepsTheNote() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    #expect(try app.due().lines == [try app.wholeGate(on: "Linux")])
    try app.pass(on: "Linux", at: passedAt.addingTimeInterval(-hour))
    let passed = try app.push(["src/a": "2"])
    try app.pass(on: "Linux")
    try app.push(["src/a": "3"])
    // the reads, of a look that holds, are none of what is due here
    try app.look(of: passed, at: Date())
    let sinceThen = try app.wholeGate(on: "Linux", lastPassed: passed)
    #expect(try app.due().lines == [sinceThen])

    func path(of commit: String) throws -> String? {
      try gitAnswer(["ls-tree", "-r", "--name-only", "refs/notes/gate/linux"], in: app.origin)
        .split(separator: "\n").map(String.init)
        .first { $0.replacingOccurrences(of: "/", with: "") == commit }
    }
    #expect(try path(of: passed) == passed)
    // the same note on many ids, of nothing the repository holds, until git spreads the names over folders
    let copies = (0x100..<0x200).map { number in
      "\(passed) \(String(number, radix: 16).dropFirst())\(String(repeating: "0", count: 38))\n"
        + "\(passed) \(String(number, radix: 16).dropFirst())\(String(repeating: "1", count: 38))\n"
    }
    try write(["copies": copies.joined()], in: app.folder)
    try run(
      [
        "sh", "-c",
        "git -C \"$1\" -c user.name=gate -c user.email=gate@example.com notes --ref=gate/linux copy --stdin < \"$2\"",
        "sh", app.origin, "\(app.folder)/copies",
      ], output: .ofThisProcess, errors: .ofThisProcess)
    #expect(try path(of: passed) == "\(passed.prefix(2))/\(passed.dropFirst(2))")
    #expect(try app.due().lines == [sinceThen])

    // one added once the names are spread
    let last = try app.push(["src/a": "4"])
    try app.pass(on: "Linux")
    #expect(try path(of: last)?.contains("/") == true)
    try app.push(["src/a": "5"])
    #expect(try app.due().lines == [try app.wholeGate(on: "Linux", lastPassed: last)])

    // the same commit passed again, by a newer Swift or OneGate
    let again = passedAt.addingTimeInterval(2 * hour)
    try app.note("Linux, Swift 7: src", in: "gate/linux", on: last, at: again)
    #expect(
      try app.due().lines == [try app.wholeGate(on: "Linux", lastPassed: last, at: again)])
  }
}

/// The rule for a test that fails now and then, and for a machine that failed the run: the commit is run once more on a
/// later night, and then no more.
@Test func aCommitWhoseRunDecidedNothingIsDueOnceMoreAndThenLeft() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    let once = "2026-12-21T19:00:00Z failed at src/unit"
    try app.note(once, in: "gate-undecided/linux")
    #expect(try app.due().lines == [try app.wholeGate(on: "Linux")])
    try app.note("\(once)\n2026-12-22T19:00:00Z failed at src/unit", in: "gate-undecided/linux")
    let look = try app.due()
    let undecided = app.undecided(on: "Linux", "failed at src/unit", of: try app.tip())
    #expect(look.lines == [undecided])
    #expect(
      look.said.first?.contains(
        "; 2 runs of \(try app.tip().prefix(12)) on Linux decided nothing; ") == true,
      "\(look.said)")
    #expect(try app.due().lines == [undecided])
    #expect(
      look.said.first?.contains("as 2 runs decided nothing, the last so: failed at src/unit")
        == true,
      "\(look.said)")
    try app.push(["src/a": "2"])
    #expect(try app.due().lines == [undecided, try app.wholeGate(on: "Linux")])
    try app.failure(on: "Linux", at: "src/unit")
    let failed = app.failed(on: "Linux", at: "src/unit", of: try app.tip())
    #expect(try app.due().lines == [failed], "a later commit ended")
    // no end, so the failure before it is not over
    let third = try app.push(["src/a": "3"])
    try app.note("\(once)\n2026-12-22T19:00:00Z failed at src/slow", in: "gate-undecided/linux")
    #expect(
      try app.due().lines == [failed, app.undecided(on: "Linux", "failed at src/slow", of: third)])
    try app.pass(on: "Linux")
    #expect(try app.due().lines == [app.reads(of: third)])
  }
}

/// A machine's failure is told from GitHub's in a note the former program wrote too, as a commit keeps its note when its
/// repository moves.
@Test(arguments: ["one-gate", "onegate"])
func whatGitHubRunsIsLeftToItAndItsFailureIsNamedUntilALaterCommitPassed(noting: String) throws {
  try withApp(["one-gate.json": bothSystems, gateWorkflow: gateWorkflowToWrite]) { app in
    #expect(try app.due().lines == [try app.wholeGate(on: "macOS")])

    // macOS's, by a machine of the owner's, is none of GitHub's
    let own =
      "-- macOS\n\(noting) test --all --note --unattended, OneGate 0.42.1, ended 2026-12-22T19:00:00Z\n"
      + "gate: failed at src/unit"
    try app.note(own, in: "gate-failed")
    let onMacOS = app.failed(on: "macOS", at: "src/unit", of: try app.tip())
    #expect(try app.due().lines == [onMacOS])

    let failed = try app.tip()
    try app.note(
      "https://github.com/o/app/actions/runs/7\n\(own)\n-- Linux\ngate: failed at src/slow",
      in: "gate-failed")
    let line =
      #"{"commit":"\#(failed)","failedOnGitHub":"failed at src/slow","origin":"\#(app.origin)","repository":"app"}"#
    #expect(try app.due().lines == [line, onMacOS])
    // main moved on, and nothing of it has an end yet
    try app.push(["src/a": "2"])
    #expect(try app.due().lines == [line, onMacOS, try app.wholeGate(on: "macOS")])
    try app.note("Linux, Swift 6: src", in: "gate/linux")
    #expect(!(try app.due().lines.contains(line)))
  }
}

@Test func aRunOfGitHubsWithNoEndIsNamedOnceItHadItsTime() throws {
  func unended(_ app: App) throws -> [String] {
    try app.due().lines.filter { $0.contains("noEndOnGitHub") }
  }
  try withApp(["one-gate.json": linuxAlone]) { app in
    let long = longestWaitForCI + hour
    // the commits from before the workflow are run by nobody
    try app.push(["src/a": "0"], ago: 100 * long, amending: true)
    try app.push([gateWorkflow: gateWorkflowToWrite], ago: longestWaitForCI - hour)
    #expect(try unended(app) == [])

    try app.note("Linux, Swift 6: src", in: "gate/linux")
    let oldest = try app.push(["src/a": "1 2"], ago: long)
    let since = Date(
      timeIntervalSince1970: try #require(
        TimeInterval(gitAnswer(["show", "-s", "--format=%ct", oldest], in: app.origin))))
    // main moving on ends no run
    let tip = try app.push(["src/a": "2"])
    #expect(
      try unended(app) == [
        #"{"commit":"\#(tip)","noEndOnGitHub":"\#(since.formatted(.iso8601))","origin":"\#(app.origin)","repository":"app"}"#
      ])
    try app.note("Linux, Swift 6: src", in: "gate/linux")
    #expect(try unended(app) == [])
  }
}

@Test func theReadsAreDueByTheirLastLookNotedOnOrigin() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    let now = Date()
    func readsAreDue(at time: Date = now) throws -> Bool {
      try app.due(at: time).lines == [
        app.reads(of: try app.tip())
      ]
    }
    #expect(try !readsAreDue(), "no pass is noted yet")
    try app.note("Linux, Swift 6: src", in: "gate/linux")
    #expect(try readsAreDue())
    try app.look(judged: false, at: now)
    #expect(try !readsAreDue())
    #expect(try readsAreDue(at: now.addingTimeInterval(readsTriedAgainAfter + 1)))
    try app.look(judged: true, at: now)
    #expect(try !readsAreDue(at: now.addingTimeInterval(readsTriedAgainAfter + 1)))
    #expect(try readsAreDue(at: now.addingTimeInterval(readsHoldFor + 1)))

    // a later commit of the same gate rests on the look at the earlier one
    try app.push(["src/a": "2"])
    try app.note("Linux, Swift 6: src", in: "gate/linux")
    #expect(try !readsAreDue())
    try app.push([
      "one-gate.json": describedGate(describedStep("other", "true"), systems: ["linux"])
    ]
    )
    try app.note("Linux, Swift 6: src", in: "gate/linux")
    #expect(try readsAreDue())
  }
}

/// A look once a night meets, where main moves each day, a tip with no pass each time.
@Test func theReadsAreDueOfTheNewestCommitThatPassedOnLinuxThoughMainMovedOn() throws {
  try withApp(["one-gate.json": bothSystems]) { app in
    func look() throws -> (reads: [String], said: String) {
      let look = try app.due()
      return (look.lines.filter { $0.contains("one-gate reads") }, try #require(look.said.first))
    }
    // a pass on macOS alone is none of strace's system
    try app.pass(on: "macOS")
    let none = try look()
    #expect(none.reads == [])
    #expect(
      none.said.contains("one-gate reads is left out, as no commit of main passed on Linux"),
      "\(none.said)")

    try app.pass(on: "Linux")
    let older = try app.tip()
    let passed = try app.push(["src/a": "2"])
    try app.pass(on: "Linux")
    let ofIt =
      "; one-gate reads of \(passed.prefix(12)), the newest commit of main that passed on Linux,"
    // the tip's gate is another, which its own pass alone makes due
    let tip = try app.push(["one-gate.json": linuxAlone])
    let behind = try look()
    #expect(behind.reads == [app.reads(of: passed)])
    #expect(behind.said.contains("\(ofIt) is due"), "\(behind.said)")
    try app.look(of: older, at: Date())
    let held = try look()
    #expect(held.reads == [], "the last look was at the same gate, on a commit before it")
    #expect(
      held.said.contains("\(ofIt) is left out, as its last look still holds"), "\(held.said)")
    try app.pass(on: "Linux")
    let atTheTip = try look()
    #expect(atTheTip.reads == [app.reads(of: tip)])
    #expect(atTheTip.said.contains("; one-gate reads is due"), "\(atTheTip.said)")
  }
}

/// No commit is looked for then, though one before the tip passed on Linux.
@Test func theReadsAreLeftOutAndSaidToBeWhereMainsTipDoesNotNameLinux() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    try app.pass(on: "Linux")
    try app.push([
      "one-gate.json": describedGate(describedStep("unit", "true"), systems: ["macOS"])
    ])
    let look = try app.due()
    #expect(!look.lines.contains { $0.contains("one-gate reads") }, "\(look.lines)")
    #expect(
      look.said.first?.contains(
        "one-gate reads is left out, as main's one-gate.json does not name Linux") == true,
      "\(look.said)")
  }
}

/// The commit's own file says whether `one-gate reads` runs there: one from before it named Linux, before there was one, or
/// that this OneGate reads no more has no run that would not be refused.
@Test func theReadsOfACommitWhoseGateRunsNoneAreLeftOutAndSaid() throws {
  let macOSAlone = describedGate(describedStep("unit", "true"), systems: ["macOS"])
  for (described, why) in [
    (macOSAlone, "its one-gate.json does not name Linux"), (nil, "it has no one-gate.json"),
    ("{", "this OneGate does not read its one-gate.json: one-gate.json:1: "),
  ] {
    var files = ["Gate/Package.swift": "// an older gate\n"]
    files["one-gate.json"] = described
    try withApp(files) { app in
      try app.pass(on: "Linux")
      let passed = try app.tip()
      try app.push(["one-gate.json": linuxAlone])
      let look = try app.due()
      #expect(look.lines == [try app.wholeGate(on: "Linux", lastPassed: passed)])
      #expect(look.status == 0)
      #expect(
        look.said.first?.contains(
          "one-gate reads of \(passed.prefix(12)), the newest commit of main that passed on Linux, is left out, as \(why)"
        ) == true, "\(look.said)")
    }
  }
}

@Test func aCloneThatCannotBeLookedAtIsSaidAndTheOthersAreLookedAt() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    let clones = "\(app.folder)/clones"
    // git answers for the repository above a clone it cannot read
    try git(["init", "--quiet"], in: clones)
    try write(["a-broken/.git/HEAD": "", "a-described/one-gate.json": "{"], in: clones)
    try git(["clone", "--quiet", app.origin, "\(clones)/away"], in: app.folder)
    try git(["remote", "set-url", "origin", "\(app.folder)/nowhere"], in: "\(clones)/away")
    try git(["init", "--quiet", "\(clones)/no-origin"], in: app.folder)
    try git(["init", "--quiet", "--initial-branch=main"], in: "\(clones)/a-described")
    try commit("a gate that does not read", in: "\(clones)/a-described")
    try git(["remote", "add", "origin", "."], in: "\(clones)/a-described")
    let look = try app.due()
    #expect(look.lines == [try app.wholeGate(on: "Linux")])
    #expect(look.status == notEachLookedAt)
    for (name, why) in [
      ("a-broken", "git cannot read"), ("a-described", "one-gate.json:1: "), ("away", "nowhere"),
      ("no-origin", "it has no origin"),
    ] {
      let said = look.said.filter {
        $0.hasPrefix("one-gate due: \(name): could not be looked at: ")
      }
      #expect(said.count == 1, "\(name): \(look.said)")
      #expect(try #require(said.first).contains(why), "\(name): \(look.said)")
    }
    // the folder's own .git is none of its clones: app, the four and the line that names those
    #expect(look.said.count == 6, "\(look.said)")
  }
}

/// GitHub's run of a commit with no description, or with one that is refused, fails and is noted, whatever a look here
/// can say of what is due.
@Test func whatGitHubNotedIsNamedThoughMainsDescriptionDoesNotRead() throws {
  for (described, status, said) in [
    (nil, 0, "; left out, as main has no one-gate.json"),
    ("{", notEachLookedAt, "one-gate due: app: could not be looked at: one-gate.json:1: "),
  ] as [(String?, Int32, String)] {
    var files = [gateWorkflow: gateWorkflowToWrite]
    files["one-gate.json"] = described
    try withApp(files) { app in
      let failed = try app.push(["src/a": "2"], ago: longestWaitForCI + hour, amending: true)
      let named = try app.due()
      #expect(named.lines.count == 1, "\(named)")
      #expect(named.lines.first?.contains(#""noEndOnGitHub":""#) == true, "\(named)")

      try app.note("https://github.com/o/app/actions/runs/7\n-- Linux\nno gate", in: "gate-failed")
      let look = try app.due()
      #expect(
        look.lines == [
          #"{"commit":"\#(failed)","failedOnGitHub":"no step it names, its last line: no gate","origin":"\#(app.origin)","repository":"app"}"#
        ])
      #expect(look.status == status)
      #expect(look.said.contains { $0.contains(said) }, "\(look.said)")
    }
  }
}

/// A workflow that does not parse names no systems: the clone could not be looked at, by the place where the parser
/// stopped, rather than taken for one whose gate GitHub does not run.
@Test func aWorkflowThatDoesNotParseIsSaidByItsLine() throws {
  try withApp(["one-gate.json": linuxAlone, gateWorkflow: "jobs: {gate: [\n"]) { app in
    let look = try app.due()
    #expect(look.lines == [])
    #expect(look.status == notEachLookedAt)
    #expect(
      look.said.first?.contains("\(gateWorkflow) does not parse as YAML (line 2") == true,
      "\(look.said)")
  }
}

/// A look reads the notes of GitHub's failures back to the newest end and no further: one before it is no end any more,
/// whatever it holds, and here cannot be read, which is an error where it is read.
@Test func aNoteOfGitHubsBeforeTheNewestEndIsNotRead() throws {
  try withApp(["one-gate.json": linuxAlone, gateWorkflow: gateWorkflowToWrite]) { app in
    let older = try app.tip()
    try app.note("page\n-- Linux\ngate: failed at src/older", in: "gate-failed")
    let look = try app.due()
    #expect(look.lines.contains { $0.contains("src/older") }, "\(look)")
    // as that look fetched them, so that the next one fetches nothing of what is lost
    let id = try gitAnswer(
      ["rev-parse", "refs/notes/one-gate-due-failed:\(older)"], in: app.clone)
    try FileManager.default.removeItem(
      atPath: "\(app.clone)/.git/objects/\(id.prefix(2))/\(id.dropFirst(2))")
    #expect(try app.due().status == notEachLookedAt)

    let newer = try app.push(["src/a": "2"])
    try app.note("page\n-- Linux\ngate: failed at src/newer", in: "gate-failed")
    let later = try app.due()
    #expect(later.status == 0, "\(later.said)")
    #expect(
      later.lines == [
        #"{"commit":"\#(newer)","failedOnGitHub":"failed at src/newer","origin":"\#(app.origin)","repository":"app"}"#
      ])
  }
}

@Test func aRepositoryWithNoGateOfItsOwnIsLeftOutAndSaid() throws {
  try withApp([:]) { app in
    let look = try app.due()
    #expect(look.lines == [])
    #expect(look.status == 0)
    #expect(look.said.first?.hasSuffix("left out, as main has no one-gate.json") == true)
  }
}

/// Its runs are the former program's to name, those that GitHub ended too, whose mend would be told in the words of a
/// program that runs nothing there yet.
@Test func aRepositoryThatHasNotMovedFromTheFormerProgramIsLeftOutWholeAndSaid() throws {
  try withApp([gateWorkflow: gateWorkflowToWrite, "onegate.json": linuxAlone]) { app in
    try app.note("-- Linux\nno gate", in: "gate-failed")
    let look = try app.due()
    #expect(look.lines == [])
    #expect(look.status == 0)
    #expect(look.said.count == 1)
    #expect(
      look.said.first?.hasSuffix(
        "; left out, as it has not moved to one-gate yet: its main has onegate.json") == true,
      "\(look.said)")
  }
}

/// Neither program runs a gate of it, so it is a mistake to mend, told as a clone that could not be looked at is: a
/// program that reads the lines and the status alone hears of it. What GitHub noted of it is no line.
@Test func aMainThatHoldsBothDescriptionsEndsWith75AndTheOthersAreLookedAt() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    let both = "\(app.folder)/clones/a-both"
    try git(["clone", "--quiet", app.origin, both], in: app.folder)
    try write(["onegate.json": linuxAlone, gateWorkflow: gateWorkflowToWrite], in: both)
    try commit("the description of the program before, brought back", in: both)
    try git(["notes", "--ref=gate-failed", "add", "-m", "-- Linux\nno gate"], in: both)
    try git(["remote", "set-url", "origin", "."], in: both)
    let look = try app.due()
    #expect(look.lines == [try app.wholeGate(on: "Linux")])
    #expect(look.status == notEachLookedAt)
    #expect(look.said.count == 3, "\(look.said)")
    #expect(
      look.said.first
        == "one-gate due: a-both: could not be looked at: it has moved to one-gate: its main has one-gate.json, and "
        + "onegate.json still: put what was added to onegate.json since into one-gate.json, delete onegate.json (git rm "
        + "onegate.json)")
    #expect(look.said.last?.hasPrefix("one-gate due: a-both could not be looked at, ") == true)
  }
}

/// A machine that has no checkout of the repositories needs no more than this of each.
@Test func aBareCloneIsLookedAtByItsNameWithoutGit() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    let bare = "\(app.folder)/bare"
    for kind in ["--bare", "--mirror"] {
      try git(["clone", "--quiet", kind, app.origin, "\(bare)/app.git"], in: app.folder)
      try app.push(["src/a": kind])
      let branch = try gitAnswer(["rev-parse", "main"], in: "\(bare)/app.git")
      #expect(try app.due("--each", bare).lines == [try app.wholeGate(on: "Linux")])
      #expect(try gitAnswer(["rev-parse", "main"], in: "\(bare)/app.git") == branch)
      try FileManager.default.removeItem(atPath: "\(bare)/app.git")
    }
  }
}

/// A clone that holds no contents asks origin for each file and note it reads: one origin does not give is no file main
/// lacks, and no commit without a pass.
@Test func whatAPartialCloneCannotReadIsNotTakenForMissing() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    for key in ["uploadpack.allowFilter", "uploadpack.allowAnySHA1InWant"] {
      try git(["config", key, "true"], in: app.origin)
    }
    let bare = "\(app.folder)/bare"
    try git(
      [
        "clone", "--quiet", "--bare", "--filter=blob:none", "file://\(app.origin)",
        "\(bare)/app.git",
      ],
      in: app.folder)
    #expect(try app.due("--each", bare).lines.count == 1)
    // when a pass was noted is read from no contents, so one origin has no more is no matter
    let passed = try app.tip()
    try app.pass(on: "Linux")
    let note = try gitAnswer(["rev-parse", "refs/notes/gate/linux:\(passed)"], in: app.origin)
    try app.push(["src/a": "2"])
    try FileManager.default.removeItem(
      atPath: "\(app.origin)/.git/objects/\(note.prefix(2))/\(note.dropFirst(2))")
    let beside = try app.due("--each", bare)
    #expect(beside.lines.count == 2, "\(beside)")
    #expect(try #require(beside.lines.last).contains("one-gate reads --note"), "\(beside)")
    let last = #""lastPassed":"\#(passed)","lastPassedAt":"\#(passedAt.formatted(.iso8601))""#
    #expect(try #require(beside.lines.first).contains(last), "\(beside)")
    // origin gives the commit and not what its file holds
    try app.push(["one-gate.json": bothSystems])
    let id = try gitAnswer(["rev-parse", "main:one-gate.json"], in: app.origin)
    try FileManager.default.removeItem(
      atPath: "\(app.origin)/.git/objects/\(id.prefix(2))/\(id.dropFirst(2))")
    let look = try app.due("--each", bare)
    #expect(look.lines == [])
    #expect(look.status == notEachLookedAt, "\(look.said)")
  }
}

@Test func twoClonesOfOneNameAreRefused() throws {
  try withApp(["one-gate.json": linuxAlone]) { app in
    try git(["clone", "--quiet", "--bare", app.origin, "\(app.clone).git"], in: app.folder)
    let refused = #expect(throws: Refused.self) { try app.due() }
    #expect(refused?.description.contains("are both named app") == true)
  }
}

/// Else a commit whose runs end at once would be run for ever, as `one-gate due` counts the lines. The times are off the
/// thousandth, as one is cut or rounded to it.
@Test func eachUndecidedRunHasALineThoughTwoEndInOneSecond() throws {
  try withApp([:]) { app in
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: app.clone)
    }
    let repository = try Repository(holding: app.clone)
    let run = try #require(
      try wholeRun(by: "one-gate", recordBefore: RecordBefore(tree: "", lines: 0)) { _, _ in
        GateRun(
          end: .signaled(SIGKILL), log: "\(app.folder)/none", gaveWay: false,
          stopped: .nowhereItNames)
      })
    for ended in [1_797_000_000.2502, 1_797_000_000.2512] {
      let time = Date(timeIntervalSince1970: ended)
      #expect(try noteUndecided(run, of: try app.tip(), in: repository, at: time) { _ in } == nil)
    }
    let ref = undecidedRef(of: .current)
    let note = try gitAnswer(["notes", "--ref=\(ref)", "show", "main"], in: app.origin)
    #expect(undecidedEnds(in: note).count == 2, "\(note)")
  }
}

/// The step's lines, which name the other repository's program and its report, are for the machine they were printed on.
@Test func aFailureForAnotherRepositorysCrashIsNotedAsUndecidedByOneGatesOwnWords() throws {
  try withApp([:]) { app in
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: app.clone)
    }
    let repository = try Repository(holding: app.clone)
    try write(["log": "p: ui failed: OtherTests (/home/me/xctest.ips)\n"], in: app.folder)
    let ran =
      try wholeRun(by: "one-gate", recordBefore: RecordBefore(tree: "", lines: 0)) { _, _ in
        GateRun(
          end: .exited(1), log: "\(app.folder)/log", gaveWay: false,
          stopped: .parts(["failed at p/ui"], isOfAnothersCrash: true))
      }
    let run = try #require(ran)
    #expect(!isOfTheCommit(run.failures))
    #expect(
      try noteUndecided(run, of: try app.tip(), in: repository, at: Date()) { _ in } == nil)
    let note = try gitAnswer(
      ["notes", "--ref=\(undecidedRef(of: .current))", "show", "main"], in: app.origin)
    #expect(
      undecidedEnds(in: note) == [
        "failed at p/ui, as another repository's test program crashed while its UI tests ran"
      ])
  }
}

/// What a machine's home and what it says as it fails are no words for a note of a public repository.
@Test func theNoteOfAFailureHoldsItsStepsAndNothingElseItPrinted() throws {
  try withApp([:]) { app in
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: app.clone)
    }
    let repository = try Repository(holding: app.clone)
    let log = "\(app.folder)/log"
    func noted(_ printed: String, stopped: WhereAGateStopped) throws -> String? {
      try write(["log": "\(printed)\n"], in: app.folder)
      let run = try wholeRun(by: "one-gate", recordBefore: RecordBefore(tree: "", lines: 0)) {
        _, _ in
        GateRun(end: .exited(1), log: log, gaveWay: false, stopped: stopped)
      }
      let failures = try #require(run).failures
      #expect(try noteFailure(failures, of: try app.tip(), in: repository) { _ in } == nil)
      let note = try gitAnswer(["notes", "--ref=gate-failed", "show", "main"], in: app.origin)
      #expect(!note.contains("/home/"), "\(note)")
      #expect(!note.contains("planted"), "\(note)")
      return FailureNote(note).whatFailed(on: .current)
    }
    try app.note("page", in: "gate-failed")
    #expect(
      try noted(
        "src: unit failed: /home/me\ngate: failed at src/unit; left /home/me/x: delete it",
        stopped: .parts(["failed at src/unit"])) == "failed at src/unit")
    // what the gate says of itself alone, whatever a line it printed reads like
    for look in LookBeforeTheParts.allCases {
      #expect(
        try noted("gate: a file says\ngate: failed at planted/word", stopped: .look(look))
          == "stopped at \(look.rawValue), before its first part, with exit status 1")
    }
    for why in StopAfterTheParts.allCases {
      #expect(
        try noted("gate: left /home/me/planted: delete it", stopped: .afterItsLastPart(why))
          == "stopped at the end, after its last part, as \(why.rawValue), with exit status 1")
    }
    #expect(
      try noted("gate: failed at planted/word\ngate: planted", stopped: .nowhereItNames)
        == "stopped at no step it names, with exit status 1, and why is in the run's output alone, on the machine that ran it"
    )
    // GitHub's words stay
    let note = try gitAnswer(["notes", "--ref=gate-failed", "show", "main"], in: app.origin)
    #expect(note.hasPrefix("page\n-- \(GateSystem.current.rawValue)\n"), "\(note)")
  }
}
