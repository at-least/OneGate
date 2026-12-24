import Foundation
import OneGate
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGateBackground

/// The shell's lines of a gate that ends as one whose parts stopped so, `failed at p/a`: it says so to the program that
/// started it, as it does in its last line.
private func gateStopped(_ end: String) -> String {
  """
  echo 'gate: \(end)'
  echo '{"parts":{"_0":["\(end)"],"needARunOfAll":false,"isOfAnothersCrash":false}}' >"$ONE_GATE_STOPPED"
  exit 1
  """
}

/// A repository `app` in a folder of repositories, cloned from an origin, whose `one-gate` is a script: it writes its words
/// and its folder's `state` to `ran`, and exits as the script says; asked its systems, it runs `asked` first. `tell` and
/// `alert` write what they are given. What a second try is told stands after its words.
private func withApp(
  gate script: String, files: [String: String] = ["one-gate.json": "{}"],
  systems: String = "Linux macOS",
  asked: String = "", watching: String? = nil, ci: [String] = [],
  _ work: (_ folder: String, _ background: inout Background) throws -> Void
) throws {
  try inRepository(["state": "1"].merging(files) { $1 }) { origin in
    let folder = URL(fileURLWithPath: origin).deletingLastPathComponent().path
    try git(["clone", "--quiet", origin, "\(folder)/projects/app"], in: folder)
    let systems = "if [ \"$1\" = systems ]; then \(asked)\necho \(systems); exit 0; fi"
    try program(
      """
      \(systems)
      told=$(printf %s "${ONE_GATE_SECOND_TRY-}" | sed -E '/"steps"/!s/.+/every step/; s/.*"steps":\\[([^]]*)\\].*/\\1/')
      echo "$*${told:+, told $told,} on $(cat state)" >>'\(folder)/ran'
      \(script)
      """,
      at: "\(folder)/gate")
    try program("echo \"$*\" >> '\(folder)/told'", at: "\(folder)/tell")
    try program("echo \"$*\" >> '\(folder)/alerted'", at: "\(folder)/alert")
    var background = try Background(
      words: [
        "\(folder)/projects", "--tell", "\(folder)/tell", "--alert", "\(folder)/alert",
      ] + (watching.map { ["--watch", $0] } ?? []) + ci.flatMap { ["--ci", $0] },
      folder: "\(folder)/background", oneGate: "\(folder)/gate")
    try program("echo \"$*\" >> '\(folder)/asked'; date +%s", at: "\(folder)/ssh")
    background.ssh = "\(folder)/ssh"
    // as it is under a gate, whose run makes the machine busy: on an idle one a test run by hand would end otherwise
    background.isBusyInATest = true
    try work(folder, &background)
  }
}

/// The word that tells the program of `--tell` which machines' session the message is for.
private let systemTold = GateSystem.current == .linux ? "linux" : "macos"

private func program(_ text: String, at path: String) throws {
  try Data("#!/bin/sh\n\(text)\n".utf8).write(to: URL(fileURLWithPath: path))
  try makeExecutable(path)
}

/// As it is six hours after the commit came, so that the machine's load has no say in a test.
private func runLate(_ background: Background) throws {
  try FileManager.default.createDirectory(
    atPath: "\(background.folder)/known", withIntermediateDirectories: true)
  var known = try background.read("app")
  known.waitingSince = Date().addingTimeInterval(-longestWait)
  try background.write(known, of: "app")
  try background.run()
}

private func text(_ path: String) -> String {
  (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
}

@Test func theTipOfOriginsMainIsRunInAWorktreeOfItsOwn() throws {
  try withApp(gate: "exit 0") { folder, background in
    let clone = "\(folder)/projects/app"
    try write(["state": "an agent's work"], in: clone)
    try write(["state": "2"], in: "\(folder)/repository")
    try commit("second", in: "\(folder)/repository")
    let seenByAgents = try gitAnswer(["rev-parse", "origin/main"], in: clone)

    try runLate(background)
    #expect(text("\(folder)/ran") == "test --all --note on 2\n")
    #expect(text("\(clone)/state") == "an agent's work")
    #expect(try gitAnswer(["rev-parse", "origin/main"], in: clone) == seenByAgents)
    let tip = try gitAnswer(["rev-parse", "main"], in: "\(folder)/repository")
    #expect(try background.read("app").ran == Known.Ran(commit: tip, end: .passed))
    #expect(text("\(folder)/told").isEmpty)

    // what a run left there, and a worktree a cleaner deleted, keep no later one from its commit
    let worktree = "\(background.folder)/worktrees/app"
    try write(["state": "left", "new": "left"], in: worktree)
    #expect(try background.worktree(of: "app", at: tip).path == worktree)
    #expect(try gitAnswer(["status", "--porcelain"], in: worktree).isEmpty)
    try FileManager.default.removeItem(atPath: worktree)
    _ = try background.worktree(of: "app", at: tip)
    #expect(text("\(worktree)/state") == "2")
  }
}

private final class Said: Sendable {
  let lines = Mutex<[String]>([])
}

/// A look every few minutes would fill the log with one line, and none says when the run may begin.
@Test func theWaitForAQuietMainIsSaidOnceForEachTipWithItsEnd() throws {
  try withApp(gate: "exit 0") { folder, background in
    let said = Said()
    background.say = { line in said.lines.withLock { $0.append("\(line)") } }
    func waits() -> [String] {
      said.lines.withLock { $0 }.filter { $0.contains(" waits until ") }
    }
    try background.run()
    let known = try background.read("app")
    let first = try #require(known.waitingSince)
    let until = known.tipSince.addingTimeInterval(quiet).formatted(.iso8601)
    let latest = first.addingTimeInterval(longestWait).formatted(.iso8601)
    let line =
      "app: \(known.tip.prefix(12)) waits until \(until), as main is to have no new commit for \(inWords(quiet)) before its full "
      + "run; it is run by \(latest) though main still moves"
    #expect(waits() == ["\(Line.passed(line))"])
    try background.run()
    #expect(waits().count == 1)

    try write(["state": "2"], in: "\(folder)/repository")
    try commit("second", in: "\(folder)/repository")
    try background.run()
    #expect(waits().count == 2)
    #expect(text("\(folder)/ran").isEmpty)
  }
}

@Test func aFailureIsTriedOnceMoreAndToldWithItsStepsCommitsAndOutput() throws {
  try withApp(gate: gateStopped("failed at p/a")) { folder, background in
    try runLate(background)
    #expect(text("\(folder)/ran") == "test --all --note on 1\ntest, told \"p/a\", on 1\n")
    let told = text("\(folder)/told")
    #expect(
      told.hasPrefix(
        "\(systemTold) --from one-gate app The background's one-gate test --all on app's main at "))
    #expect(told.contains("did not pass: failed at p/a; run once more, it ended so: failed at p/a"))
    #expect(told.contains("\(background.folder)/logs/app-"))
    try runLate(background)
    #expect(text("\(folder)/told") == told)
  }
}

/// The gate's refusal names its cause on its first line where an example of the fix follows, and on its last where a
/// program's output comes before it: the message holds both, and takes neither line alone for the cause.
@Test func aRefusalThatNamesNoStepIsToldWithTheWholeEndOfTheOutput() throws {
  for refusal in [
    "gate: one-gate.Dockerfile is not there: write it, as\nFROM swift\nRUN apt-get update",
    "gate: all it printed is kept in a file\nan error\nswift build ended with exit status 1: mend it",
  ] {
    try withApp(gate: "echo '\(refusal)'; exit 1") { folder, background in
      try runLate(background)
      let told = text("\(folder)/told")
      #expect(
        told.contains(
          "did not pass: no step it names; run once more, it ended so: no step it names.\n"),
        "\(told)")
      // one-gate test alone never asks for what one-gate test --all refused
      #expect(!told.contains("one-gate test runs those steps"), "\(told)")
      #expect(told.contains("what it printed last, below, says what to mend"), "\(told)")
      #expect(told.hasSuffix("\nBoth runs printed last:\n\(refusal)\n"), "\(told)")
      // it is a message by itself, read from its top
      #expect(
        told.contains(
          /did not pass: (?s:.)*\nAll it printed: .*\nNo full pass was seen .*\nBoth runs/),
        "\(told)")
      // docker or the network may fail one run and not the next, with the exit status a missing file has
      #expect(
        text("\(folder)/ran") == "test --all --note on 1\ntest --all, told every step, on 1\n")
    }
  }
}

/// Their last line alone, which many refusals share, does not make them one: the first run's cause is in its own output
/// only.
@Test func twoRefusalsThatDifferAreBothToldThoughTheirLastLineIsTheSame() throws {
  let script = """
    if [ -e again ]; then echo 'gate: no such package'; else touch again; echo 'gate: no network'; fi
    echo 'the image is not built'; exit 1
    """
  try withApp(gate: script) { folder, background in
    try runLate(background)
    let told = text("\(folder)/told")
    #expect(
      told.hasSuffix(
        "\nThe first run printed last:\ngate: no network\nthe image is not built"
          + "\nThe second run printed last:\ngate: no such package\nthe image is not built\n"),
      "\(told)")
  }
}

@Test func aRefusalThatIsGoneTheSecondTimeIsToldWithWhatItSaidAndAsksForNoTestsMend() throws {
  let script = "[ -e again ] && exit 0; touch again; echo 'gate: docker does not answer'; exit 1"
  try withApp(gate: script) { folder, background in
    try runLate(background)
    let told = text("\(folder)/told")
    #expect(
      told.contains("no step it names, and the same files passed when every step ran once more"),
      "\(told)")
    #expect(!told.contains("mend the test"), "\(told)")
    #expect(
      told.hasSuffix("\nThe first run printed last:\ngate: docker does not answer\n"), "\(told)")
  }
}

/// By the gate's own word, which it is given a file for as each whole gate is.
@Test func filesAStepChangedAreToldAsThatThoughThePassOfAnotherRunWasFound() throws {
  let script = """
    if [ -e again ]; then echo '{"atARecordedPass":{}}' >"$ONE_GATE_STOPPED"; exit 0; fi
    touch again
    echo 'gate: the pass is recorded for no tree, as files changed while it ran: src/made'
    echo '{"afterItsLastPart":{"_0":"files of the checkout changed while the steps ran"}}' >"$ONE_GATE_STOPPED"
    exit 1
    """
  try withApp(gate: script) { folder, background in
    try runLate(background)
    let told = text("\(folder)/told")
    #expect(
      told.contains(
        "did not pass: stopped at the end, after its last part, as files of the checkout changed while the steps ran, and "
          + "nothing ran once more, as another run passed every step.\nA step writes files of the checkout, which "
      ),
      "\(told)")
    #expect(!told.contains("left to chance"), "\(told)")
  }
}

