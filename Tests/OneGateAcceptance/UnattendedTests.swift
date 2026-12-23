import Foundation
import OneGate
import OneGateFixtures
import Testing

private let system = GateSystem.current.rawValue

/// A clone as another program makes it on the machine a whole gate is sent to: `origin` is where the notes go, and the
/// runs' outputs are kept in `home`.
private struct Sent {
  let origin: String
  let clone: String
  let home: String

  /// As in the container, which the whole gate on Linux is run in, as no test here has docker.
  func onegate(_ words: String...) throws -> (end: End, text: String) {
    try attempt(
      ["\(try folderOfOnegate())/onegate"] + words, in: clone,
      // a gate that is killed leaves its folder, which goes with the test's
      environment: .ofThisProcess(adding: [
        "ONEGATE_CONTAINER": "a test", "HOME": home, "TMPDIR": home,
      ]))
  }

  func unattended() throws -> (end: End, text: String, last: String) {
    let ran = try onegate("test", "--all", "--note", "--unattended")
    return (ran.end, ran.text, String(ran.text.split(separator: "\n").last ?? ""))
  }

  /// With `programs`, each a shell's lines by its name, first on the PATH, out of the folder `bin` of the home. `isInside`
  /// says that it is as in the container.
  func onegate(
    beside programs: [String: String], isInside: Bool = true, _ words: String...
  ) throws -> (end: End, text: String) {
    try running(
      "\(try folderOfOnegate())/onegate", beside: programs, isInside: isInside, words)
  }

  func running(
    _ program: String, beside programs: [String: String], isInside: Bool = true, _ words: [String]
  ) throws -> (end: End, text: String) {
    for (name, script) in programs {
      try write(["bin/\(name)": "#!/bin/sh\nbeside=${0%/*}\n\(script)\n"], in: home)
      try makeExecutable("\(home)/bin/\(name)")
    }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    return try attempt(
      ["env"] + (isInside ? ["ONEGATE_CONTAINER=a test"] : onThisMachine())
        + [program] + words, in: clone,
      environment: .ofThisProcess(adding: ["HOME": home, "PATH": "\(home)/bin:\(path)"]))
  }

  /// With nothing that names a committer to git but the clone's own configuration and `given`, variables as env takes
  /// them.
  func withNoNameOfGits(naming given: [String], _ words: String...) throws -> (
    end: End, text: String
  ) {
    try attempt(
      ["env"]
        + ["GIT_COMMITTER_NAME", "GIT_COMMITTER_EMAIL", "EMAIL", "XDG_CONFIG_HOME"].flatMap {
          ["-u", $0]
        }
        + given + ["\(try folderOfOnegate())/onegate"] + words, in: clone,
      environment: .ofThisProcess(adding: [
        "ONEGATE_CONTAINER": "a test", "HOME": home, "GIT_CONFIG_NOSYSTEM": "1",
      ]))
  }

  #if os(Linux)
    /// As on a machine whose docker is the script `docker`, which has the whole gate begin outside its container.
    func onegate(withDocker docker: String, _ words: String...) throws -> (end: End, text: String) {
      try write(["bin/docker": "#!/bin/sh\n\(docker)\n"], in: home)
      try makeExecutable("\(home)/bin/docker")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      return try attempt(
        ["env"] + onThisMachine() + ["\(try folderOfOnegate())/onegate"] + words, in: clone,
        environment: .ofThisProcess(adding: ["HOME": home, "PATH": "\(home)/bin:\(path)"]))
    }
  #endif

  /// Why the commit failed, by the note's section of this system: its lines but the first, which holds a time.
  func failure() throws -> [String] {
    let note = try #require(note("gate-failed"))
    let lines = note.split(separator: "\n").map(String.init)
    try #require(lines.count > 2, "\(note)")
    try #require(lines[0] == "-- \(system)", "\(note)")
    try #require(
      lines[1].hasPrefix("onegate test --all --note --unattended, OneGate "), "\(note)")
    return Array(lines.dropFirst(2))
  }

  func note(_ ref: String) -> String? {
    try? gitAnswer(["notes", "--ref=\(ref)", "show", "main"], in: origin)
  }
}

/// `script` is the gate's one step, `src/unit`.
private func withAGate(
  _ script: String, checks: [String] = [], files: [String: String] = [:],
  _ work: (Sent) throws -> Void
) throws {
  let gate = describedGate(describedStep("unit", script), checks: checks)
  try inRepository(["src/a": "1", "onegate.json": gate].merging(files) { $1 }) { origin in
    let folder = URL(fileURLWithPath: origin).deletingLastPathComponent().path
    let sent = Sent(origin: origin, clone: "\(folder)/clone", home: "\(folder)/home")
    try FileManager.default.createDirectory(atPath: sent.home, withIntermediateDirectories: true)
    try git(["clone", "--quiet", origin, sent.clone], in: folder)
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: sent.clone)
    }
    try work(sent)
  }
}

