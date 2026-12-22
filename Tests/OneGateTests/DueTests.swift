import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private let bothSystems = describedGate(describedStep("unit", "true"))
private let linuxAlone = describedGate(describedStep("unit", "true"), systems: ["linux"])
private let hour: TimeInterval = 3600

/// The repository `app` as origin has it and a clone of it, `clones/app`, in a folder of the test's own.
private struct App {
  let folder: String
  var origin: String { "\(folder)/repository" }
  var clone: String { "\(folder)/clones/app" }

  func tip() throws -> String { try gitAnswer(["rev-parse", "main"], in: origin) }

  /// As another machine or GitHub's run leaves it on origin.
  func note(_ text: String, in ref: String, on commit: String = "main") throws {
    try git(["notes", "--ref=\(ref)", "add", "--force", "-m", text, commit], in: origin)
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
      ] + (amending ? ["--amend"] : []))
    return try tip()
  }

  /// What `onegate due` prints, says and ends with.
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

  /// The line of a run, as it is printed.
  func line(_ run: String, on system: String, of commit: String) -> String {
    #"{"commit":"\#(commit)","origin":"\#(origin)","repository":"app","run":"\#(run)","system":"\#(system)"}"#
  }

  func wholeGate(on system: String) throws -> String {
    line("onegate test --all --note --unattended", on: system, of: try tip())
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
  try withApp(["onegate.json": bothSystems]) { app in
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
  try withApp(["onegate.json": bothSystems]) { app in
    try app.note("Linux, Swift 6: src", in: "gate/linux")
    try app.note("-- macOS\ngate: failed at src/unit", in: "gate-failed")
    // beside the reads, which a pass on Linux makes due
    let look = try app.due()
    #expect(look.lines == [app.line("onegate reads --note", on: "Linux", of: try app.tip())])
    let said = try #require(look.said.first)
    #expect(said.contains("the whole gate on Linux is left out, as it passed"), "\(said)")
    #expect(
      said.contains(
        "the whole gate on macOS is left out until main moves or it is run by hand, as it failed: failed at src/unit"
      ),
      "\(said)")
    try app.push(["src/a": "2"])
    #expect(
      try app.due().lines == [try app.wholeGate(on: "Linux"), try app.wholeGate(on: "macOS")])
  }
}

/// The rule for a test that fails now and then, and for a machine that failed the run: the commit is run once more on a
/// later night, and then no more.
@Test func aCommitWhoseRunDecidedNothingIsDueOnceMoreAndThenLeft() throws {
  try withApp(["onegate.json": linuxAlone]) { app in
    let once = "2026-12-21T19:00:00Z failed at src/unit"
    try app.note(once, in: "gate-undecided/linux")
    #expect(try app.due().lines == [try app.wholeGate(on: "Linux")])
    try app.note("\(once)\n2026-12-22T19:00:00Z failed at src/unit", in: "gate-undecided/linux")
    let look = try app.due()
    #expect(look.lines == [])
    #expect(
      look.said.first?.contains("as 2 runs decided nothing, the last so: failed at src/unit")
        == true,
      "\(look.said)")
    try app.push(["src/a": "2"])
    #expect(try app.due().lines == [try app.wholeGate(on: "Linux")])
  }
}

@Test func whatGitHubRunsIsLeftToItAndItsFailureIsNamedUntilALaterCommitPassed() throws {
  try withApp(["onegate.json": bothSystems, gateWorkflow: gateWorkflowToWrite]) { app in
    #expect(try app.due().lines == [try app.wholeGate(on: "macOS")])

    // macOS's, by a machine of the owner's, is none of GitHub's
    let own = "-- macOS\n\(FailureNote.ofAMachine)0.42.0\ngate: failed at src/unit"
    try app.note(own, in: "gate-failed")
    #expect(try app.due().lines == [])

    let failed = try app.tip()
    try app.note(
      "https://github.com/o/app/actions/runs/7\n\(own)\n-- Linux\ngate: failed at src/slow",
      in: "gate-failed")
    let line =
      #"{"commit":"\#(failed)","failedOnGitHub":"failed at src/slow","origin":"\#(app.origin)","repository":"app"}"#
    #expect(try app.due().lines == [line])
    // main moved on, and nothing of it has an end yet
    try app.push(["src/a": "2"])
    #expect(try app.due().lines == [line, try app.wholeGate(on: "macOS")])
    try app.note("Linux, Swift 6: src", in: "gate/linux")
    #expect(!(try app.due().lines.contains(line)))
  }
}