@Test func aFailureThatPassesTheSecondTimeIsToldAsLeftToChance() throws {
  let script = "case $* in *--all*)\n\(gateStopped("failed at p/a")) ;; esac"
  try withApp(gate: script) { folder, background in
    try runLate(background)
    #expect(text("\(folder)/told").contains("passed when those steps ran once more"))
    #expect(try background.read("app").lastPassed == nil)
  }
}

/// Only an end asked for is no end: a run the kernel kills for its memory would be begun again at every look, and
/// nobody told.
@Test func aRunThatIsKilledIsAFailureThatIsTold() throws {
  for script in ["kill -9 $$", "exit 137", "exit 143"] {
    try withApp(gate: script) { folder, background in
      try runLate(background)
      try background.run()
      #expect(
        text("\(folder)/ran") == "test --all --note on 1\ntest --all, told every step, on 1\n")
      #expect(text("\(folder)/told").contains("no step it names, as it ended with"))
    }
  }
}

@Test func aRunThatGaveWayIsNoEnd() throws {
  try withApp(gate: "exit 143") { folder, background in
    try FileManager.default.createDirectory(
      atPath: "\(background.folder)/logs", withIntermediateDirectories: true)
    let tip = try gitAnswer(["rev-parse", "main"], in: "\(folder)/repository")
    var known = Known()
    known.see(tip, at: Date())
    let before = known
    try FileManager.default.createDirectory(
      atPath: "\(background.folder)/known", withIntermediateDirectories: true)
    try background.run("app", tip: tip, givesWay: true, &known)
    #expect(text("\(folder)/ran") == "test --all --note --give-way on 1\n")
    #expect(known == before)
  }
}

/// The note an earlier commit still lacks is that commit's: it is forgotten once the first run of a later one ended,
/// though its second gives way.
@Test func theNoteOwedForAnEarlierCommitIsForgottenThoughTheSecondRunGivesWay() throws {
  let script = "[ -e again ] && exit 143; touch again\n\(gateStopped("stopped at p/build"))"
  try withApp(gate: script) { folder, background in
    for name in ["logs", "known"] {
      try FileManager.default.createDirectory(
        atPath: "\(background.folder)/\(name)", withIntermediateDirectories: true)
    }
    let tip = try gitAnswer(["rev-parse", "main"], in: "\(folder)/repository")
    var known = Known()
    known.owedNote = String(repeating: "1", count: 40)
    try background.run("app", tip: tip, givesWay: true, &known)
    #expect(
      text("\(folder)/ran")
        == "test --all --note --give-way on 1\ntest --all --give-way, told every step, on 1\n")
    #expect(known.owedNote == nil)
  }
}

/// Else the steps after the check would not run for the commit, and it would be taken as run. The second run notes
/// nothing, as a pass left to chance is no pass for GitHub to take.
@Test func afterAFailedCheckEveryStepIsRunTheSecondTime() throws {
  let script =
    "if [ -e again ]; then exit 0; fi; touch again\n\(gateStopped("stopped at p/build"))"
  try withApp(gate: script) { folder, background in
    try runLate(background)
    #expect(text("\(folder)/ran") == "test --all --note on 1\ntest --all, told every step, on 1\n")
  }
}

@Test func aFailureIsToldWhateverTheOutputsBytesAndThoughTheLastPassIsGone() throws {
  try withApp(gate: "printf '\\377\\n'\n\(gateStopped("failed at p/a"))") { folder, background in
    try FileManager.default.createDirectory(
      atPath: "\(background.folder)/known", withIntermediateDirectories: true)
    var known = Known()
    known.lastPassed = String(repeating: "1", count: 40)
    try background.write(known, of: "app")
    try runLate(background)
    #expect(text("\(folder)/told").contains("failed at p/a"))
    #expect(text("\(folder)/told").contains("git cannot list them"))
  }
}

/// What a gate printed goes to a session and to the user, so a key in it is told by its kind.
@Test func aKeyInAFailuresOutputIsToldByItsKind() throws {
  let script = "echo 'KEY=\(madeUpToken)'; echo 'gate: no file'; exit 1"
  try withApp(gate: script) { folder, background in
    try runLate(background)
    let told = text("\(folder)/told")
    #expect(told.contains("KEY=<a GitHub token>"), "\(told)")
    #expect(!showsAnyOfTheToken(told))
    // the subjects of the commits since the last pass
    var passed = try background.read("app")
    passed.lastPassed = try gitAnswer(["rev-parse", "HEAD"], in: "\(folder)/repository")
    try background.write(passed, of: "app")
    try write(["state": "2"], in: "\(folder)/repository")
    try commit("Take \(madeUpToken)", in: "\(folder)/repository")
    try program("echo 'gate: another'; exit 1", at: "\(folder)/gate")
    try runLate(background)
    let since = text("\(folder)/told")
    #expect(since.contains(" Take <a GitHub token>"), "\(since)")
    #expect(!showsAnyOfTheToken(since))
    // a message that quotes no output, as of an error, and one an older version kept
    var known = try background.read("app")
    known.undelivered = .init(text: "", since: Date())
    known.undelivered?.text = "of \(madeUpToken)"
    try background.write(known, of: "app")
    try background.run()
    let after = text("\(folder)/told")
    #expect(after.contains("of <a GitHub token>"), "\(after)")
    #expect(!showsAnyOfTheToken(after))
  }
  try withApp(gate: script) { folder, background in
    try write(["tell": "#!/bin/sh\nexit 3\n"], in: folder)
    // cut where the message is as long as an alert takes
    var known = Known()
    let long = String(repeating: "x", count: charactersOfAnAlert - 60)
    known.undelivered = .init(
      text: "\(long) \(madeUpToken)", since: Date().addingTimeInterval(-alertAfter))
    try FileManager.default.createDirectory(
      atPath: "\(background.folder)/known", withIntermediateDirectories: true)
    try background.write(known, of: "app")
    try background.run()
    let alerted = text("\(folder)/alerted")
    #expect(alerted.contains("xxx"), "\(alerted)")
    #expect(!showsAnyOfTheToken(alerted))
  }
}

/// What `one-gate reads` printed is kept for a session: the first 6000 characters from its steps' first line on or, where it
/// judged none, the last 3000. A key that the cut falls in is told by its kind, as the cut comes after.
@Test(arguments: [true, false])
func aKeyInWhatReadsPrintedIsToldByItsKind(isJudged: Bool) throws {
  func filled(_ count: Int) -> String { String(repeating: "x", count: count) }
  let key = "  KEY=\(madeUpToken)"
  let first = isJudged ? "app/unit reads files its reads do not name" : "gate: not judged"
  // ten characters of the token stand before the cut at the first 6000, and some thirty behind the one at the last 3000
  let lines =
    isJudged
    ? [first, filled(6000 - first.count - "\n\n  KEY=".count - 10), key, "after"]
    : [first, key, filled(2970)]
  let script = "printf '%s\\n' \(lines.map { "'\($0)'" }.joined(separator: " ")); exit 1"
  try withApp(gate: script) { folder, background in
    let tip = try gitAnswer(["rev-parse", "HEAD"], in: "\(folder)/repository")
    try FileManager.default.createDirectory(
      atPath: "\(background.folder)/logs", withIntermediateDirectories: true)
    var known = Known()
    known.tip = tip
    try background.judgeReads("app", tip: tip, gate: "g1", &known)
    let told = try #require(known.undeliveredReads?.text)
    #expect(told.contains(isJudged ? "xxx\n  KEY=<a GitHub \n" : "token>\nxxx"), "\(told)")
    #expect(!showsAnyOfTheToken(told))
  }
}

@Test func anAgentsWorktreeOnADriveThatIsAwayIsKept() throws {
  try withApp(gate: "exit 0") { folder, background in
    try git(
      ["worktree", "add", "--quiet", "--detach", "\(folder)/agents"], in: "\(folder)/projects/app")
    try FileManager.default.moveItem(atPath: "\(folder)/agents", toPath: "\(folder)/away")
    try runLate(background)
    try FileManager.default.moveItem(atPath: "\(folder)/away", toPath: "\(folder)/agents")
    #expect(try gitAnswer(["status", "--porcelain"], in: "\(folder)/agents").isEmpty)
  }
}

@Test func aWorktreeAKilledGitLeftLockedIsMadeAnew() throws {
  try withApp(gate: "exit 0") { folder, background in
    try runLate(background)
    let tip = try gitAnswer(["rev-parse", "main"], in: "\(folder)/repository")
    let worktree = "\(background.folder)/worktrees/app"
    let index = try gitAnswer(
      ["rev-parse", "--path-format=absolute", "--git-path", "index"], in: worktree)
    try Data().write(to: URL(fileURLWithPath: "\(index).lock"))
    _ = try background.worktree(of: "app", at: tip)
    #expect(try gitAnswer(["rev-parse", "HEAD"], in: worktree) == tip)
    // and one of a clone that was made again
    try FileManager.default.removeItem(atPath: "\(folder)/projects/app")
    try git(["clone", "--quiet", "\(folder)/repository", "\(folder)/projects/app"], in: folder)
    _ = try background.worktree(of: "app", at: tip)
    #expect(try gitAnswer(["rev-parse", "HEAD"], in: worktree) == tip)
  }
}

/// The clones of a machine moved to another folder leave each work tree pointing into the clone it was made from, where
/// the gate would leave its records, gone with that clone.
@Test func aWorktreeOfAnotherCloneThatKnowsTheCommitIsMadeAnewInTheClone() throws {
  try withApp(gate: "exit 0") { folder, background in
    try runLate(background)
    let tip = try gitAnswer(["rev-parse", "main"], in: "\(folder)/repository")
    let (clone, earlier) = ("\(folder)/projects/app", "\(folder)/earlier")
    try FileManager.default.moveItem(atPath: clone, toPath: earlier)
    try git(["clone", "--quiet", "\(folder)/repository", clone], in: folder)
    let worktree = "\(background.folder)/worktrees/app"
    // git's own way to have a moved clone's work tree point to where the clone stands now
    try git(["worktree", "repair", worktree], in: earlier)
    try git(["branch", "of-the-earlier"], in: earlier)
    try write(["state": "work in the earlier clone"], in: earlier)
    func gitFolder(_ place: String) throws -> String {
      try gitAnswer(["rev-parse", "--path-format=absolute", "--git-common-dir"], in: place)
    }
    try #require(try gitFolder(worktree) == gitFolder(earlier))

    _ = try background.worktree(of: "app", at: tip)
    #expect(try gitFolder(worktree) == gitFolder(clone))
    #expect(try gitAnswer(["rev-parse", "HEAD"], in: worktree) == tip)
    #expect(try gitAnswer(["branch", "--list", "of-the-earlier"], in: earlier) != "")
    #expect(text("\(earlier)/state") == "work in the earlier clone")

    // one of the clone's own is kept, with the builds in it
    try write([".git/info/exclude": "built\n"], in: clone)
    try write(["built": "a build"], in: worktree)
    _ = try background.worktree(of: "app", at: tip)
    #expect(text("\(worktree)/built") == "a build")
  }
}