/// A note is built in a ref of the clone's own, which no signal leaves: one that comes as git has written it of what
/// origin's has, one in its push, or one in its deletion, whose git it then ends.
@Test(arguments: ["writing", "push", "deletion"])
func aSignalInTheMakingOfANoteLeavesNoRefOfIt(at: String) throws {
  try withAGate("true") { sent in
    try git(
      ["notes", "--ref=gate/\(system.lowercased())", "add", "--message", "of another run", "main"],
      in: sent.origin)
    let git = """
      now=
      case " $* " in
        *" push "*) now=push ;;
        *" update-ref -d refs/notes/gate-unpushed/"*) now=deletion ;;
        *" update-ref refs/notes/gate-unpushed/"*) now=writing ;;
      esac
      if [ "$now" = \(at) ] && [ ! -e "$beside/refs" ]; then
        [ $now != writing ] || /usr/bin/git "$@"
        /usr/bin/git for-each-ref "--format=%(refname)" >"$beside/refs"
        kill -TERM $PPID
        sleep 20
      fi
      exec /usr/bin/git "$@"
      """
    let ran = try sent.onegate(beside: ["git": git], "test", "--all", "--note")
    #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
    #expect(ran.text.contains("\ngate: ended by SIGTERM, exit status 143, "), "\(ran.text)")
    #expect(!ran.text.contains("was not started"), "\(ran.text)")
    let own = "refs/notes/gate-unpushed/"
    let atTheSignal = try String(contentsOfFile: "\(sent.home)/bin/refs", encoding: .utf8)
    #expect(atTheSignal.contains(own), "\(atTheSignal)")
    let after = try gitAnswer(["for-each-ref", "--format=%(refname)"], in: sent.clone)
    #expect(!after.contains(own), "\(after)")
  }
}

/// Whose step `build` ships two files, tested by its step `uses`.
private let gateThatShips = [
  "onegate.json": describedGate(
    describedStep("build", "mkdir -p out && echo 1 >out/one && echo 2 >out/two")
      .replacingOccurrences(
        of: #""fix""#,
        with: #""ships": { "files": ["out/one", "out/two"], "tested-by": ["uses"] },"#
          + "\n          \"fix\""), describedStep("uses", "cat out/one out/two")),
  ".gitignore": "/out/\n",
]

/// A question to git that a signal ended or kept from its start.
private struct QuestionAtASignal: CustomTestStringConvertible, Sendable {
  let testDescription: String
  var gate = ["onegate.json": describedGate(describedStep("unit", "true"))]
  /// The runs of onegate, no signal in them, before the one that is signalled, and what is written after them.
  var before: [[String]] = []
  var written: [String: String] = [:]
  let words: [String]
  var isInside = true
  /// The shell's pattern of the question, among git's words.
  let question: String
  /// The shell's lines that git is in its place, where no signal comes.
  var answers = ""
  /// What is not to be said, as it would be the answer "there is none".
  let untrue: String