/// Each command of a checkout refuses such a commit before it begins and notes nothing of it, so a run of it would be due
/// for ever.
@Test func noRunIsDueOfACommitThatHasItsGateTwice() throws {
  try withApp(["onegate.json": linuxAlone, "Gate/Package.swift": "\n"]) { app in
    let look = try app.due()
    #expect(look.lines == [])
    #expect(look.status == notEachLookedAt)
    #expect(
      look.said.first?.contains("main has its gate twice, in onegate.json and in Gate/") == true,
      "\(look.said)")
    let refused = #expect(throws: Refused.self) {
      try descriptionOfTheGate(in: app.origin, asked: ["test"])
    }
    #expect(
      refused?.description.contains(" has its gate twice, in onegate.json and in Gate/") == true,
      "\(refused?.description ?? "")")
  }
}

@Test func aRunOfGitHubsWithNoEndIsNamedOnceItHadItsTime() throws {
  func unended(_ app: App) throws -> [String] {
    try app.due().lines.filter { $0.contains("noEndOnGitHub") }
  }
  try withApp(["onegate.json": linuxAlone]) { app in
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
  try withApp(["onegate.json": linuxAlone]) { app in
    let now = Date()
    func readsAreDue(at time: Date = now) throws -> Bool {
      try app.due(at: time).lines == [
        app.line("onegate reads --note", on: "Linux", of: try app.tip())
      ]
    }
    func look(judged: Bool) throws {
      let gate = try gitAnswer(["rev-parse", "main:onegate.json"], in: app.origin)
      try app.note(
        try ReadsLook(gate: gate, at: now, judged: judged).line(), in: "gate-reads", on: "main")
    }
    #expect(try !readsAreDue(), "no pass is noted yet")
    try app.note("Linux, Swift 6: src", in: "gate/linux")
    #expect(try readsAreDue())
    try look(judged: false)
    #expect(try !readsAreDue())
    #expect(try readsAreDue(at: now.addingTimeInterval(readsTriedAgainAfter + 1)))
    try look(judged: true)
    #expect(try !readsAreDue(at: now.addingTimeInterval(readsTriedAgainAfter + 1)))
    #expect(try readsAreDue(at: now.addingTimeInterval(readsHoldFor + 1)))

    // a later commit of the same gate rests on the look at the earlier one
    try app.push(["src/a": "2"])
    try app.note("Linux, Swift 6: src", in: "gate/linux")
    #expect(try !readsAreDue())
    try app.push(["onegate.json": describedGate(describedStep("other", "true"), systems: ["linux"])]
    )
    try app.note("Linux, Swift 6: src", in: "gate/linux")
    #expect(try readsAreDue())
  }
}

@Test func aCloneThatCannotBeLookedAtIsSaidAndTheOthersAreLookedAt() throws {
  try withApp(["onegate.json": linuxAlone]) { app in
    let clones = "\(app.folder)/clones"
    // git answers for the repository above a clone it cannot read
    try git(["init", "--quiet"], in: clones)
    try write(["a-broken/.git/HEAD": "", "a-described/onegate.json": "{"], in: clones)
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
      ("a-broken", "git cannot read"), ("a-described", "onegate.json:1: "), ("away", "nowhere"),
      ("no-origin", "it has no origin"),
    ] {
      let said = look.said.filter { $0.hasPrefix("onegate due: \(name): could not be looked at: ") }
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
    (nil, 0, "; left out, as main has no onegate.json"),
    ("{", notEachLookedAt, "onegate due: app: could not be looked at: onegate.json:1: "),
  ] as [(String?, Int32, String)] {
    var files = [gateWorkflow: gateWorkflowToWrite]
    files["onegate.json"] = described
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

@Test func aRepositoryWithNoGateOfItsOwnIsLeftOutAndSaid() throws {
  try withApp([:]) { app in
    let look = try app.due()
    #expect(look.lines == [])
    #expect(look.status == 0)
    #expect(look.said.first?.hasSuffix("left out, as main has no onegate.json") == true)
  }
}

/// A machine that has no checkout of the repositories needs no more than this of each.
@Test func aBareCloneIsLookedAtByItsNameWithoutGit() throws {
  try withApp(["onegate.json": linuxAlone]) { app in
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
  try withApp(["onegate.json": linuxAlone]) { app in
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
    // origin gives the commit and not what its file holds
    try app.push(["onegate.json": bothSystems])
    let id = try gitAnswer(["rev-parse", "main:onegate.json"], in: app.origin)
    try FileManager.default.removeItem(
      atPath: "\(app.origin)/.git/objects/\(id.prefix(2))/\(id.dropFirst(2))")
    let look = try app.due("--each", bare)
    #expect(look.lines == [])
    #expect(look.status == notEachLookedAt, "\(look.said)")
  }
}

@Test func twoClonesOfOneNameAreRefused() throws {
  try withApp(["onegate.json": linuxAlone]) { app in
    try git(["clone", "--quiet", "--bare", app.origin, "\(app.clone).git"], in: app.folder)
    let refused = #expect(throws: Refused.self) { try app.due() }
    #expect(refused?.description.contains("are both named app") == true)
  }
}

/// A step that failed early is told though what a later one printed fills the end.
@Test func theFirstLineOfEachFailureIsToldBeforeTheEndOfALongOutput() {
  let early = "server: unit failed after 3s: all it printed: /a/file"
  let late = String(repeating: "b", count: charactersOfOutputTold)
  let end = "gate: failed at server/unit"
  #expect(
    endOfOutputWithEachFailure("\(early)\nits cause\n\(late)\n\(end)\n")
      == "\(early)\n(what it printed before this is left out)\n\(end)")
  #expect(endOfOutputWithEachFailure("\(early)\n\(end)\n") == "\(early)\n\(end)")
}

/// Else a commit whose runs end at once would be run for ever, as `onegate due` counts the lines. The times are off the
/// thousandth, as one is cut or rounded to it.
@Test func eachUndecidedRunHasALineThoughTwoEndInOneSecond() throws {
  try withApp([:]) { app in
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: app.clone)
    }
    let repository = try Repository(holding: app.clone)
    let run = try #require(
      try wholeRun(by: "onegate") { _ in
        GateRun(end: .signaled(SIGKILL), log: "\(app.folder)/none", gaveWay: false)
      })
    for ended in [1_797_000_000.2502, 1_797_000_000.2512] {
      let time = Date(timeIntervalSince1970: ended)
      #expect(try noteUndecided(run, of: try app.tip(), in: repository, at: time) == nil)
    }
    let ref = undecidedRef(of: .current)
    let note = try gitAnswer(["notes", "--ref=\(ref)", "show", "main"], in: app.origin)
    #expect(undecidedEnds(in: note).count == 2, "\(note)")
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
    func noted(_ printed: String, stopped: WhereAGateStopped?) throws -> String? {
      try write(["log": "\(printed)\n"], in: app.folder)
      let run = try wholeRun(by: "onegate") { _ in
        GateRun(end: .exited(1), log: log, gaveWay: false, stopped: stopped)
      }
      let failures = try #require(run).failures
      #expect(try noteFailure(failures, of: try app.tip(), in: repository) == nil)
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
    for stopped in [WhereAGateStopped.nowhereItNames, nil] {
      #expect(
        try noted("gate: failed at planted/word\ngate: planted", stopped: stopped)
          == "stopped at no step it names, with exit status 1, and why is in the run's output alone, on the machine that ran it"
      )
    }
    // GitHub's words stay
    let note = try gitAnswer(["notes", "--ref=gate-failed", "show", "main"], in: app.origin)
    #expect(note.hasPrefix("page\n-- \(GateSystem.current.rawValue)\n"), "\(note)")
  }
}