@Test func aFailureNoSessionTakesIsKeptAndToldTheUserOnceAfterThreeHours() throws {
  try withApp(gate: gateStopped("failed at p/a")) { folder, background in
    try write(["tell": "#!/bin/sh\nexit 3\n"], in: folder)
    try runLate(background)
    var known = try background.read("app")
    #expect(known.undelivered != nil)
    #expect(text("\(folder)/alerted").isEmpty)
    known.undelivered?.since = Date().addingTimeInterval(-alertAfter)
    try background.write(known, of: "app")
    // another failure by then has waited as long
    try program(
      gateStopped("failed at p/b"), at: "\(folder)/gate")
    try write(["state": "2"], in: "\(folder)/repository")
    try commit("second", in: "\(folder)/repository")
    try runLate(background)
    let alerted = text("\(folder)/alerted")
    #expect(alerted.contains("failed at p/b"))
    try background.run()
    #expect(text("\(folder)/alerted") == alerted)
  }
}

/// A message told twice has the same work done twice, so it is sent again where the program that tells says that nothing was
/// sent, or did not start, and there alone. Where it is not known whether the session took it, the log says so once and
/// the user once, whose program is tried until it takes that.
@Test(
  arguments: [
    ("exit 0", nil, sends: 1, alerts: 0), ("echo 'two are open'; exit 3", nil, sends: 3, alerts: 0),
    (
      "echo 'no answer yet: see the inbox'; exit 75",
      "ended with exit status 75: no answer yet: see the inbox", sends: 1, alerts: 1
    ),
    (
      "echo 'broken pipe'; exit 255", "ended with exit status 255: broken pipe", sends: 1, alerts: 1
    ),
    ("echo 'on its way'; kill -9 $$", "ended with signal 9: on its way", sends: 1, alerts: 1),
  ] as [(String, String?, sends: Int, alerts: Int)])
func aMessageIsSentAgainOnlyWhereNothingWasSent(
  tell: String, notKnown: String?, sends: Int, alerts: Int
) throws {
  try withApp(gate: gateStopped("failed at p/a")) { folder, background in
    let said = Said()
    background.say = { line in said.lines.withLock { $0.append("\(line)") } }
    try program("echo sent >>'\(folder)/told'\n\(tell)", at: "\(folder)/tell")
    // the user's own program fails at the first look, and is tried again at the next
    try program("exit 1", at: "\(folder)/alert")
    try runLate(background)
    try program(
      "echo \"$*\" >>'\(folder)/alerted'; echo end >>'\(folder)/alerts'", at: "\(folder)/alert")
    for _ in 1...2 { try background.run() }
    #expect(text("\(folder)/told") == String(repeating: "sent\n", count: sends))
    #expect(text("\(folder)/alerts") == String(repeating: "end\n", count: alerts))
    let lines = said.lines.withLock { $0 }
    #expect(
      lines.filter {
        $0.contains(
          "app: whether its session took what it was told is not known, so it is not sent again")
      }
      .count == alerts, "\(lines)")
    #expect(try (background.read("app").undelivered != nil) == (sends > 1))
    guard let notKnown else { return }
    let alerted = text("\(folder)/alerted")
    #expect(alerted.contains("不知道它的 session 有沒有收到通知，所以不會再送一次"), "\(alerted)")
    #expect(alerted.contains("\(folder)/tell \(notKnown)"), "\(alerted)")
    #expect(alerted.contains("failed at p/a"), "\(alerted)")
    #expect(lines.contains { $0.contains("\(folder)/tell \(notKnown)") }, "\(lines)")
  }
}

/// One that its bound ended may have sent the message. The bound is over at once, before or after the shell has run its first
/// line, so nothing is held of what it wrote but that it was not begun again. The alert that tells of it has its own bound.
@Test func aMessageWhoseProgramIsEndedByItsBoundIsNotSentAgain() throws {
  try withApp(gate: gateStopped("failed at p/a")) { folder, background in
    background.boundOfAMessage = 0
    try program("echo sent >>'\(folder)/told'; exec sleep 900", at: "\(folder)/tell")
    try runLate(background)
    let (told, alerted) = (text("\(folder)/told"), text("\(folder)/alerted"))
    #expect(alerted.contains("\(folder)/tell ended with \(End.stopped(after: 0))"), "\(alerted)")
    try background.run()
    #expect(text("\(folder)/told") == told)
    #expect(text("\(folder)/alerted") == alerted)
  }
}

/// The list is bounded, as an alert may fail for as long as nobody mends its program.
@Test func ofTheMessagesThatMayBeTakenTheOldestIsDroppedPastTheirBound() {
  var known = Known()
  func message(_ number: Int) -> Known.MaybeTaken { .init(text: "\(number)", why: "") }
  for number in 1...Known.maybeTakenAtMost { #expect(known.keep(message(number)) == nil) }
  #expect(known.keep(message(0)) == message(1))
  #expect(known.maybeTaken?.first == message(2))
  #expect(known.maybeTaken?.last == message(0))
  known.dropTheMaybeTaken(message(3))
  #expect(known.maybeTaken?.prefix(2) == [message(2), message(4)])
  for left in known.maybeTaken ?? [] { known.dropTheMaybeTaken(left) }
  #expect(known.maybeTaken == nil)
}

/// By its age, wherever its refusals put it among those that a look tries; and one that comes to wait is tried before those.
@Test func ofTheMessagesThatMayBeTakenTheOldestIsDroppedThoughAnotherIsTriedFirst() {
  var known = Known()
  func message(_ number: Int) -> Known.MaybeTaken { .init(text: "\(number)", why: "") }
  func inTurn() -> [String] { known.maybeTakenInTurn.map(\.text) }
  for number in 1...Known.maybeTakenAtMost { _ = known.keep(message(number)) }
  for _ in 1...2 { known.putBehindTheOthers(known.maybeTakenInTurn[0]) }
  #expect(inTurn().first == "3")
  #expect(inTurn().suffix(2) == ["1", "2"])
  #expect(known.keep(message(0))?.text == "1")
  #expect(inTurn().suffix(2) == ["0", "2"])
  // each is refused once before one is again
  for _ in 1..<Known.maybeTakenAtMost { known.putBehindTheOthers(known.maybeTakenInTurn[0]) }
  #expect(inTurn().first == "2")
}

/// What is known of `app` in a file that holds three messages of which it is not known whether its session has them.
private func threeThatMayBeTaken(in background: Background) throws -> [Known.MaybeTaken] {
  var known = try background.read("app")
  let messages = ["first", "second", "third"].map {
    Known.MaybeTaken(text: "the \($0) message", why: "no answer")
  }
  for message in messages { _ = known.keep(message) }
  try FileManager.default.createDirectory(
    atPath: "\(background.folder)/known", withIntermediateDirectories: true)
  try background.write(known, of: "app")
  return messages
}

/// Its program may refuse a text for what it holds, as at every look after: the texts behind it go all the same.
@Test func anAlertThatIsRefusedKeepsNoneOfTheLaterOnesFromTheUser() throws {
  try withApp(gate: "exit 0") { folder, background in
    let messages = try threeThatMayBeTaken(in: background)
    try program(
      "case \"$*\" in *'the second message'*) exit 1;; esac; echo \"$*\" >>'\(folder)/alerted'",
      at: "\(folder)/alert")
    try runLate(background)
    let alerted = text("\(folder)/alerted")
    #expect(alerted.contains("the first message"), "\(alerted)")
    #expect(alerted.contains("the third message"), "\(alerted)")
    #expect(try background.read("app").maybeTaken?.map(\.text) == [messages[1].text])
  }
}

/// As with no network, where its program ends by itself, after a wait it may be, whatever the text is.
@Test func ofTheAlertsThatWaitNoneIsTriedPastTwoThatFailOneAfterTheOther() throws {
  try withApp(gate: "exit 0") { folder, background in
    let messages = try threeThatMayBeTaken(in: background)
    try program("echo tried >>'\(folder)/alerted'; exit 1", at: "\(folder)/alert")
    try runLate(background)
    #expect(text("\(folder)/alerted") == "tried\ntried\n")
    #expect(try background.read("app").maybeTaken?.map(\.text) == messages.map(\.text))
  }
}

/// Each look ends at two, so a look that began with the same two would never come to the third.
@Test func twoAlertsThatAreRefusedForWhatTheyHoldAreTriedBehindTheOthersAtTheNextLook() throws {
  try withApp(gate: "exit 0") { folder, background in
    let messages = try threeThatMayBeTaken(in: background)
    try program(
      """
      case "$*" in
      *'the first message'*) said=first ;;
      *'the second message'*) said=second ;;
      *) said=third ;;
      esac
      echo $said >>'\(folder)/alerted'
      cp '\(background.folder)/known/app.json' '\(folder)/known-at-'$said
      [ $said = third ]
      """, at: "\(folder)/alert")
    try runLate(background)
    #expect(text("\(folder)/alerted") == "first\nsecond\n")
    // this program may be killed at the second, and the look after begins behind the first all the same
    let atTheSecond = text("\(folder)/known-at-second")
    #expect(atTheSecond.contains("\"refusal\" : 1"), "\(atTheSecond)")
    try background.run()
    #expect(text("\(folder)/alerted") == "first\nsecond\nthird\nfirst\nsecond\n")
    #expect(
      try background.read("app").maybeTaken?.map(\.text) == messages.prefix(2).map(\.text))
  }
}

/// The next would wait for the same program, as long again, or not start it either.
@Test(arguments: ["exec sleep 900", nil])
func ofTheAlertsThatWaitNoneIsTriedPastOneThatHasNoEndOfItsOwn(alert: String?) throws {
  try withApp(gate: "exit 0") { folder, background in
    let messages = try threeThatMayBeTaken(in: background)
    let said = Said()
    background.say = { line in said.lines.withLock { $0.append("\(line)") } }
    background.boundOfAnAlert = 0
    if let alert {
      try program(alert, at: "\(folder)/alert")
    } else {
      try FileManager.default.removeItem(atPath: "\(folder)/alert")
    }
    try runLate(background)
    let tried = said.lines.withLock { $0 }.filter { $0.contains("\(folder)/alert") }
    #expect(tried.count == 1, "\(tried)")
    #expect(try background.read("app").maybeTaken == messages)
  }
}