  static let all = [
    QuestionAtASignal(
      testDescription: "of the commit that holds the files that shipped", gate: gateThatShips,
      before: [["test", "--all"]], words: ["test", "--all"],
      question: "rev-parse --verify --quiet HEAD^{commit}*",
      untrue: "no commit holds the files, so it runs again"),
    QuestionAtASignal(
      testDescription: "of the files a step failed for at the last commit",
      gate: [
        "onegate.json": describedGate(
          describedStep("unit", "exit 1").replacingOccurrences(
            of: #""fix""#, with: "\"only-in-all\": true,\n          \"fix\""))
      ], before: [["test", "--all"]], written: ["src/a": "2"], words: ["test"],
      question: "rev-parse --verify --quiet HEAD^{commit}^{tree}",
      untrue: "it runs in onegate test --all alone"),
    QuestionAtASignal(
      testDescription: "of the note a pass has, asked by a run that notes none",
      before: [["test", "--all", "--note"]], words: ["test", "--all"], isInside: false,
      question: "notes --ref=refs/notes/gate/* show *",
      untrue: "this clone knows no note of this pass"),
    // another run's note is there after each push, and this one's own ref never holds one, so it is pushed three times
    QuestionAtASignal(
      testDescription: "of the note that was pushed", words: ["test", "--all", "--note"],
      question: "notes --ref=refs/notes/gate/* show *",
      answers: """
        case "$*" in
          "notes --ref=refs/notes/gate/"*" show "*) echo another; exit 0 ;;
          "notes --ref=refs/notes/gate-unpushed/"*" show "*) exit 1 ;;
        esac
        """,
      untrue: "origin does not give back the note pushed"),
  ]
}

/// Each time a run asks it is one the signal comes at in turn, until a run has asked no more often.
@Test(arguments: QuestionAtASignal.all)
private func whatASignalKeptGitFromAnsweringIsNotToldAsNone(_ asked: QuestionAtASignal) throws {
  try withAGate("true", files: asked.gate) { sent in
    for words in asked.before {
      _ = try attempt(
        ["\(try folderOfOnegate())/onegate"] + words, in: sent.clone,
        environment: .ofThisProcess(adding: ["ONEGATE_CONTAINER": "a test", "HOME": sent.home]))
    }
    try write(asked.written, in: sent.clone)
    var time = 0
    while true {
      time += 1
      let git = """
        case "$*" in \(asked.question.replacingOccurrences(of: " ", with: "\\ ")))
          echo asked >>"$beside/asked-\(time)"
          if [ "$(wc -l <"$beside/asked-\(time)")" -eq \(time) ]; then
            : >"$beside/signalled-\(time)"
            kill -TERM $PPID
            sleep 20
          fi ;;
        esac
        \(asked.answers)
        exec /usr/bin/git "$@"
        """
      let ran = try sent.running(
        "\(try folderOfOnegate())/onegate", beside: ["git": git], isInside: asked.isInside,
        asked.words)
      guard FileManager.default.fileExists(atPath: "\(sent.home)/bin/signalled-\(time)") else {
        break
      }
      #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
      #expect(!ran.text.contains(asked.untrue), "at the time \(time): \(ran.text)")
      #expect(!ran.text.contains("was not started"), "at the time \(time): \(ran.text)")
      try #require(time < 20, "\(ran.text)")
    }
    #expect(time > 1, "it was never asked")
  }
}

/// Git is asked for the folder of the records, which the line of each deletion names, before the first: asked after one,
/// a signal would have that deletion told as one that failed.
@Test func aSignalBeforeOlderShippedFilesAreDeletedTellsOfNoDeletionThatFailed() throws {
  try withAGate("true", files: gateThatShips) { sent in
    // of no worktree, one more than are kept
    let older = (1...4).map { "\(String(repeating: "\($0)", count: 40))-\(system)" }
    let kept = "\(sent.clone)/.git/gate-shipped"
    for name in older {
      try FileManager.default.createDirectory(
        atPath: "\(kept)/\(name)", withIntermediateDirectories: true)
    }
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: sent.clone)
    let git = """
      case "$*" in *" --git-common-dir")
        if [ -e "\(kept)/\(tree)-\(system)" ] && [ ! -e "$beside/signalled" ]; then
          : >"$beside/signalled"
          kill -TERM $PPID
          sleep 20
        fi ;;
      esac
      exec /usr/bin/git "$@"
      """
    let ran = try sent.onegate(beside: ["git": git], "test", "--all")
    #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
    #expect(ran.text.contains("gate: kept out/one out/two "), "\(ran.text)")
    #expect(!ran.text.contains("is not deleted"), "\(ran.text)")
    let left = try FileManager.default.contentsOfDirectory(atPath: kept)
    #expect(left.count == older.count + 1, "\(left)")
  }
}

/// The commits since the last pass are asked for as a failure is told, which would be lost with an error: the text says
/// that a signal came first, and how they are listed.
@Test func aSignalAsTheCommitsAreListedIsSaidWithTheCommandThatListsThem() throws {
  try withAGate("true") { sent in
    let commit = try gitAnswer(["rev-parse", "HEAD"], in: sent.clone)
    let git =
      "case \"$*\" in \"log \"*) kill -TERM $PPID; sleep 20 ;; esac; exec /usr/bin/git \"$@\""
    let ran = try sent.running(
      try besideTheTests("interrupted-gate"), beside: ["git": git], ["commits-said", commit])
    #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
    #expect(
      ran.text.contains(
        "a signal ended onegate before git had listed them: git log --oneline \(commit)..\(commit) in "
      ),
      "\(ran.text)")
    #expect(!ran.text.contains("git cannot list them"), "\(ran.text)")
  }
}

/// What ships is hashed as its step passes, and again once its part's steps have ended: a hash that a signal ended or kept
/// from its start does not say that a step changed the file.
@Test func aSignalInAHashOfWhatShipsNamesNoStepThatFailed() throws {
  try withAGate("true", files: gateThatShips) { sent in
    let hash = """
      echo "$*" >>"$beside/hashed"
      if [ "$(grep -c clone/out/ "$beside/hashed")" = 3 ]; then kill -TERM $PPID; sleep 20; fi
      exec "/usr/bin/${0##*/}" "$@"
      """
    let ran = try sent.onegate(beside: ["sha256sum": hash, "shasum": hash], "test", "--all")
    #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
    #expect(ran.text.contains("uses passed"), "\(ran.text)")
    #expect(ran.text.contains("\ngate: ended by SIGTERM, exit status 143, "), "\(ran.text)")
    #expect(!ran.text.contains("changed out/"), "\(ran.text)")
    #expect(!ran.text.contains("gate: failed at "), "\(ran.text)")
  }
}

private func refuseEachPush(to origin: String) throws {
  try write([".git/hooks/update": "#!/bin/sh\nexit 1\n"], in: origin)
  try makeExecutable("\(origin)/.git/hooks/update")
  try git(["config", "core.hooksPath", "\(origin)/.git/hooks"], in: origin)
}

@Test func anUnattendedPassIsNotedAndSaidLast() throws {
  try withAGate("true") { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(0), "\(ran.text)")
    #expect(ran.last.contains(" on \(system) passed every step, and origin has the note"))
    #expect(sent.note("gate/\(system.lowercased())")?.hasPrefix("\(system), Swift ") == true)
    #expect(sent.note("gate-failed") == nil)
  }
}

@Test func anUnattendedFailureIsNotedAndItsLastLinesSayWhatFailed() throws {
  try withAGate("echo the cause; grep -q 1 src/a") { sent in
    #expect(try sent.unattended().end == .exited(0))
    let passed = try gitAnswer(["rev-parse", "--short=12", "HEAD"], in: sent.clone)
    try write(["src/a": "2"], in: sent.clone)
    try commit("the commit that breaks it", in: sent.clone)
    try git(["checkout", "--quiet", "--detach"], in: sent.origin)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: sent.clone)

    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(ran.last.hasSuffix(" on \(system): failed at src/unit (exit status 1)"), "\(ran.last)")
    #expect(
      ran.text.contains(
        "did not pass: failed at src/unit; run once more, it ended so: failed at src/unit."),
      "\(ran.text)")
    let printed = try #require(ran.text.components(separatedBy: " did not pass: ").first)
    let message = try #require(ran.text.components(separatedBy: " did not pass: ").last)
    #expect(printed.contains("the cause\n"), "\(printed)")
    #expect(
      message.contains("Commits since the last full pass, \(passed), the newest first:\n"),
      "\(message)")
    #expect(message.contains(" the commit that breaks it\n"), "\(message)")
    #expect(sent.note("gate-failed")?.hasSuffix("\ngate: failed at src/unit") == true)

    let asked = try sent.onegate("passed")
    #expect(asked.end == .exited(1))
    #expect(asked.text.contains(" failed on \(system): failed at src/unit: "), "\(asked.text)")
    // the system no run was noted of is named beside it
    #expect(asked.text.contains(" has no pass of every step on "), "\(asked.text)")
  }
}

/// A program that starts gates may keep the end of what they print alone: thousands of characters of the runs' output
/// stand before what its reader is to know, and none after.
@Test func theEndOfWhatAnUnattendedRunPrintsIsEnoughByItself() throws {
  for (script, told, wanted, status) in [
    (
      "printf '%0400d\\n' $(seq 25); exit 1", 10_000,
      "Mend it before new work: onegate test runs those steps", 1
    ),
    // of a gate that is killed, what its step printed is lost
    ("kill -KILL $PPID; sleep 5", 0, "Nothing is wrong with the commit for all", 78),
  ] {
    try withAGate(script) { sent in
      let ran = try sent.unattended()
      #expect(ran.text.count > told, "what the runs printed is told: \(ran.text)")
      let lines = ran.text.split(separator: "\n").map(String.init)
      let begun = try #require(lines.lastIndex { $0.contains(" did not pass: ") }, "\(ran.text)")
      let end = lines[begun...].joined(separator: "\n")
      #expect(end.count < 2500, "\(end)")
      var last = end.startIndex
      for part in [
        wanted, "noted on the commit, refs/notes/gate-", "No commit this clone holds before it has",
        "\nAll it printed: ", "\ngate: ", "(exit status \(status))",
      ] {
        let found = try #require(
          end.range(of: part, range: last..<end.endIndex), "\(part), in its order: \(end)")
        last = found.upperBound
      }
      #expect(last == end.endIndex, "\(end)")
    }
  }
}