/// This program may be killed while an alert is under way: the file says by then that those before it went, and the look
/// after makes none of them again.
@Test func anAlertThatWentIsOutOfTheFileBeforeTheNextIsMade() throws {
  try withApp(gate: "exit 0") { folder, background in
    _ = try threeThatMayBeTaken(in: background)
    try program(
      """
      echo "$*" >>'\(folder)/alerted'
      cp '\(background.folder)/known/app.json' '\(folder)'/known-$(grep -c 'the .* message' '\(folder)/alerted')
      """, at: "\(folder)/alert")
    try runLate(background)
    let known = (1...3).map { text("\(folder)/known-\($0)") }
    #expect(known[0].contains("the first message"), "\(known)")
    #expect(!known[1].contains("the first message"), "\(known)")
    #expect(known[1].contains("the second message"), "\(known)")
    #expect(!known[2].contains("the second message"), "\(known)")
    #expect(known[2].contains("the third message"), "\(known)")
    #expect(try background.read("app").maybeTaken == nil)
  }
}

/// A message stands among them while it is under way: one that its session takes, or that is not sent, drops no other.
@Test(arguments: ["exit 0", "exit 3"])
func aMessageUnderWayDropsNoneOfThoseThatMayBeTaken(tell: String) throws {
  try withApp(gate: gateStopped("failed at p/a")) { folder, background in
    try program(tell, at: "\(folder)/tell")
    try program("exit 1", at: "\(folder)/alert")
    var known = try background.read("app")
    for number in 1...Known.maybeTakenAtMost {
      _ = known.keep(Known.MaybeTaken(text: "\(number)", why: "no answer"))
    }
    try FileManager.default.createDirectory(
      atPath: "\(background.folder)/known", withIntermediateDirectories: true)
    try background.write(known, of: "app")
    try runLate(background)
    #expect(
      try background.read("app").maybeTaken?.map(\.text) == known.maybeTaken?.map(\.text))
  }
}

/// Where the alert does not go at the look that sent the message, the look after may find another failure, or a pass, which
/// says nothing of the message that its session may never have had.
@Test(arguments: [gateStopped("failed at p/b"), "exit 0"])
func aMessageOfWhichItIsNotKnownStandsUntilTheUserIsTold(next: String) throws {
  try withApp(gate: gateStopped("failed at p/a")) { folder, background in
    try program("echo 'no answer yet'; exit 75", at: "\(folder)/tell")
    let alert = text("\(folder)/alert")
    try program("exit 1", at: "\(folder)/alert")
    try runLate(background)
    try program("exit 0", at: "\(folder)/tell")
    try program(next, at: "\(folder)/gate")
    try write(["state": "2"], in: "\(folder)/repository")
    try commit("second", in: "\(folder)/repository")
    try runLate(background)
    try write(["alert": alert], in: folder)
    try background.run()
    let alerted = text("\(folder)/alerted")
    #expect(alerted.contains("不知道它的 session 有沒有收到通知"), "\(alerted)")
    #expect(alerted.contains("failed at p/a"), "\(alerted)")
    try background.run()
    #expect(text("\(folder)/alerted") == alerted)
  }
}

/// A program that did not start sent nothing.
@Test func aMessageWhoseProgramDidNotStartIsSentAgain() throws {
  try withApp(gate: gateStopped("failed at p/a")) { folder, background in
    try FileManager.default.moveItem(atPath: "\(folder)/tell", toPath: "\(folder)/away")
    try runLate(background)
    #expect(try background.read("app").undelivered != nil)
    #expect(try background.read("app").maybeTaken == nil)
    #expect(text("\(folder)/alerted").isEmpty)
    try FileManager.default.moveItem(atPath: "\(folder)/away", toPath: "\(folder)/tell")
    try background.run()
    #expect(text("\(folder)/told").contains("failed at p/a"))
    #expect(try background.read("app").undelivered == nil)
  }
}

/// A background that is killed, or whose machine goes down, while a message is under way does not send it again: what it
/// keeps by then says that it is not known whether the session has it.
@Test func aMessageUnderWayAsTheBackgroundIsKilledIsNotSentAgain() throws {
  try withApp(gate: gateStopped("failed at p/a")) { folder, background in
    let kept = "\(background.folder)/known/app.json"
    try program(
      "echo sent >>'\(folder)/told'; cp '\(kept)' '\(folder)/at-the-kill'", at: "\(folder)/tell")
    try runLate(background)
    try write(["background/known/app.json": text("\(folder)/at-the-kill")], in: folder)
    try background.run()
    #expect(text("\(folder)/told") == "sent\n")
    #expect(
      text("\(folder)/alerted").contains("one-gate test-main was ended while \(folder)/tell ran"))
    #expect(try background.read("app").undelivered == nil)
    #expect(try background.read("app").maybeTaken == nil)
  }
}

@Test func aLongFailureNoSessionTakesIsAlertedCutToWhatTheAlertTakes() throws {
  let script = "echo 'gate: no file'; head -c 5900 /dev/zero | tr '\\0' x; exit 1"
  try withApp(gate: script) { folder, background in
    try write(["tell": "#!/bin/sh\nexit 3\n"], in: folder)
    try runLate(background)
    var known = try background.read("app")
    known.undelivered?.since = Date().addingTimeInterval(-alertAfter)
    try background.write(known, of: "app")
    try background.run()
    let alerted = text("\(folder)/alerted")
    #expect(alerted.contains("did not pass: no step it names"), "\(alerted)")
    #expect(alerted.contains("\(background.folder)/logs/app-"), "\(alerted)")
    #expect(alerted.hasSuffix("已省略）\n"), "\(alerted)")
  }
}

@Test func aRepositoryThatCannotBeFetchedIsToldTheUserAfterThreeHours() throws {
  try withApp(gate: "exit 0") { folder, background in
    try FileManager.default.removeItem(atPath: "\(folder)/repository")
    try background.run()
    var known = try background.read("app")
    #expect(known.fault != nil)
    known.fault?.since = Date().addingTimeInterval(-alertAfter)
    try background.write(known, of: "app")
    try background.run()
    #expect(text("\(folder)/alerted").contains("app 的背景完整 gate 已經 \(inChinese(alertAfter))無法執行"))
  }
}