/// The words `All it printed: ` are not to change by themselves: a program that starts gates (fleet, for one) finds the
/// files with the whole output by the line that begins with them, at every end of a run that has files.
@Test(arguments: [
  (script: "true", isNoteTaken: true, status: 0, files: 1), ("true", false, 75, 1),
  ("exit 1", true, 1, 2), ("[ -e ../again ] && exit 0; touch ../again; exit 1", true, 76, 2),
  ("kill -KILL $PPID; sleep 5", true, 78, 2),
  // the second run's file cannot be made
  ("chmod 555 \"$HOME\"/.cache/onegate/unattended; exit 1", true, 77, 1),
])
func theFilesOfAnUnattendedRunAreALineThatBeginsWithAllItPrintedAtEachEnd(
  of run: (script: String, isNoteTaken: Bool, status: Int32, files: Int)
) throws {
  try withAGate(run.script) { sent in
    let logs = "\(sent.home)/.cache/onegate/unattended"
    if !run.isNoteTaken { try refuseEachPush(to: sent.origin) }
    let ran = try sent.unattended()
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: logs)
    #expect(ran.end == .exited(run.status), "\(ran.text)")
    let files = try filesOfAllItPrinted(in: ran.text)
    #expect(files.count == run.files, "\(ran.text)")
    #expect(files.allSatisfy { $0.hasPrefix("\(logs)/") }, "\(files)")
  }
}

/// The files the one line that begins so names, which is not the last of `text`; none where one is not there.
private func filesOfAllItPrinted(in text: String) throws -> [String] {
  let begins = "All it printed: "
  let lines = text.split(separator: "\n")
  try #require(lines.count { $0.hasPrefix(begins) } == 1, "\(text)")
  let line = try #require(lines.dropLast().first { $0.hasPrefix(begins) }, "\(text)")
  let files = line.dropFirst(begins.count).components(separatedBy: " and ")
  return files.allSatisfy(FileManager.default.fileExists(atPath:)) ? files : []
}

/// It fails each first run, and passes as its step runs once more.
@Test func anUnattendedRunThatPassesTheSecondTimeIsNotedAsNeither() throws {
  let script = "[ -e ../again ] && { rm ../again; exit 0; }; touch ../again; exit 1"
  try withAGate(script) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(76), "\(ran.text)")
    #expect(
      ran.last.hasSuffix(": failed at src/unit, and passed when it ran once more (exit status 76)"),
      "\(ran.last)")
    #expect(sent.note("gate-failed") == nil)
    #expect(sent.note("gate/\(system.lowercased())") == nil)
    let undecided = "gate-undecided/\(system.lowercased())"
    let once = " failed at src/unit; then passed when it ran once more"
    #expect(sent.note(undecided)?.hasSuffix(once) == true)
    let asked = try sent.onegate("passed")
    #expect(
      asked.text.contains(
        " has no pass on \(system), and no failure that is surely its own: failed at src/unit; then passed"
      ),
      "\(asked.text)")
  }
}

/// After a check the second run is of every step, whose pass is none to be noted by the next run in the clone.
@Test func aCheckThatPassesTheSecondTimeLeavesNoPassForTheNextRun() throws {
  let flaky = describedCheck(
    "build", "[ -e ../again ] && { rm ../again; exit 0; }; touch ../again; exit 1")
  try withAGate("true", checks: [flaky]) { sent in
    for _ in 1...2 {
      let ran = try sent.unattended()
      #expect(ran.end == .exited(76), "\(ran.text)")
      #expect(sent.note("gate/\(system.lowercased())") == nil)
    }
    let lines = sent.note("gate-undecided/\(system.lowercased())")?.split(separator: "\n").count
    #expect(lines == 2)
  }
}

/// A refusal before the first part, at both tries, is the commit's failure as GitHub's run notes it: by OneGate's own
/// words for the look that refused, and no word of the refusal, which may name what a public repository is not to say.
@Test func anUnattendedRunTheStandardRefusesIsNotedAsTheCommitsFailureWithNoWordOfTheRefusal()
  throws
{
  try withAGate("true", files: ["src/a-customers-name.swift": "let  a=1\n"]) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(ran.text.contains("a-customers-name"), "\(ran.text)")
    #expect(ran.text.contains("what it printed last, above, says what to mend"), "\(ran.text)")
    #expect(
      try sent.failure() == [
        "gate: stopped at the standard, before its first part, with exit status 1"
      ])
    #expect(sent.note("gate-undecided/\(system.lowercased())") == nil)
    let asked = try sent.onegate("passed")
    #expect(
      asked.text.contains(" failed on \(system): stopped at the standard, before its first part"),
      "\(asked.text)")
  }
}

/// A line of a step's program may read like the gate's own last one: here it stands in all the run printed, and the gate
/// ends after its parts, as it cannot keep the run's times, and names none. The note is the gate's word alone, and an
/// error of OneGate's own asks for no mend of the commit.
@Test func aStepsLineThatReadsLikeTheGatesLastIsNotNoted() throws {
  let script = """
    echo 'gate: failed at planted/word' | tee -a "$HOME"/.cache/onegate/unattended/*
    rm -rf .git/gate-records/times
    mkdir -p .git/gate-records/times
    echo another tree, so that no pass is recorded for the second run >>changed
    """
  try withAGate(script) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(78), "\(ran.text)")
    #expect(ran.last.hasSuffix(" (exit status 78)"), "\(ran.last)")
    #expect(ran.text.contains("\ngate: failed at planted/word\n"), "\(ran.text)")
    #expect(!ran.last.contains("planted/word"), "\(ran.last)")
    let note = try #require(sent.note("gate-undecided/\(system.lowercased())"), "\(ran.text)")
    #expect(
      note.hasSuffix(
        " stopped at no step it names, with exit status 1, and why is in the run's output alone, on the machine that ran it"
      ), "\(note)")
    #expect(!note.contains("planted"), "\(note)")
    #expect(sent.note("gate-failed") == nil)
  }
}

/// The description is read before the run begins, and by each of its tries: what a step made of it ends the second, which
/// is told as any refusal of the gate's.
@Test func aTryThatRefusesTheDescriptionIsNotedByThatLook() throws {
  try withAGate("echo x >>onegate.json; exit 1") { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(
      try sent.failure() == [
        "gate: failed at src/unit",
        "gate: stopped at the description, onegate.json, before its first part, with exit status 1",
      ])
  }
}

/// As the kernel ends it for memory: whose fault it is nobody knows, so the commit is run once more on another night.
@Test func anUnattendedRunASignalEndsIsNotedAsUndecided() throws {
  try withAGate("kill -KILL $PPID; sleep 5") { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(78), "\(ran.text)")
    #expect(sent.note("gate-failed") == nil)
    let note = try #require(sent.note("gate-undecided/\(system.lowercased())"))
    #expect(
      note.hasSuffix(" no step it names, as it ended with \(End.signaled(SIGKILL))"), "\(note)")
    #expect(ran.text.contains("as neither its pass nor surely its failure"), "\(ran.text)")
    #expect(
      ran.text.contains("Nothing is wrong with the commit for all that is known"), "\(ran.text)")
    #expect(!ran.text.contains("Mend it before new work"), "\(ran.text)")
  }
}

/// At a signal to the run that nobody watches its gate is asked to end, and that says nothing of the commit.
@Test func anUnattendedRunThatIsSignalledEndsWithTheSignalsStatusAndNotesNothing() throws {
  try withAGate("touch ../held; exec sleep 60") { sent in
    let (_, text) = try attempt(
      [
        "sh", "-c",
        """
        "$0" test --all --note --unattended & run=$!
        until [ -e ../held ] || ! kill -0 $run; do sleep 0.05; done
        kill -TERM $run; wait $run; echo "status $?"
        """, "\(try folderOfOnegate())/onegate",
      ], in: sent.clone,
      environment: .ofThisProcess(adding: ["ONEGATE_CONTAINER": "a test", "HOME": sent.home]))
    #expect(text.hasSuffix("\nstatus \(128 + SIGTERM)"), "\(text)")
    #expect(text.contains("gate: ended by SIGTERM, exit status \(128 + SIGTERM)"), "\(text)")
    #expect(try filesOfAllItPrinted(in: text).count == 1, "\(text)")
    #expect(try gitAnswer(["for-each-ref", "refs/notes"], in: sent.origin).isEmpty)
  }
}