/// Its gate is the former program's to run, whose schedule tells of GitHub's runs too; and so with a description of each.
/// What its session has not taken yet is told once the repository has moved, as its commands run nothing there before.
@Test(arguments: [
  ([:], "app: left out, as it has not moved to one-gate yet: its main has onegate.json"),
  (
    ["one-gate.json": "{}"],
    "app: left out, as it has moved to one-gate: its main has one-gate.json, and onegate.json still: "
  ),
])
func aRepositoryWithTheFormerDescriptionIsLeftOutAndWhatIsNotToldYetIsKept(
  more: [String: String], why: String
) throws {
  let files = more.merging(["onegate.json": "{}"]) { $1 }
  try withApp(gate: "exit 0", files: files, ci: ["all"]) { folder, background in
    let said = Said()
    background.say = { line in said.lines.withLock { $0.append("\(line)") } }
    #if os(Linux)
      let tip = try commitTheWorkflow(in: folder)
      try note("unit failed", "gate-failed", on: tip, in: folder)
    #endif
    // from before, when no session took them
    var known = try background.read("app")
    func old(_ text: String) -> Known.Undelivered { .init(text: text, since: Date()) }
    known.undelivered = old("The gate failed\nrun one-gate test")
    known.undeliveredNoEnd = old("GitHub ended no run\ngh run list")
    known.undeliveredReads = old("The reads miss a file\nadd it")
    try FileManager.default.createDirectory(
      atPath: "\(background.folder)/known", withIntermediateDirectories: true)
    try background.write(known, of: "app")
    try runLate(background)
    #expect(text("\(folder)/ran").isEmpty)
    #expect(text("\(folder)/told").isEmpty)
    let lines = said.lines.withLock { $0 }
    #expect(lines.contains { $0.contains(why) }, "\(lines)")
    let kept =
      "app: what its session has not taken yet is kept until onegate.json is gone from its main: "
    #expect(
      lines.filter { $0.contains(" is kept until ") }
        == ["The gate failed", "GitHub ended no run", "The reads miss a file"].map {
          "\(Line.passed(kept + $0))"
        })
    let left = try background.read("app")
    for message in Known.messages {
      #expect(left[keyPath: message] == known[keyPath: message])
    }

    // once it has moved each is told, but for what is over by then, which is told to nobody
    let repository = "\(folder)/repository"
    try git(["rm", "--quiet", "onegate.json"], in: repository)
    try write(["one-gate.json": "{}"], in: repository)
    try commit("the move", in: repository)
    try background.run()
    let told = text("\(folder)/told")
    #if os(Linux)
      // GitHub's machines run its gate: they ended no run of the move yet, and the failure they noted of the commit before
      // is newer than the kept one, which it is told in place of
      let isTold = ["unit failed", "GitHub ended no run", "The reads miss a file"]
      let isOver = ["The gate failed"]
    #else
      // this machine runs its gate, which passes once it has moved, so the failure is over; and no run of GitHub's is
      // waited for on macOS, so that one has no end is over too. Neither says anything of the reads
      let isTold = ["The reads miss a file"]
      let isOver = ["The gate failed", "GitHub ended no run"]
    #endif
    for message in isTold { #expect(told.contains(message), "\(told)") }
    for message in isOver { #expect(!told.contains(message), "\(told)") }
  }
}

/// No program runs a gate there until somebody deletes the old file, so the user is told, once, though an earlier fault was
/// told by then; a repository that has not moved yet is the former program's, and nobody is told.
@Test func theUserIsToldOfARepositoryThatHoldsBothDescriptions() throws {
  for holdsBoth in [true, false] {
    let files = ["onegate.json": "{}"].merging(holdsBoth ? ["one-gate.json": "{}"] : [:]) { $1 }
    try withApp(gate: "exit 0", files: files) { folder, background in
      var known = Known()
      known.fault = .init(text: "origin does not answer", since: Date())
      known.fault?.alerted = true
      known.undelivered = .init(text: "The gate failed", since: Date())
      try FileManager.default.createDirectory(
        atPath: "\(background.folder)/known", withIntermediateDirectories: true)
      try background.write(known, of: "app")
      try background.run()
      known = try background.read("app")
      #expect((known.fault != nil) == holdsBoth)
      #expect(text("\(folder)/alerted").isEmpty)
      known.fault?.since = Date().addingTimeInterval(-alertAfter)
      try background.write(known, of: "app")
      for _ in 1...2 { try background.run() }
      let alerted = text("\(folder)/alerted")
      let told =
        "app 的背景完整 gate 已經 \(inChinese(alertAfter))無法執行：\nit has moved to one-gate: its main has one-gate.json, "
        + "and onegate.json still: "
      #expect(alerted.components(separatedBy: told).count == (holdsBoth ? 2 : 1), "\(alerted)")
      #expect(alerted.contains("(git rm onegate.json)") == holdsBoth, "\(alerted)")
      // what its session has not taken yet stays kept, and a mend ends the fault
      #expect(text("\(folder)/told").isEmpty)
      #expect(try background.read("app").undelivered == known.undelivered)
      try git(["rm", "--quiet", "onegate.json"], in: "\(folder)/repository")
      try write(["one-gate.json": "{}"], in: "\(folder)/repository")
      try commit("the mend", in: "\(folder)/repository")
      try background.run()
      #expect(try background.read("app").fault == nil)
    }
  }
}

@Test func aGateThatRunsOnAnotherSystemAloneIsLeftToIt() throws {
  let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux
  try withApp(gate: "exit 1", systems: other.rawValue) { folder, background in
    try runLate(background)
    #expect(text("\(folder)/ran").isEmpty)
    #expect(try background.read("app").ran?.end == .notForThisSystem)
    #expect(text("\(folder)/told").isEmpty)
  }
}

@Test func aScheduleOfTheOtherMachineThatStoppedIsToldTheUserOnceUntilItIsBack() throws {
  try inFolder { folder in
    var background = try Background(
      words: ["/p", "--tell", "x", "--alert", "\(folder)/alert", "--watch", "far-host"],
      folder: folder,
      oneGate: "gate")
    background.ssh = "\(folder)/ssh"
    try FileManager.default.createDirectory(
      atPath: "\(folder)/known", withIntermediateDirectories: true)
    try program("echo \"$*\" >> '\(folder)/alerted'", at: "\(folder)/alert")
    let alerts = { text("\(folder)/alerted").split(separator: "\n").count }
    let now = Date()
    func watch(after seconds: TimeInterval, _ script: String) throws {
      try program(script, at: "\(folder)/ssh")
      background.watch(at: now.addingTimeInterval(seconds))
    }
    let sign = { (seconds: TimeInterval) in "echo \(Int(now.timeIntervalSince1970 + seconds))" }
    // what ssh warns of beside it is no part of the sign
    try watch(after: 0, "echo 'a warning' >&2; \(sign(0))")
    #expect(alerts() == 0)
    // one failed read long after the last good one is no silence of that machine
    try watch(after: 3 * silentAtMost, "exit 255")
    #expect(alerts() == 0)
    for minute in [1.0, 2, 3] {
      try watch(after: 4 * silentAtMost + minute * 60, "exit 255")
    }
    #expect(alerts() == 1)
    // what the user is to look at stands in it, as nobody else can answer a question on a Mac's screen
    #expect(text("\(folder)/alerted").contains("權限視窗"))
    // reached, and its sign is old; then back, and old again
    try watch(after: 5 * silentAtMost, sign(0))
    #expect(alerts() == 1)
    try watch(after: 5 * silentAtMost, sign(5 * silentAtMost))
    try watch(after: 7 * silentAtMost, sign(5 * silentAtMost))
    #expect(alerts() == 2)
    // no time, and no ssh at all: said, and no end of the look
    try watch(after: 7 * silentAtMost, "echo inf")
    background.ssh = "\(folder)/nothing"
    background.watch()
  }
}

@Test func aLookGivesASignOfLifeAndReadsTheOtherMachines() throws {
  try withApp(gate: "exit 0", watching: "far-host") { folder, background in
    let began = Int(Date().timeIntervalSince1970)
    try background.giveSigns()
    try runLate(background)
    #expect(
      text("\(folder)/asked").contains("far-host cat \(backgroundFolderInHome)/\(signOfLife)"))
    let sign = try #require(Int(text("\(background.folder)/\(signOfLife)")))
    // no range of the two times, which ends the whole test process where the clock was set back in between
    #expect(began <= sign)
    #expect(sign <= Int(Date().timeIntervalSince1970))
  }
}

@Test func theReadsAreHeldOnceForAGateAndEachWeekAfterAPass() {
  let now = Date()
  var known = Known()
  known.see("c1", at: now)
  #expect(!readsAreDue(for: known, gate: "g1", at: now))
  _ = known.note(.failed(at: "stopped at p/s"), of: "c1", at: now)
  #expect(!readsAreDue(for: known, gate: "g1", at: now))
  _ = known.note(.passed, of: "c1", at: now)
  #expect(readsAreDue(for: known, gate: "g1", at: now))
  known.reads = ReadsLook(gate: "g1", at: now, judged: false)
  #expect(!readsAreDue(for: known, gate: "g1", at: now))
  #expect(readsAreDue(for: known, gate: "g1", at: now.addingTimeInterval(readsTriedAgainAfter)))
  known.reads = ReadsLook(gate: "g1", at: now, judged: true)
  #expect(!readsAreDue(for: known, gate: "g1", at: now))
  #expect(readsAreDue(for: known, gate: "g2", at: now))
  #expect(readsAreDue(for: known, gate: "g1", at: now.addingTimeInterval(readsHoldFor)))
}

@Test func aFileMissingFromTheReadsIsToldAndThePassStands() throws {
  let script = """
    [ "$1" = reads ] || exit 0
    echo 'p: s passed (1s)'
    echo 'p/s reads files its reads do not name:'
    echo '  README.md, which it opened'
    exit 1
    """
  try withApp(gate: script) { folder, background in
    try runLate(background)
    var known = try background.read("app")
    let tip = known.tip
    try background.judgeReads("app", tip: tip, gate: "g1", &known)
    #expect(text("\(folder)/ran").hasSuffix("reads --give-way on 1\n"))
    #expect(known.lastPassed == tip)
    #expect(known.reads?.gate == "g1")
    let told = try #require(known.undeliveredReads?.text)
    #expect(
      told.contains("\np/s reads files its reads do not name:\n  README.md, which it opened\n"))
    #expect(!told.contains("s passed (1s)"))
    // a later commit's pass mends no reads, so what nobody took yet is still to be told
    _ = known.note(.passed, of: "later", at: Date())
    #expect(known.undeliveredReads?.text == told)
  }
}

/// A new failure that takes the place of one nobody took yet is alerted, though the user was alerted of that one: the
/// mark says the user was told of a failure, and of this one they were not.
@Test func aNewFailureInPlaceOfOneAlertedIsAlertedToo() throws {
  let script = """
    [ "$1" = reads ] || exit 0
    echo "p/s reads files its reads do not name:"
    echo "  $(cat "$(dirname "$0")/opened"), which it opened"
    exit 1
    """
  try withApp(gate: script) { folder, background in
    try write(["tell": "#!/bin/sh\nexit 3\n"], in: folder)
    try runLate(background)
    func judgedAndLate(_ opened: String) throws {
      var known = try background.read("app")
      try write(["opened": opened], in: folder)
      try background.judgeReads("app", tip: known.tip, gate: "g1", &known)
      known.undeliveredReads?.since = Date().addingTimeInterval(-alertAfter)
      try background.write(known, of: "app")
      try background.run()
    }
    try judgedAndLate("first.md")
    #expect(text("\(folder)/alerted").contains("first.md, which it opened"))
    #expect(try background.read("app").undeliveredReads?.alerted == true)
    try judgedAndLate("second.md")
    #expect(text("\(folder)/alerted").contains("second.md, which it opened"))
    // the same failure judged again a week later is no new one: the user was told of it
    let alerts = text("\(folder)/alerted")
    try judgedAndLate("second.md")
    #expect(text("\(folder)/alerted") == alerts)
  }
}

/// A run of one-gate reads that was not judged is told by the gate's last line, which says why: one for another reason
/// than the one alerted before is alerted, though its end is the same, and one for the same reason a day later is not.
@Test func readsNotJudgedAreAlertedOnceForEachReason() throws {
  let script = """
    [ "$1" = reads ] || exit 0
    echo "gate: $(cat "$(dirname "$0")/why")"
    exit 69
    """
  try withApp(gate: script) { folder, background in
    try write(["tell": "#!/bin/sh\nexit 3\n"], in: folder)
    try runLate(background)
    func judgedAndLate(_ why: String) throws {
      var known = try background.read("app")
      try write(["why": why], in: folder)
      try background.judgeReads("app", tip: known.tip, gate: "g1", &known)
      known.undeliveredReads?.since = Date().addingTimeInterval(-alertAfter)
      try background.write(known, of: "app")
      try background.run()
    }
    try judgedAndLate("one-gate reads needs strace on the PATH")
    #expect(text("\(folder)/alerted").contains("needs strace"))
    try judgedAndLate("the traced run stopped at p/build")
    #expect(text("\(folder)/alerted").contains("stopped at p/build"))
    // the same reason a day later is no new failure: the user was told of it
    let alerts = text("\(folder)/alerted")
    try judgedAndLate("the traced run stopped at p/build")
    #expect(text("\(folder)/alerted") == alerts)
  }
}

/// A run of one-gate reads that a signal or the machine ended prints a time or a size last, which differs each day: it is
/// told by its end, and the same end a day later is not alerted again.
@Test func readsNotJudgedAsTheyWereKilledAreAlertedOnce() throws {
  let script = """
    [ "$1" = reads ] || exit 0
    echo "gate: the log is read ($$s)"
    exit 137
    """
  try withApp(gate: script) { folder, background in
    try write(["tell": "#!/bin/sh\nexit 3\n"], in: folder)
    try runLate(background)
    for _ in 1...2 {
      var known = try background.read("app")
      try background.judgeReads("app", tip: known.tip, gate: "g1", &known)
      known.undeliveredReads?.since = Date().addingTimeInterval(-alertAfter)
      try background.write(known, of: "app")
      try background.run()
    }
    #expect(
      text("\(folder)/alerted").components(separatedBy: "one-gate reads on app's main").count == 2)
  }
}

/// It is begun again at a later look, so nothing is known of the reads yet.
@Test func aRunOfTheReadsThatGaveWayIsNotDone() throws {
  try withApp(gate: "[ \"$1\" = reads ] || exit 0; exit 143") { _, background in
    try runLate(background)
    var known = try background.read("app")
    try background.judgeReads("app", tip: known.tip, gate: "g1", &known)
    #expect(known.reads == nil)
    #expect(known.undeliveredReads == nil)
  }
}

@Test func readsThatWereNotJudgedAreToldAsThat() throws {
  let script = "[ \"$1\" = reads ] || exit 0; echo 'gate: one-gate reads needs strace'; exit 69"
  try withApp(gate: script) { _, background in
    try runLate(background)
    var known = try background.read("app")
    try background.judgeReads("app", tip: known.tip, gate: "g1", &known)
    #expect(known.reads?.judged == false)
    let told = try #require(known.undeliveredReads?.text)
    #expect(told.contains("It did not hold every step's reads"))
    #expect(told.contains("one-gate reads needs strace"))
  }
}

#if os(Linux)
  /// At the look after the pass, and once.
  @Test func theReadsAreJudgedAtTheLookAfterAPass() throws {
    try withApp(gate: "exit 0") { folder, background in
      background.isBusyInATest = false
      try runLate(background)
      for _ in 1...2 { try background.run() }
      let ran = text("\(folder)/ran").split(separator: "\n").filter { $0.hasPrefix("reads") }
      #expect(ran == ["reads --give-way on 1"])
    }
  }
#endif

/// No step failed, so nobody is told to mend one, and the commit is not run again.
@Test func aPassWhoseNoteWasNotPushedIsAPassAndItsNoteIsTriedAgain() throws {
  let script = "[ -e ../../noted ] || exit \(passedWithNoNote)"
  try withApp(gate: script) { folder, background in
    try runLate(background)
    let tip = try gitAnswer(["rev-parse", "main"], in: "\(folder)/repository")
    #expect(try background.read("app").lastPassed == tip)
    #expect(try background.read("app").owedNote == tip)
    try write(["noted": ""], in: background.folder)
    try background.run()
    try background.run()
    #expect(try background.read("app").owedNote == nil)
    #expect(text("\(folder)/ran") == "test --all --note on 1\ntest --all --note on 1\n")
    #expect(text("\(folder)/told").isEmpty)
  }
}

private let workflow = """
  jobs: {gate: {uses: at-least/one-gate/.github/workflows/gate-on-github.yml@v1, with: {systems: '["Linux", "macOS"]'}}}
  """

private let macWorkflow = workflow.replacingOccurrences(of: "\"Linux\", ", with: "")

/// Gives origin's main the workflow, and answers the commit.
private func commitTheWorkflow(_ workflow: String = workflow, in folder: String) throws -> String {
  let origin = "\(folder)/repository"
  try write([".github/workflows/gate.yml": workflow], in: origin)
  try commit("GitHub runs the gate", in: origin)
  return try gitAnswer(["rev-parse", "main"], in: origin)
}

/// As a job of GitHub's leaves it on origin.
private func note(_ text: String, _ ref: String, on commit: String, in folder: String) throws {
  try git(
    ["notes", "--ref=\(ref)", "add", "--force", "-m", text, commit], in: "\(folder)/repository")
}