/// The note of how it ended is a commit of git's, which it makes for nobody it has no name of: asked before the run.
@Test func aCheckoutWhoseGitHasNoNameIsToldBeforeAnythingRuns() throws {
  try withAGate("touch ../ran") { sent in
    for key in ["user.name", "user.email"] {
      try git(["config", "--unset", key], in: sent.clone)
    }
    // else git makes a name of the machine's user
    try git(["config", "user.useConfigOnly", "true"], in: sent.clone)
    // a note has an author beside its committer, and a variable names one alone
    let committer = ["GIT_COMMITTER_NAME=gate", "GIT_COMMITTER_EMAIL=gate@example.com"]
    for named in [[], committer] {
      let ran = try sent.withNoNameOfGits(naming: named, "test", "--all", "--note", "--unattended")
      #expect(ran.end == .exited(77), "\(ran.text)")
      #expect(ran.text.contains("\ngit config user.name \""), "\(ran.text)")
      #expect(ran.text.contains("\ngit config user.email \""), "\(ran.text)")
      #expect(!FileManager.default.fileExists(atPath: "\(sent.clone)/../ran"))
    }
  }
}

/// The commits named may then be too many, as a newer pass is not known of.
@Test func commitsNamedByNotesThatCouldNotBeFetchedAreSaidToBe() throws {
  try withAGate("exit 1") { sent in
    try FileManager.default.moveItem(atPath: sent.origin, toPath: "\(sent.origin)-away")
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(
      ran.text.contains(
        "Origin's notes of passes could not be fetched, so the last full pass below is by those this clone had"
      ), "\(ran.text)")
  }
}

@Test func anUnattendedRunWhoseNoteIsRefusedSaysSo() throws {
  try withAGate("true") { sent in
    try refuseEachPush(to: sent.origin)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(75), "\(ran.text)")
    #expect(ran.last.contains("passed every step, and the note of it could not be pushed"))
  }
  try withAGate("false") { sent in
    try refuseEachPush(to: sent.origin)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(ran.text.contains("How it ended is NOT noted on the commit"), "\(ran.text)")
    #expect(sent.note("gate-failed") == nil)
  }
}

/// None of these is the commit's failure, so none is noted: another machine may run it.
@Test func aRunThatCannotBeginIsToldByAStatusOfItsOwnAndNotNoted() throws {
  try withAGate("true") { sent in
    let without = try sent.onegate("test", "--all", "--unattended")
    #expect(without.end == .exited(77), "\(without.text)")
    #expect(without.text.contains("onegate test --all --note --unattended"), "\(without.text)")
    let noSwift = try attempt(
      ["\(try folderOfOnegate())/onegate", "test", "--all", "--note", "--unattended"],
      in: sent.clone,
      environment: .ofThisProcess(adding: ["HOME": sent.home, "PATH": "\(sent.home)/empty"]))
    #expect(noSwift.end == .exited(77), "\(noSwift.text)")

    #if os(Linux)
      // a docker that does not answer is the machine's, not the commit's, and so is one that ends with 0 all the same
      for docker in ["echo no daemon; exit 1", "echo no daemon >&2"] {
        let noDocker = try sent.onegate(
          withDocker: docker, "test", "--all", "--note", "--unattended")
        #expect(noDocker.end == .exited(77), "\(noDocker.text)")
        #expect(noDocker.text.contains("docker does not answer"), "\(noDocker.text)")
        #expect(sent.note("gate-failed") == nil, "\(noDocker.text)")
      }
      // the program beside the tests is built without Swift's libraries in it, so no container can run it
      let notStatic = try sent.onegate(
        withDocker: "[ \"$1\" != info ] || echo systemd", "test", "--all", "--note", "--unattended")
      #expect(notStatic.end == .exited(77), "\(notStatic.text)")
      #expect(
        notStatic.text.contains(" reads Swift's libraries from this machine ("),
        "\(notStatic.text)")
    #endif

    // a description of a later OneGate's, which this one refuses, and then a checkout with no description at all
    try write(["onegate.json": "{\"a-key-of-a-later-version\": 1}\n"], in: sent.clone)
    try commit("a later version's", in: sent.clone)
    let refused = try sent.unattended()
    #expect(refused.end == .exited(77), "\(refused.text)")
    #expect(refused.text.contains("needs that version installed here"), "\(refused.text)")
    try FileManager.default.removeItem(atPath: "\(sent.clone)/onegate.json")
    try commit("none", in: sent.clone)
    let missing = try sent.unattended()
    #expect(missing.end == .exited(77), "\(missing.text)")
    #expect(missing.text.contains(" holds no onegate.json, "), "\(missing.text)")

    try write(["src/a": "not committed"], in: sent.clone)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(77), "\(ran.text)")
    #expect(ran.last.hasSuffix("the lines above say why (exit status 77)"), "\(ran.last)")
    #expect(try gitAnswer(["for-each-ref", "refs/notes"], in: sent.origin).isEmpty)
  }
}