// GitHub's machines run Linux alone, and `one-gate test-main` on macOS reads none of their notes
#if os(Linux)
  /// A workflow that does not parse names no systems: the look at the repository fails, saying where its parser
  /// stopped, rather than reading it as a workflow of none.
  @Test func aWorkflowThatDoesNotParseIsTheRepositorysFault() throws {
    try withApp(gate: "exit 1", ci: ["all"]) { folder, background in
      _ = try commitTheWorkflow("jobs: {gate: [\n", in: folder)
      try runLate(background)
      let fault = try background.read("app").fault?.text ?? ""
      #expect(
        fault.contains(".github/workflows/gate.yml does not parse as YAML (line 2"), "\(fault)")
      #expect(text("\(folder)/ran").isEmpty, "no one-gate test ran on this machine")
    }
  }

  @Test func aRepositoryWithTheWorkflowIsRunByGitHubAloneAndItsFailureToldOnce() throws {
    try withApp(gate: "exit 1", ci: ["all"]) { folder, background in
      let tip = try commitTheWorkflow(in: folder)
      try runLate(background)
      #expect(text("\(folder)/told").isEmpty, "nothing ended yet")

      let said = "https://github.com/o/app/actions/runs/7\n-- macOS\ngate: failed at p/a"
      try note(said, "gate-failed", on: tip, in: folder)
      try note("Linux: p", "gate/linux", on: tip, in: folder)
      for _ in 1...2 { try background.run() }
      let told = text("\(folder)/told")
      #expect(told.components(separatedBy: "GitHub's one-gate test --all on app's main").count == 2)
      #expect(told.contains("at \(tip.prefix(12)) did not pass: failed at p/a\n"))
      #expect(told.contains(said))

      // a run begun again passed: the failure's note stays and is no more the commit's end
      try note("macOS: p", "gate/macos", on: tip, in: folder)
      try background.run()
      #expect(try background.read("app").lastPassed == tip)
      #expect(text("\(folder)/told") == told)
      #expect(text("\(folder)/ran").isEmpty, "no one-gate test ran on this machine")
    }
  }

  /// A machine of the owner's notes macOS's failure in the same ref, which is told where that run was sent from; the
  /// former program did before the repository moved.
  @Test(arguments: ["one-gate", "onegate"])
  func aFailureAnUnattendedRunNotedIsNotTakenForGitHubs(noting: String) throws {
    try withApp(gate: "exit 1", ci: ["all"]) { folder, background in
      let linux = workflow.replacingOccurrences(of: "[\"Linux\", \"macOS\"]", with: "[\"Linux\"]")
      try #require(linux != workflow)
      let tip = try commitTheWorkflow(linux, in: folder)
      let own =
        "-- macOS\n\(noting) test --all --note --unattended, OneGate 0.42.1, ended 2026-12-22T19:00:00Z\n"
        + "gate: failed at app/ui"
      try note(own, "gate-failed", on: tip, in: folder)
      try runLate(background)
      #expect(text("\(folder)/told").isEmpty)
      #expect(try background.read("app").endedOnCI == nil)

      try note("page\n\(own)\n-- Linux\ngate: failed at p/a", "gate-failed", on: tip, in: folder)
      try background.run()
      let told = text("\(folder)/told")
      #expect(told.contains(" did not pass: failed at p/a\n"), "\(told)")
      #expect(!told.contains("app/ui"), "\(told)")
      // a section GitHub's own run left is told, though main's workflow names its system no more
      let named = "https://github.com/o/app/actions/runs/8\n-- macOS\ngate: failed at p/earlier"
      try write(["state": "2"], in: "\(folder)/repository")
      try commit("second", in: "\(folder)/repository")
      try note("\(named)\n\(own)", "gate-failed", on: "main", in: folder)
      try background.run()
      let later = text("\(folder)/told")
      #expect(later.contains(" did not pass: failed at p/earlier\n"), "\(later)")
      #expect(!later.contains("app/ui"), "\(later)")
    }
  }

  /// A failure on GitHub's machines told again a day later, while nobody took it, is no new failure: the user, alerted
  /// of it once, is not alerted again.
  @Test func aFailureOnGitHubToldAgainIsNotAlertedAgain() throws {
    try withApp(gate: "exit 1", ci: ["all"]) { folder, background in
      try write(["tell": "#!/bin/sh\nexit 3\n"], in: folder)
      let tip = try commitTheWorkflow(in: folder)
      try runLate(background)
      try note(
        "https://github.com/o/app/actions/runs/7\ngate: failed at p/a", "gate-failed", on: tip,
        in: folder)
      try background.run()
      var known = try background.read("app")
      known.undelivered?.since = Date().addingTimeInterval(-alertAfter)
      try background.write(known, of: "app")
      try background.run()
      #expect(text("\(folder)/alerted").contains("failed at p/a"))
      let alerts = text("\(folder)/alerted")
      try wait(25, background)
      try background.run()
      #expect(try background.read("app").undelivered?.text.contains("failed at p/a") == true)
      #expect(text("\(folder)/alerted") == alerts)
    }
  }

  /// The reminder that GitHub's run has no end, told again a day later while nobody took it, is not alerted again.
  @Test func noEndOnGitHubToldAgainIsNotAlertedAgain() throws {
    try withApp(gate: "exit 1", ci: ["all"]) { folder, background in
      try write(["tell": "#!/bin/sh\nexit 3\n"], in: folder)
      _ = try commitTheWorkflow(in: folder)
      try runLate(background)
      try wait(31, background)
      try background.run()
      var known = try background.read("app")
      #expect(known.undeliveredNoEnd?.text.contains("GitHub ended no run") == true)
      known.undeliveredNoEnd?.since = Date().addingTimeInterval(-alertAfter)
      try background.write(known, of: "app")
      try background.run()
      #expect(text("\(folder)/alerted").contains("GitHub ended no run"))
      let alerts = text("\(folder)/alerted")
      try wait(25, background)
      try background.run()
      #expect(text("\(folder)/alerted") == alerts)
    }
  }

  /// A failure on GitHub's machines, and main with no end of GitHub's run since, are two failures that stand together:
  /// each is held until it is delivered, each is alerted once, and their reminders a day later alert neither again.
  @Test func aFailureOnGitHubAndNoEndSinceAreEachAlertedOnce() throws {
    try withApp(gate: "exit 1", ci: ["all"]) { folder, background in
      try write(["tell": "#!/bin/sh\nexit 3\n"], in: folder)
      let first = try commitTheWorkflow(in: folder)
      try runLate(background)
      try note(
        "https://github.com/o/app/actions/runs/7\ngate: failed at p/a", "gate-failed", on: first,
        in: folder)
      try write(["state": "2"], in: "\(folder)/repository")
      try commit("second", in: "\(folder)/repository")
      try background.run()
      try wait(31, background)
      try background.run()
      var known = try background.read("app")
      #expect(known.undelivered?.text.contains("failed at p/a") == true)
      #expect(known.undeliveredNoEnd?.text.contains("GitHub ended no run") == true)
      known.undelivered?.since = Date().addingTimeInterval(-alertAfter)
      known.undeliveredNoEnd?.since = Date().addingTimeInterval(-alertAfter)
      try background.write(known, of: "app")
      try background.run()
      let alerts = text("\(folder)/alerted")
      #expect(alerts.contains("failed at p/a"))
      #expect(alerts.contains("GitHub ended no run"))
      for _ in 1...2 {
        try wait(25, background)
        try background.run()
      }
      #expect(text("\(folder)/alerted") == alerts)
    }
  }

  /// The message that GitHub's run has no end, which nobody took, is over once a run of the tip ends, though it failed.
  @Test func noEndOnGitHubIsOverOnceARunOfTheTipEnds() throws {
    try withApp(gate: "exit 1", ci: ["all"]) { folder, background in
      try write(["tell": "#!/bin/sh\nexit 3\n"], in: folder)
      let tip = try commitTheWorkflow(in: folder)
      try runLate(background)
      try wait(31, background)
      try background.run()
      #expect(try background.read("app").undeliveredNoEnd != nil)
      try note("gate: failed at p/a", "gate-failed", on: tip, in: folder)
      try background.run()
      let known = try background.read("app")
      #expect(known.undeliveredNoEnd == nil)
      #expect(known.undelivered?.text.contains("failed at p/a") == true)
    }
  }

  /// Moves what is known of GitHub's runs back, as if the hours had gone by.
  private func wait(_ hours: Double, _ background: Background) throws {
    var known = try background.read("app")
    let gone = hours * 3600
    known.unendedOnCI = known.unendedOnCI?.addingTimeInterval(-gone)
    known.toldOfNoEnd = known.toldOfNoEnd?.addingTimeInterval(-gone)
    known.told = known.told.map { Known.Told(what: $0.what, at: $0.at.addingTimeInterval(-gone)) }
    try background.write(known, of: "app")
  }

  private func tellings(_ folder: String, _ text: String) -> Int {
    OneGateBackgroundTests.text("\(folder)/told").components(separatedBy: text).count - 1
  }

  @Test(arguments: ["Linux", "macOS"])
  func mainThatGitHubNeverRunsIsToldEachDayUntilARunEnds(ran: String) throws {
    try withApp(gate: "exit 1", ci: ["app"]) { folder, background in
      let tip = try commitTheWorkflow(in: folder)
      try note("\(ran): p", "gate/\(ran.lowercased())", on: tip, in: folder)
      let told = { tellings(folder, "GitHub ended no run") }
      try background.run()
      // a commit just after the day's one run waits a day for the next, and then for its end
      try wait(29, background)
      try background.run()
      #expect(told() == 0)
      try wait(1, background)
      for _ in 1...2 { try background.run() }
      #expect(told() == 1)
      // commits that come meanwhile begin no new wait
      try write(["state": "2"], in: "\(folder)/repository")
      try commit("second", in: "\(folder)/repository")
      try background.run()
      #expect(told() == 1)
      try wait(24, background)
      try background.run()
      #expect(told() == 2)

      for system in ["linux", "macos"] {
        try note("p", "gate/\(system)", on: "main", in: folder)
      }
      try background.run()
      #expect(try background.read("app").unendedOnCI == nil)
    }
  }

  /// Pushes outpace the runs: the tip is seconds old, though main has had no pass for a day.
  @Test func aRunThatEndedBehindTheTipIsToldAndShowsGitHubAtWork() throws {
    try withApp(gate: "exit 1", ci: ["app"]) { folder, background in
      let first = try commitTheWorkflow(in: folder)
      try background.run()
      try wait(13, background)
      try note("gate: failed at p/a", "gate-failed", on: first, in: folder)
      try write(["state": "2"], in: "\(folder)/repository")
      try commit("second", in: "\(folder)/repository")
      try background.run()
      let told = text("\(folder)/told")
      #expect(told.contains("app's main at \(first.prefix(12)) did not pass: failed at p/a"))
      #expect(!told.contains("GitHub ended no run"))
    }
  }

  /// Else the commits it passed for are named among those the failure may come from.
  @Test func aPassBetweenTwoLooksIsTheOneAFailureIsToldFrom() throws {
    try withApp(gate: "exit 1", ci: ["app"]) { folder, background in
      let origin = "\(folder)/repository"
      func next(_ state: String) throws -> String {
        try write(["state": state], in: origin)
        try commit("state \(state)", in: origin)
        return try gitAnswer(["rev-parse", "main"], in: origin)
      }
      func pass(_ commit: String) throws {
        for system in ["linux", "macos"] { try note("p", "gate/\(system)", on: commit, in: folder) }
      }
      try pass(try commitTheWorkflow(in: folder))
      try background.run()
      _ = try next("2")
      let unseen = try next("3")
      try pass(unseen)
      let failed = try next("4")
      try note("gate: failed at p/a", "gate-failed", on: failed, in: folder)
      try background.run()
      let told = text("\(folder)/told")
      #expect(told.contains("since the last full pass, \(unseen.prefix(12)),"), "\(told)")
      #expect(told.contains("state 4"))
      #expect(!told.contains("state 2"), "\(told)")
    }
  }

  /// A commit with no description fails on GitHub's machines before any step, which is to be told all the same, and
  /// nothing is run for it here.
  @Test func aFailureBeforeAnyStepIsTold() throws {
    try withApp(gate: "exit 1", files: [:], ci: ["app"]) { folder, background in
      let tip = try commitTheWorkflow(in: folder)
      try note("its machine was not made ready", "gate-failed", on: tip, in: folder)
      try background.run()
      #expect(
        text("\(folder)/told").contains(
          "no step it names, its last line: its machine was not made ready"))
      #expect(text("\(folder)/ran") == "")
      #expect(try background.read("app").fault == nil)
    }
  }

  /// A note git lists and does not give, as of a clone that lost its object: the failure is told all the same. One it
  /// gives no list of is none, as where origin has no such note yet.
  @Test func aNoteOfGitHubsThatCannotBeReadIsToldAsThat() throws {
    try withApp(gate: "exit 1", ci: ["app"]) { folder, background in
      let tip = try commitTheWorkflow(in: folder)
      try note("gate: failed at p/a", "gate-failed", on: tip, in: folder)
      let clone = "\(folder)/projects/app"
      // as the look fetches them, so that it fetches nothing of what is lost
      try git(
        ["fetch", "--quiet", "origin", "+refs/notes/gate-failed:refs/notes/one-gate-ci-failed"],
        in: clone)
      func lose(_ object: String) throws {
        let id = try gitAnswer(["rev-parse", object], in: clone)
        try FileManager.default.removeItem(
          atPath: "\(clone)/.git/objects/\(id.prefix(2))/\(id.dropFirst(2))")
      }
      try lose("refs/notes/one-gate-ci-failed:\(tip)")
      try background.run()
      #expect(
        text("\(folder)/told").contains(
          "at \(tip.prefix(12)) did not pass: no step it names, its last line: its note cannot be read"
        ), "\(text("\(folder)/told"))")
      #expect(try background.read("app").fault == nil)
      #expect(try background.read("app").endedOnCI == tip)

      try FileManager.default.removeItem(atPath: "\(background.folder)/known/app.json")
      try lose("refs/notes/one-gate-ci-failed^{tree}")
      try background.run()
      let known = try background.read("app")
      #expect(known.fault == nil)
      #expect(known.endedOnCI == nil)
    }
  }

  /// A look reads the notes back to the newest end and no further: one before it is no end any more, whatever it holds.
  @Test func aNoteBeforeTheNewestEndIsNotRead() throws {
    try withApp(gate: "exit 1", ci: ["app"]) { folder, background in
      let older = try commitTheWorkflow(in: folder)
      try note("gate: failed at p/older", "gate-failed", on: older, in: folder)
      try write(["state": "2"], in: "\(folder)/repository")
      try commit("second", in: "\(folder)/repository")
      try note("gate: failed at p/newer", "gate-failed", on: "main", in: folder)
      let clone = "\(folder)/projects/app"
      try git(
        [
          "fetch", "--quiet", "origin", "+refs/heads/main:refs/one-gate/due",
          "+refs/notes/gate-failed:refs/notes/one-gate-due-failed",
        ], in: clone)
      let id = try gitAnswer(["rev-parse", "refs/notes/one-gate-due-failed:\(older)"], in: clone)
      try FileManager.default.removeItem(
        atPath: "\(clone)/.git/objects/\(id.prefix(2))/\(id.dropFirst(2))")
      // one-gate due's look, to which a note that cannot be read is an error
      let notes = try MainsNotes(fetchedInto: clone, to: .ofDue, refused: { throw $0 })
      let tip = try gitAnswer(["rev-parse", "main"], in: "\(folder)/repository")
      let ends = try notes.onGitHub(running: [.linux], tip: tip)
      #expect(ends.ended == .failed(tip))
      #expect(ends.noteOfTheFailure(tip) == "gate: failed at p/newer")
    }
  }

  @Test func failuresOfNoStepAreTheSameOneOnlyWhenTheyEndAlike() throws {
    try withApp(gate: "exit 1", ci: ["app"]) { folder, background in
      _ = try commitTheWorkflow(in: folder)
      for (state, end) in [("2", "no apt"), ("3", "no apt"), ("4", "no Xcode")] {
        try write(["state": state], in: "\(folder)/repository")
        try commit(state, in: "\(folder)/repository")
        try note(end, "gate-failed", on: "main", in: folder)
        try background.run()
      }
      #expect(tellings(folder, "its last line: no apt") == 1)
      #expect(tellings(folder, "its last line: no Xcode") == 1)
    }
  }
#endif

#if os(Linux)
  /// On the machine that has strace, whichever machine tells of GitHub's runs; a gate of macOS alone has no reads.
  @Test(arguments: [
    (["linux", "macos"], workflow, 1), (["macos"], macWorkflow, 0),
    // a comment that names Linux is no system of the call's, whose pass GitHub's notes would be waited for
    (["macos"], "# \"Linux\" runs elsewhere\n" + macWorkflow, 0),
  ])
  func theReadsOfAGateGitHubRunsAreJudgedHere(
    passed: [String], workflow: String, judged: Int
  ) throws {
    try withApp(gate: "exit 0", ci: ["other"]) { folder, background in
      background.isBusyInATest = false
      _ = try commitTheWorkflow(workflow, in: folder)
      for system in passed { try note("p", "gate/\(system)", on: "main", in: folder) }
      for _ in 1...2 { try background.run() }
      #expect(text("\(folder)/ran").components(separatedBy: "reads --give-way").count - 1 == judged)
      #expect(text("\(folder)/told").isEmpty)
      // every system the call names passed on GitHub
      #expect(try background.read("app").lastPassed != nil)
    }
  }
#endif

@Test func aWordTheProgramDoesNotTakeIsRefused() {
  for words in [
    [], ["projects", "--tell", "a", "--alert", "b"], ["/p", "--tell", "a"],
    ["/p", "--tell", "a", "--alert", "b", "--word", "c=d"],
    ["/p", "--tell", "a", "--alert", "b", "--repository", "/is/no/clone"],
  ] {
    #expect(throws: Refused.self) { try Background(words: words, folder: "/f", oneGate: "gate") }
  }
}

// GitHub's machines run Linux alone, and `one-gate test-main` on macOS reads none of their notes
#if os(Linux)
  /// A repository of settings stands in the home folder: nobody was told that its run on GitHub's machines failed.
  @Test func aRepositoryOutsideTheFolderIsToldOfByItsOwnName() throws {
    try withApp(gate: "exit 1") { folder, _ in
      let tip = try commitTheWorkflow(in: folder)
      try note("gate: failed at p/a", "gate-failed", on: tip, in: folder)
      try run(
        ["mv", "\(folder)/projects/app", "\(folder)/home-files"], output: .ofThisProcess,
        errors: .ofThisProcess)
      let words = [
        "\(folder)/projects", "--tell", "\(folder)/tell", "--alert", "\(folder)/alert", "--ci",
        "all",
        "--repository", "\(folder)/home-files",
      ]
      let background = try Background(
        words: words, folder: "\(folder)/background", oneGate: "\(folder)/gate")
      try background.run()
      #expect(
        text("\(folder)/told").hasPrefix(
          "linux --from one-gate home-files GitHub's one-gate test --all on home-files's main"))

      // two of one name would share what is known of them
      try git(
        ["clone", "--quiet", "\(folder)/repository", "\(folder)/projects/home-files"], in: folder)
      #expect(throws: Refused.self) {
        try Background(words: words, folder: "\(folder)/background", oneGate: "gate")
      }
    }
  }
#endif

/// The files of the folder whose names start so.
private func kept(_ start: String, in folder: String) throws -> [String] {
  try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasPrefix(start) }
    .sorted()
}

/// A known file that cannot be read is kept beside under a name of its own and told at once, not written over untold;
/// a second one keeps the first, and an alert that did not go is sent at the next look.
@Test func aKnownFileThatCannotBeReadIsKeptAndTold() throws {
  try withApp(gate: "exit 0") { folder, background in
    let known = "\(background.folder)/known"
    try FileManager.default.createDirectory(atPath: known, withIntermediateDirectories: true)
    try program("exit 1", at: "\(folder)/alert")
    try write(["known/app.json": "{ broken"], in: background.folder)
    try background.run()
    let first = try #require(try kept("app.json.unreadable-", in: known).first)
    #expect(text("\(known)/\(first)") == "{ broken")
    #expect(text("\(folder)/alerted").isEmpty)

    try program("echo \"$*\" >> '\(folder)/alerted'", at: "\(folder)/alert")
    try background.run()
    #expect(text("\(folder)/alerted").contains("known/\(first)"), "\(text("\(folder)/alerted"))")
    try background.run()
    #expect(
      text("\(folder)/alerted").split(separator: "\n").count == 1, "\(text("\(folder)/alerted"))")

    try write(["known/app.json": "{ broken again"], in: background.folder)
    try background.run()
    let both = try kept("app.json.unreadable-", in: known)
    #expect(both.count == 2, "\(both)")
    #expect(both.map { text("\(known)/\($0)") }.sorted() == ["{ broken", "{ broken again"])
  }
}

/// The fresh known file holds the alert before it is tried, so a signal that ends the look while the alert runs
/// leaves it to the next look.
@Test func theAlertOfAnUnreadableKnownFileIsWrittenBeforeItIsTried() throws {
  try withApp(gate: "exit 0") { folder, background in
    try FileManager.default.createDirectory(
      atPath: "\(background.folder)/known", withIntermediateDirectories: true)
    try write(["known/app.json": "{ broken"], in: background.folder)
    // the alert sees the file as it is while it runs
    try program(
      "cat '\(background.folder)/known/app.json' > '\(folder)/seen'; exit 1", at: "\(folder)/alert")
    _ = try background.read("app")
    #expect(text("\(folder)/seen").contains("unsentAlert"), "\(text("\(folder)/seen"))")
  }
}

/// The watch's own file that cannot be read is kept beside and told, not written over untold, so the user knows a
/// silence may be told again.
@Test func theWatchsFileThatCannotBeReadIsKeptAndTold() throws {
  try withApp(gate: "exit 0", watching: "far-host") { folder, background in
    let known = "\(background.folder)/known"
    try FileManager.default.createDirectory(atPath: known, withIntermediateDirectories: true)
    try write(["known/.watched.json": "{ broken"], in: background.folder)
    background.watch()
    let kept = try kept(".watched.json.unreadable-", in: known)
    #expect(kept.count == 1)
    #expect(text("\(known)/\(kept.first ?? "")") == "{ broken")
    #expect(
      text("\(folder)/alerted").contains("known/.watched.json.unreadable-"),
      "\(text("\(folder)/alerted"))")
  }
}

/// The watch's fresh file holds the alert that its old one could not be read before the alert is tried, so a look
/// that ends while the alert runs leaves it to the next.
@Test func theAlertOfAnUnreadableWatchFileIsWrittenBeforeItIsTried() throws {
  try withApp(gate: "exit 0", watching: "far-host") { folder, background in
    try FileManager.default.createDirectory(
      atPath: "\(background.folder)/known", withIntermediateDirectories: true)
    try write(["known/.watched.json": "{ broken"], in: background.folder)
    // the alert sees the file as it is while it runs
    try program(
      "cat '\(background.folder)/known/.watched.json' > '\(folder)/seen'; exit 1",
      at: "\(folder)/alert")
    background.watch()
    #expect(text("\(folder)/seen").contains("unsentAlert"), "\(text("\(folder)/seen"))")
  }
}

/// An alert that went is written as gone before the sign is read, so a look that ends while ssh or a silence's alert runs
/// leaves it not to be sent twice: whether the file could not be read or an earlier look left the alert unsent.
@Test(arguments: ["{ broken", #"{"alerted": false, "unsentAlert": "earlier"}"#])
func anAlertThatWentIsWrittenAsGoneBeforeTheSignIsRead(file: String) throws {
  try withApp(gate: "exit 0", watching: "far-host") { folder, background in
    try FileManager.default.createDirectory(
      atPath: "\(background.folder)/known", withIntermediateDirectories: true)
    try write(["known/.watched.json": file], in: background.folder)
    // ssh sees the file as it is while it runs
    try program(
      "cat '\(background.folder)/known/.watched.json' > '\(folder)/seen'; date +%s",
      at: "\(folder)/ssh")
    background.watch()
    #expect(!text("\(folder)/alerted").isEmpty)
    #expect(!text("\(folder)/seen").contains("unsentAlert"), "\(text("\(folder)/seen"))")
  }
}

/// A second run begun in the same second as the first keeps the first one's log, each told by its own path.
@Test func twoRunsOfOneSecondKeepALogEach() throws {
  try withApp(gate: "echo \"run $$\"; exit 1") { folder, background in
    try runLate(background)
    let logs = try FileManager.default.contentsOfDirectory(atPath: "\(background.folder)/logs")
      .filter { $0.hasPrefix("app-") }
    #expect(logs.count == 2, "\(logs)")
    #expect(Set(logs.map { text("\(background.folder)/logs/\($0)") }).count == 2, "\(logs)")
  }
}

// GitHub's machines run Linux alone, and `one-gate test-main` on macOS reads none of their notes
#if os(Linux)
  /// A private repository whose workflow is taken away is run here from its next commit on, though the looks at GitHub's
  /// runs noted a pass of the commit before it.
  @Test func aRepositoryWhoseWorkflowIsTakenAwayIsRunHereFromItsNextCommit() throws {
    try withApp(gate: "exit 0", ci: ["all"]) { folder, background in
      background.isBusyInATest = false
      let onGitHub = try commitTheWorkflow(in: folder)
      for system in ["linux", "macos"] { try note("p", "gate/\(system)", on: onGitHub, in: folder) }
      try background.run()
      #expect(try background.read("app").lastPassed == onGitHub)
      #expect(!text("\(folder)/ran").contains("test --all"))

      let origin = "\(folder)/repository"
      try git(["rm", "--quiet", ".github/workflows/gate.yml"], in: origin)
      try commit("the full gate runs on the machines", in: origin)
      try runLate(background)
      #expect(text("\(folder)/ran").contains("test --all --note on 1\n"))
      let tip = try gitAnswer(["rev-parse", "main"], in: origin)
      #expect(try background.read("app").ran == Known.Ran(commit: tip, end: .passed))
    }
  }
#endif

/// git-crypt's filter fails in a worktree, which holds no key: here filters that fail everywhere stand for it, the
/// default key's and a named one's. The worktree holds the committed bytes, and git reads them so in each program the
/// background starts there, a file touched included.
@Test func aCloneGitCryptUnlockedIsRunWithItsFilesAsCommitted() throws {
  let status =
    "touch secret named; git status --porcelain >> \"$(dirname \"$0\")/status\"; echo \"ended $?\" >> \"$(dirname \"$0\")/status\"; "
    + "git show --textconv HEAD -- secret > /dev/null; echo \"shown $?\" >> \"$(dirname \"$0\")/status\""
  try withApp(gate: status, asked: status) { folder, background in
    background.isBusyInATest = false
    let origin = "\(folder)/repository"
    try write(
      [
        ".gitattributes": "secret filter=git-crypt diff=git-crypt\nnamed filter=git-crypt-me\n",
        "secret": "ciphertext", "named": "ciphertext of a named key",
      ], in: origin)
    try commit("secrets", in: origin)
    let clone = "\(folder)/projects/app"
    for filter in ["git-crypt", "git-crypt-me"] {
      for (key, value) in [("smudge", "false"), ("clean", "false"), ("required", "true")] {
        try git(["config", "filter.\(filter).\(key)", value], in: clone)
      }
    }
    try git(["config", "diff.git-crypt.textconv", "false"], in: clone)
    try runLate(background)
    #expect(text("\(folder)/ran") == "test --all --note on 1\n")
    #expect(text("\(background.folder)/worktrees/app/secret") == "ciphertext")
    #expect(text("\(background.folder)/worktrees/app/named") == "ciphertext of a named key")
    #expect(
      text("\(folder)/status") == "ended 0\nshown 0\nended 0\nshown 0\n",
      "one-gate systems, then one-gate test --all")
  }
}

/// GitHub's machines run Linux alone: on macOS a repository with a workflow is run here, as one with none, whatever its
/// workflow names.
@Test func onMacOSARepositoryWithAWorkflowIsRunHere() throws {
  try withApp(gate: "exit 0", ci: ["all"]) { folder, background in
    background.isBusyInATest = false
    _ = try commitTheWorkflow(in: folder)
    try runLate(background)
    #expect(
      text("\(folder)/ran") == (GateSystem.current == .macOS ? "test --all --note on 1\n" : ""))
  }
}