#if os(Linux)
  /// The look is noted on the commit, whatever it found, and changes nothing of how it ended.
  @Test func aLookAtTheReadsIsNotedOnItsCommitWhereItIsAsked() throws {
    try withAGate("cat other") { sent in
      try write(["other": "1"], in: sent.clone)
      try commit("other", in: sent.clone)
      try git(["checkout", "--quiet", "--detach"], in: sent.origin)
      try git(["push", "--quiet", "origin", "HEAD:main"], in: sent.clone)
      let unasked = try sent.onegate("reads")
      #expect(unasked.end == .exited(1), "\(unasked.text)")
      #expect(sent.note("gate-reads") == nil)
      let look = try sent.onegate("reads", "--note")
      #expect(look.end == .exited(1), "\(look.text)")
      #expect(look.text.contains("reads files its reads do not name"), "\(look.text)")
      #expect(sent.note("gate-reads")?.contains(#""judged":true"#) == true)
    }
    try withAGate("cat src/a") { sent in
      // what a machine lacks is no look, so another may do it
      try write(["strace": "#!/bin/sh\nexit 1\n"], in: sent.home)
      try makeExecutable("\(sent.home)/strace")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      let without = try attempt(
        ["\(try folderOfOnegate())/onegate", "reads", "--note"], in: sent.clone,
        environment: .ofThisProcess(adding: [
          "ONEGATE_CONTAINER": "a test", "HOME": sent.home, "PATH": "\(sent.home):\(path)",
        ]))
      #expect(without.end == .exited(69), "\(without.text)")
      #expect(sent.note("gate-reads") == nil)
      try refuseEachPush(to: sent.origin)
      let look = try sent.onegate("reads", "--note")
      #expect(look.end == .exited(75), "\(look.text)")
      #expect(sent.note("gate-reads") == nil)

      try FileManager.default.removeItem(atPath: "\(sent.origin)/.git/hooks/update")
      let taken = try sent.onegate("reads", "--note")
      #expect(taken.end == .exited(0), "\(taken.text)")
      let commit = try gitAnswer(["rev-parse", "--short=12", "HEAD"], in: sent.clone)
      #expect(
        taken.text.hasSuffix(
          "this look at the reads is noted on \(commit) and pushed, refs/notes/gate-reads"),
        "\(taken.text)")
      #expect(sent.note("gate-reads")?.contains(#""judged":true"#) == true)
    }
  }

  /// `onegate due` names the newest commit that passed, which main may have left behind.
  @Test func aLookAtTheReadsIsOfTheCommitCheckedOutThoughMainMovedOn() throws {
    try withAGate("cat src/a") { sent in
      let passed = try gitAnswer(["rev-parse", "HEAD"], in: sent.clone)
      try write(["src/a": "2"], in: sent.origin)
      try commit("main moves on", in: sent.origin)
      try git(["pull", "--quiet"], in: sent.clone)
      try git(["checkout", "--quiet", passed], in: sent.clone)
      let look = try sent.onegate("reads", "--note")
      #expect(look.end == .exited(0), "\(look.text)")
      #expect(sent.note("gate-reads") == nil, "main's tip has none")
      let note = try gitAnswer(["notes", "--ref=gate-reads", "show", passed], in: sent.origin)
      #expect(note.contains(#""judged":true"#), "\(note)")
    }
  }

  /// A look that came to no step judged none, which is noted too: it is due again sooner than one that did.
  @Test func aLookAtTheReadsThatJudgedNoneIsNotedAsThat() throws {
    try withAGate("cat src/a", checks: [describedCheck("build", "exit 1")]) { sent in
      let look = try sent.onegate("reads", "--note")
      #expect(look.end == .exited(69), "\(look.text)")
      #expect(sent.note("gate-reads")?.contains(#""judged":false"#) == true, "\(look.text)")
    }
  }
#else
  /// strace is Linux's, so nothing to install is named, and nothing is noted.
  @Test func aLookAtTheReadsIsSentToLinux() throws {
    try withAGate("cat src/a") { sent in
      for words in [["reads"], ["reads", "--note"]] {
        let look = try attempt(
          ["\(try folderOfOnegate())/onegate"] + words, in: sent.clone,
          environment: .ofThisProcess(adding: ["ONEGATE_CONTAINER": "a test", "HOME": sent.home]))
        #expect(look.end == .exited(1), "\(look.text)")
        #expect(look.text.contains("strace, which macOS has not: run it on Linux"), "\(look.text)")
      }
      #expect(sent.note("gate-reads") == nil)
    }
  }
#endif
