import Foundation
import OneGate
import OneGateFixtures
import Testing

@Test func oneGateAloneNamesItsSubcommandsWhereverItIs() throws {
  try inFolder { empty in
    let alone = try oneGate(in: empty)
    #expect(alone.end == .exited(1))
    #expect(
      alone.text.asOneLog.hasPrefix("one-gate: its subcommands are one-gate test [--all "),
      "\(alone.text.asOneLog)")
    let version = try oneGate("version", in: empty)
    #expect(version.end == .exited(0), "\(version.text.asOneLog)")
    #expect(
      version.text.asOneLog.wholeMatch(of: /\d+\.\d+\.\d+/) != nil, "\(version.text.asOneLog)")
    let word = try oneGate("version", "x", in: empty)
    #expect(word.text.asOneLog == "one-gate: one-gate version takes no x: one-gate version")
  }
}

/// A whole gate ended in a step by another program, its output in a file.
@Test func aSignalInAStepIsSaidWithItsSenderAndWhatPassed() throws {
  try inRepository([
    "src/a": "2",
    "one-gate.json": describedGate(
      describedStep("unit", "true"),
      describedStep("held", "grep -q 1 src/a || { : >../held; sleep 900; }")),
  ]) { folder in
    let sender = try attempt(
      [
        "bash", "-c",
        // job control, as a background job of a script that has none starts with SIGINT ignored, which it keeps
        """
        set -m
        "$0" test >../said 2>&1 & gate=$!
        until [ -e ../held ] || ! kill -0 $gate; do sleep 0.05; done
        kill -INT $gate
        status=0; wait $gate || status=$?
        echo "process $$: $status"
        """, try besideTheTests("one-gate"),
      ], in: folder)
    let said = try String(contentsOfFile: "\(folder)/../said", encoding: .utf8)
    // its last line, as macOS's bash may say before it that its child's own setpgid was refused
    let sent = try #require(
      sender.text.asOneLog.firstMatch(of: /(?:^|\n)(process \d+): 130$/), "\(sender)\n\(said)")
    #expect(said.contains("gate: SIGINT, sent by \(sent.output.1) (bash -c "), "\(said)")
    let last = try #require(said.split(separator: "\n").last)
    #expect(last.hasPrefix("gate: ended by SIGINT, exit status 130, "), "\(last)")
    #expect(last.contains(" s into the step src/held. "), "\(last)")
    // the step unit passed before it, and runs again
    let recorded = " Recorded as passed: no step and no part, but before the signal the standard."
    #expect(last.hasSuffix(recorded), "\(last)")
  }
}

/// A subcommand of the checkout needs Swift, as what passed is recorded with its version; the others run without it.
@Test func aMachineWithNoSwiftIsToldToInstallItWhereSwiftIsNeeded() throws {
  try inFolder { home in
    let none = ["HOME": home, "PATH": "\(home)/empty"]
    let program = try besideTheTests("one-gate")
    let (end, text) = try attempt(
      [program, "test"], in: home, environment: .ofThisProcess(adding: none))
    #expect(end == .exited(1))
    #expect(
      text.asOneLog
        == "one-gate: no swift on the PATH: install a Swift toolchain (swiftly on Linux, Xcode on macOS)",
      "\(text.asOneLog)")
    for name in ["private-names", "running", "test-main", "version"] {
      let without = try attempt(
        [program, name], in: home, environment: .ofThisProcess(adding: none))
      #expect(
        !without.text.asOneLog.contains("no swift on the PATH"), "\(name): \(without.text.asOneLog)"
      )
      #expect(
        !without.text.asOneLog.contains("no git repository"), "\(name): \(without.text.asOneLog)")
    }
    let version = try attempt(
      [program, "version"], in: home, environment: .ofThisProcess(adding: none))
    #expect(version.end == .exited(0), "\(version.text.asOneLog)")
  }
}

/// A program that waits for the machine's gates may ask from a sandbox, where macOS starts no setuid program. The gate that
/// runs here is the one whose step asks.
@Test func oneGateRunningNamesTheGatesThatRunFromInsideASandboxToo() throws {
  let program = try besideTheTests("one-gate")
  var words = "'\(program)' running"
  #if os(macOS)
    words = "sandbox-exec -p '(version 1)(allow default)' \(words)"
  #endif
  let gate = describedGate(describedStep("asks", "\(words) >../said"))
  try inRepository(["src/a": "1", "one-gate.json": gate]) { folder in
    // the step by its name, as no other gate of the machine has it
    let (end, text) = try oneGate("test", "--step", "src/asks", in: folder)
    #expect(end == .exited(0), "\(text.asOneLog)")
    let said = try String(contentsOfFile: "\(folder)/../said", encoding: .utf8)
    #expect(
      said.split(separator: "\n").contains { $0.hasSuffix("one-gate test --step src/asks") },
      "\(said)")
  }
}

/// A git hook gives its own repository's variables, and a shell of no login may lack swiftly's folder.
@Test func aStepIsGivenSwiftlysSwiftAndNoVariableOfAGitHook() throws {
  let variables = gitVariablesOfAHook
  let script =
    "{ command -v swift; for v in \(variables.joined(separator: " ")); do eval \"echo $v=\\${$v-UNSET}\"; done; } "
    + ">../said"
  try inRepository([
    "src/a": "1", "sub/a": "1", "one-gate.json": describedGate(describedStep("says", script)),
  ]) { folder in
    try inFolder { home in
      let swiftly = "\(home)/.local/share/swiftly/bin"
      try FileManager.default.createDirectory(atPath: swiftly, withIntermediateDirectories: true)
      try write(["swift": "#!/bin/sh\necho Swift version 6.4.3\n"], in: swiftly)
      try makeExecutable("\(swiftly)/swift")
      // these alone on the PATH, as /bin holds swift on Linux images
      let bin = "\(home)/bin"
      try FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
      var programs = ["cat", "env", "git", "sh", "uname"]
      #if os(macOS)
        programs.append("memory_pressure")
      #endif
      for program in programs {
        try FileManager.default.createSymbolicLink(
          atPath: "\(bin)/\(program)", withDestinationPath: try programOnPath(program))
      }
      var environment = ["HOME": home, "PATH": bin]
      for variable in variables { environment[variable] = "/bogus/\(variable)" }
      let (end, text) = try attempt(
        [try besideTheTests("one-gate"), "test", "src"], in: "\(folder)/sub",
        environment: .ofThisProcess(adding: environment))
      #expect(end == .exited(0), "\(text.asOneLog)")
      let expected = ["\(swiftly)/swift"] + variables.map { "\($0)=UNSET" }
      let said = try String(contentsOfFile: "\(folder)/../said", encoding: .utf8)
      #expect(said == expected.joined(separator: "\n") + "\n", "\(text.asOneLog)")
    }
  }
}

/// git's own words say why, as a worktree whose main checkout moved is a checkout git cannot read.
@Test func aCheckoutGitCannotReadIsRefusedInGitsWords() throws {
  try inRepository(["a": "a"]) { folder in
    try write(["moved/.git": "gitdir: /nowhere/x\n"], in: folder)
    let refused = try oneGate("test", in: "\(folder)/moved")
    #expect(refused.end == .exited(1))
    #expect(
      refused.text.asOneLog.hasPrefix("one-gate: no git repository holds "),
      "\(refused.text.asOneLog)")
    #expect(
      refused.text.asOneLog.contains("fatal: not a git repository"), "\(refused.text.asOneLog)")
  }
}

@Test func aRunUnderWayIsNamedByRunningAndAnotherProgramIsNot() throws {
  try inRepository([
    "src/a": "1", "one-gate.json": describedGate(describedStep("held", ": >../held; sleep 900")),
  ]) { folder in
    let program = try besideTheTests("one-gate")
    let (_, text) = try attempt(
      [
        "bash", "-c",
        """
        "$0" test src >../said 2>&1 & gate=$!
        until [ -e ../held ] || ! kill -0 $gate; do sleep 0.05; done
        "$0" running >../running; echo "status $?"
        kill -TERM $gate; wait $gate
        "$0" running >../after
        echo "process $gate"
        """, program,
      ], in: folder)
    let found = try #require(
      text.asOneLog.firstMatch(of: /^status 0\nprocess (\d+)$/), "\(text.asOneLog)")
    let line = "\(found.output.1) \(program) test src"
    let running = try String(contentsOfFile: "\(folder)/../running", encoding: .utf8)
    #expect(running.split(separator: "\n").contains(line[...]), "\(running)")
    let after = try String(contentsOfFile: "\(folder)/../after", encoding: .utf8)
    #expect(!after.contains(line), "\(after)")
  }
}

/// An older git takes no --source, by which the attributes of a commit are read, and ends as for any wrong word: the look at
/// a commit with a file of git-crypt's is refused, as a secret in plaintext would pass by it.
@Test func aGitThatReadsNoAttributesOfACommitIsRefused() throws {
  try inFolder { home in
    let files = [".gitattributes": "s/** filter=git-crypt\n", "s/a": "PASSWORD=hunter2\n"]
    try inRepository(files) { folder in
      let real = try programOnPath("git")
      try write(
        [
          "bin/git": """
          #!/bin/sh
          case " $* " in
            *" check-attr --source="*) echo "error: unknown option \\`source'" >&2; exit 129 ;;
            *" --version "*) echo "git version 2.39.5"; exit 0 ;;
          esac
          exec \(real) "$@"

          """
        ], in: home)
      try makeExecutable("\(home)/bin/git")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      func look(_ path: String) throws -> (end: End, said: String) {
        let ran = try oneGate(
          "private-names", "--commit", "HEAD", in: folder, environment: ["PATH": path])
        return (ran.end, ran.text.asOneLog)
      }
      let old = try look("\(home)/bin:\(path)")
      #expect(old.end == .exited(1), "\(old.said)")
      #expect(
        old.said.contains(
          "git check-attr --source is of git 2.40 or later, and git version 2.39.5 answered: install git 2.40 or later here"
        ),
        "\(old.said)")
      let new = try look(path)
      #expect(new.end == .exited(66), "\(new.said)")
      #expect(new.said.contains(", s/a: in plaintext\n"), "\(new.said)")
    }
  }
}

/// Another program reads what `one-gate due` prints: it is on standard output with nothing beside it, on a machine that has
/// git and nothing of Swift. A look asks for each list of notes once, as it has one for each of a few refs.
@Test func dueIsAnsweredWithGitAloneAndItsLinesApartFromWhatItSays() throws {
  try inFolder { home in
    let gate = describedGate(describedStep("unit", "true"), systems: ["linux"])
    try inRepository(["src/a": "1", "one-gate.json": gate]) { origin in
      try git(["clone", "--quiet", "--bare", origin, "\(home)/origins/app"], in: home)
    }
    try git(["clone", "--quiet", "\(home)/origins/app", "\(home)/clones/app"], in: home)
    let real = try programOnPath("git")
    try write(
      ["bin/git": "#!/bin/sh\necho \"$*\" >>'\(home)/asked'\nexec \(real) \"$@\"\n"], in: home)
    try makeExecutable("\(home)/bin/git")
    for program in ["env", "sh"] {
      try FileManager.default.createSymbolicLink(
        atPath: "\(home)/bin/\(program)", withDestinationPath: try programOnPath(program))
    }
    func due(_ words: String...) throws -> (end: End, lines: String, said: String) {
      let (lines, said) = ("\(home)/lines", "\(home)/said")
      let end = try Running(
        [try besideTheTests("one-gate"), "due"] + words, in: home,
        environment: .ofThisProcess(adding: ["PATH": "\(home)/bin", "HOME": "\(home)/nobody"]),
        output: .file(lines), errors: .file(said)
      ).wait()
      return (
        end, try String(contentsOfFile: lines, encoding: .utf8),
        try String(contentsOfFile: said, encoding: .utf8)
      )
    }
    let tip = try gitAnswer(["rev-parse", "main"], in: "\(home)/origins/app")
    let line =
      #"{"commit":"\#(tip)","lastPassed":"none","origin":"\#(home)/origins/app","repository":"app","run":"one-gate test --all --note --unattended","system":"Linux"}"#
    let look = try due("--each", "clones")
    #expect(look.end == .exited(0), "\(look.said)")
    #expect(look.lines == "\(line)\n")
    #expect(
      look.said.hasPrefix("one-gate due: app: main is at \(tip.prefix(12)); "), "\(look.said)")
    let lists = try String(contentsOfFile: "\(home)/asked", encoding: .utf8).split(separator: "\n")
      .filter { $0.hasSuffix(" list") }
    #expect(!lists.isEmpty)
    #expect(Set(lists).count == lists.count, "\(lists)")

    try git(["init", "--quiet", "\(home)/clones/no-origin"], in: home)
    let without = try due("--each", "clones")
    #expect(without.end == .exited(75), "\(without.said)")
    #expect(without.lines == "\(line)\n")
    #expect(
      without.said.contains("one-gate due: no-origin: could not be looked at: it has no origin"))

    let refused = try due()
    #expect(refused.end == .exited(1))
    #expect(refused.lines == "")
    #expect(refused.said.contains("one-gate due takes --each and the folder"), "\(refused.said)")
  }
}

/// What an upgrade refuses is met in every clone before it is installed, and no clone is written into.
@Test func standardEachHoldsTheTipOfEachClonesMainAndWritesInNoClone() throws {
  try inFolder { home in
    let clones = "\(home)/clones"
    let good = describedGate(describedStep("unit", "true"))
    for (name, files) in [
      ("good", ["src/a": "1", "one-gate.json": good]),
      ("bad", ["src/a": "1", "one-gate.json": good, "old.sh": "echo  'laid out otherwise'\n"]),
      ("plain", ["a": "1"]), ("former", ["onegate.json": good]),
      ("both", ["one-gate.json": good, "onegate.json": good]),
    ] {
      try inRepository(files) { origin in
        try git(["clone", "--quiet", "--bare", origin, "\(home)/origins/\(name)"], in: home)
      }
      try git(["clone", "--quiet", "\(home)/origins/\(name)", "\(clones)/\(name)"], in: home)
    }
    try git(["clone", "--quiet", "\(home)/origins/plain", "\(clones)/unpublished"], in: home)
    try git(["remote", "remove", "origin"], in: "\(clones)/unpublished")
    try write(["good/old.sh": "echo  'an agent is at work'\n"], in: clones)
    let seen = try gitAnswer(["status", "--porcelain"], in: "\(clones)/good")
    let (end, text) = try oneGate("standard", "--each", "clones", in: home)
    #expect(end == .exited(1), "\(text.asOneLog)")
    #expect(
      text.asOneLog.contains(
        "gate: good: no .github/workflows/gate.yml stands, and none is asked for, as origin is no"),
      "\(text.asOneLog)")
    #expect(
      text.asOneLog.contains(/gate: good: main at [0-9a-f]{12} meets the standard/),
      "\(text.asOneLog)")
    #expect(
      text.asOneLog.contains(/gate: bad: main at [0-9a-f]{12} does not meet the standard:/),
      "\(text.asOneLog)")
    #expect(text.asOneLog.contains("old.sh"), "\(text.asOneLog)")
    #expect(
      text.asOneLog.contains("gate: plain: left out, as its main has no one-gate.json"),
      "\(text.asOneLog)")
    #expect(
      text.asOneLog.contains(
        "gate: former: left out, as it has not moved to one-gate yet: its main has onegate.json\n"),
      "\(text.asOneLog)")
    #expect(
      text.asOneLog.contains(
        "gate: both: left out, as it has moved to one-gate: its main has one-gate.json, and onegate.json still: put"
      ),
      "\(text.asOneLog)")
    #expect(
      text.asOneLog.contains("gate: unpublished: left out, as it has no origin"), "\(text.asOneLog)"
    )
    #expect(text.asOneLog.contains(" refuses bad, for what each says above"), "\(text.asOneLog)")
    #expect(try gitAnswer(["status", "--porcelain"], in: "\(clones)/good") == seen)

    try FileManager.default.removeItem(atPath: "\(clones)/bad")
    let met = try oneGate("standard", "--each", clones, in: home)
    #expect(met.end == .exited(0), "\(met.text.asOneLog)")
    // one that cannot be looked at is no clone that meets it
    try FileManager.default.removeItem(atPath: "\(home)/origins/good")
    let unseen = try oneGate("standard", "--each", clones, in: home)
    #expect(unseen.end == .exited(1), "\(unseen.text.asOneLog)")
    #expect(unseen.text.asOneLog.contains("gate: good: not looked at: "), "\(unseen.text.asOneLog)")
    for left in ["good", "unpublished"] {
      try FileManager.default.removeItem(atPath: "\(clones)/\(left)")
    }
    let noneHeld = try oneGate("standard", "--each", clones, in: home)
    #expect(noneHeld.end == .exited(0), "\(noneHeld.text.asOneLog)")
    #expect(
      noneHeld.text.asOneLog.hasSuffix(
        "gate: none of both former plain was held to the standard, as each was left out for what is said of it above"
      ),
      "\(noneHeld.text.asOneLog)")
    let none = try oneGate("standard", "--each", in: home)
    #expect(none.end == .exited(1))
    #expect(none.text.asOneLog.contains("is given no folder of clones"), "\(none.text.asOneLog)")
  }
}

/// The program itself: a lock is told of here and in each clone's main, and one under an exception is not. What one-gate
/// test and the standard say of it, and the words of the last line, are held where the rules' stages are seen.
@Test func standardComingTellsOfThePlacesHereAndInEachClonesMain() throws {
  try inFolder { home in
    let good = describedGate(describedStep("unit", "true"))
    let mended = "// one-owner: signal-handler: SIGINT's writes it\nprivate let state = Atomic(0)\n"
    let lock = "let state = Mutex(0)\n"
    for (place, text) in [("clones/kite", lock), ("clones/lark", mended), ("wing", lock)] {
      let origin = "\(home)/origins/\((place as NSString).lastPathComponent)"
      try inRepository(["Sources/A.swift": text, "src/a": "1", "one-gate.json": good]) { made in
        try git(["clone", "--quiet", "--bare", made, origin], in: home)
      }
      try git(["clone", "--quiet", origin, "\(home)/\(place)"], in: home)
    }
    let found = "Sources/A.swift:1: the declaration of state names Mutex"
    let here = try oneGate("standard", "--coming", in: "\(home)/clones/kite")
    #expect(here.end == .exited(1), "\(here.text.asOneLog)")
    #expect(here.text.asOneLog.contains(found), "\(here.text.asOneLog)")
    let none = try oneGate("standard", "--coming", in: "\(home)/clones/lark")
    #expect(none.end == .exited(0), "\(none.text.asOneLog)")

    let each = try oneGate(
      "standard", "--coming", "--each", "clones", "--repository", "wing", in: home)
    #expect(each.end == .exited(1), "\(each.text.asOneLog)")
    for name in ["kite", "wing"] {
      let refused = try Regex("gate: \(name): main at [0-9a-f]{12} does not meet the standard")
      #expect(each.text.asOneLog.contains(refused), "\(each.text.asOneLog)")
    }
    #expect(each.text.asOneLog.contains(found), "\(each.text.asOneLog)")
    #expect(
      each.text.asOneLog.contains(/gate: lark: main at [0-9a-f]{12} meets the standard/),
      "\(each.text.asOneLog)")
    let noFolder = try oneGate("standard", "--coming", "--each", in: home)
    #expect(noFolder.end == .exited(1))
    #expect(
      noFolder.text.asOneLog.contains(
        "one-gate standard --coming --each is given no folder of clones"),
      "\(noFolder.text.asOneLog)")
  }
}

/// A clone in no such folder is held too, and a private repository to having no workflow and a public one to having one,
/// as one-gate test holds them.
@Test func standardEachHoldsACloneElsewhereAndWhetherOneIsToHaveAWorkflow() throws {
  try inFolder { home in
    let program = try besideTheTests("one-gate")
    try FileManager.default.createDirectory(
      atPath: "\(home)/clones", withIntermediateDirectories: true)
    let files = [
      "src/a": "1", "one-gate.json": describedGate(describedStep("unit", "true")),
      ".github/workflows/gate.yml": "a: 1\n",
    ]
    // a public one with no workflow, which the standard refuses too
    let open = [
      "src/a": "1", "one-gate.json": describedGate(describedStep("unit", "true")),
      "old.sh": "echo  'laid out otherwise'\n",
    ]
    for place in ["clones/in", "clones/open", "elsewhere/out", "elsewhere/in"] {
      let name = (place as NSString).lastPathComponent
      let origin = "\(home)/origins/o/\(name).git"
      if !FileManager.default.fileExists(atPath: origin) {
        try inRepository(name == "open" ? open : files) { made in
          try git(["clone", "--quiet", "--bare", made, origin], in: home)
        }
      }
      try git(["clone", "--quiet", origin, "\(home)/\(place)"], in: home)
      try git(
        ["remote", "set-url", "origin", "git@github.com:o/\(name).git"], in: "\(home)/\(place)")
    }
    // GitHub's list, and its ssh, which is given the host and git-upload-pack '<owner>/<name>.git'
    let tools = "\(home)/tools"
    try write(
      [
        "gh":
          "#!/bin/sh\necho asked >>\(home)/asked\nprintf 'o/in\\t\\no/out\\t\\tname-may-be-said\\n'\n",
        "ssh": "#!/bin/sh\nfor last; do :; done\ncd \(home)/origins && eval \"$last\"\n",
      ], in: tools)
    for tool in ["gh", "ssh"] {
      try makeExecutable("\(tools)/\(tool)")
    }
    let path = try #require(ProcessInfo.processInfo.environment["PATH"])
    func each(_ words: String...) throws -> (end: End, text: OutputAndErrors) {
      try attempt(
        [program, "standard", "--each", "clones"] + words, in: home,
        environment: .ofThisProcess(adding: [
          "PATH": "\(tools):\(path)", "GIT_SSH_COMMAND": "\(tools)/ssh",
        ]))
    }
    let (end, text) = try each("--repository", "elsewhere/out")
    #expect(end == .exited(1), "\(text.asOneLog)")
    for name in ["in", "out"] {
      #expect(
        text.asOneLog.contains(".github/workflows/gate.yml is of o/\(name), a private repository"),
        "\(text.asOneLog)")
    }
    #expect(
      text.asOneLog.contains("o/open is not among the private repositories GitHub lists"),
      "\(text.asOneLog)")
    #expect(
      text.asOneLog.contains("write .github/workflows/gate.yml, as\nname: gate\n"),
      "\(text.asOneLog)")
    #expect(text.asOneLog.contains("old.sh"), "\(text.asOneLog)")
    #expect(
      text.asOneLog.contains(" refuses in open out, for what each says above"), "\(text.asOneLog)")
    #expect(try String(contentsOfFile: "\(home)/asked", encoding: .utf8) == "asked\n")

    // as the program names it: on macOS a temporary folder's path is a link's, and its folder's own begins with /private
    let real = try answer(["realpath", home])
    for (words, refusal) in [
      (["--repository", "elsewhere"], "takes a clone's folder, and \(real)/elsewhere is none"),
      (["--repository", "elsewhere/in"], "has the name of another clone given, in"),
      (["--repository"], "takes one folder of clones and after it each clone elsewhere"),
      (["elsewhere"], "takes one folder of clones and after it each clone elsewhere"),
    ] {
      let refused = try attempt([program, "standard", "--each", "clones"] + words, in: home)
      #expect(refused.end == .exited(1), "\(refused.text.asOneLog)")
      #expect(refused.text.asOneLog.contains(refusal), "\(refused.text.asOneLog)")
    }
  }
}

/// The program itself, GitHub's answer a stand-in's, by the one call: which names may be said is read from the topics,
/// those from before a rename from the description, and the text stands alone on standard output, as what reads it
/// publishes it.
@Test func aTextWithItsPrivateNamesReplacedStandsAloneOnStandardOutput() throws {
  let program = try besideTheTests("one-gate")
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["remote", "add", "origin", "git@github.com:o/tool.git"], in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let beside = "\(folder)/../beside"
    try write(
      [
        "gh": #"""
        #!/bin/sh
        case "$*" in
          *' --jq .[] | [.full_name, .description] + .topics | @tsv') ;;
          *) echo "asked otherwise: $*" >&2; exit 2 ;;
        esac
        printf 'o/heron\tOf birds (formerly plover)\nother/lark\t\tswift\no/kite\t\tswift\tname-may-be-said\n'

        """#,
        "report.md": "heron, kite, lark and plover\n",
      ], in: beside)
    try makeExecutable("\(beside)/gh")
    let path = try #require(ProcessInfo.processInfo.environment["PATH"])
    let (end, text) = try attempt(
      [
        "sh", "-c",
        "\"$0\" private-names --text ../beside/report.md --replaced-by X >../beside/out 2>../beside/err",
        program,
      ], in: folder, environment: .ofThisProcess(adding: ["PATH": "\(beside):\(path)"]))
    #expect(end == .exited(0), "\(text.asOneLog)")
    #expect(try String(contentsOfFile: "\(beside)/out", encoding: .utf8) == "X, kite, X and X\n")
    let told = try String(contentsOfFile: "\(beside)/err", encoding: .utf8)
    #expect(told.contains(#""names":{"heron":1,"lark":1,"plover":1},"replaced":3,"#), "\(told)")
  }
}

@Test func privateNamesIsRunInARepositoryWithNoDescription() throws {
  try inRepository(["a": "1"]) { folder in
    let refused = try oneGate("private-names", in: folder)
    #expect(refused.end != .exited(0))
    #expect(
      refused.text.asOneLog.hasPrefix(
        "one-gate private-names: takes --commit <commit> or --text <file> [--replaced-by <words>]"),
      "\(refused.text.asOneLog)")
  }
}

/// Whatever the program prints goes through one place, which tells a key by its kind.
@Test func aKeyInAWordTheProgramRefusesIsToldByItsKind() throws {
  try inRepository(["a": "1"]) { folder in
    let refused = try oneGate(madeUpToken, in: folder)
    #expect(refused.end != .exited(0))
    #expect(refused.text.asOneLog.contains("<a GitHub token>"), "\(refused.end)")
    #expect(!showsAnyOfTheToken(refused.text.asOneLog))
  }
}

/// An open of its files may not return, so what it began is said before the first: here that first one is refused.
@Test func testMainSaysItBeginsBeforeItOpensAFile() throws {
  let program = try besideTheTests("one-gate")
  try inFolder { home in
    try write([".cache": "a file, no folder"], in: home)
    let ran = try attempt(
      [program, "test-main", home, "--tell", "/usr/bin/true", "--alert", "/usr/bin/true"], in: home,
      environment: .ofThisProcess(adding: ["HOME": home]))
    #expect(ran.end == .exited(1), "\(ran.text.asOneLog)")
    let lines = ran.text.asOneLog.split(separator: "\n")
    #expect(lines.count >= 2, "\(ran.text.asOneLog)")
    #expect(lines.first?.contains(" begins as process ") == true, "\(ran.text.asOneLog)")
    // each folder an open may hang in, as no line follows it then
    #expect(
      lines.first?.contains(
        " opens its files in \(home)/.cache/one-gate next, then its lock in \(home)/.cache/onegate/locks, "
      )
        == true, "\(ran.text.asOneLog)")
    #expect(lines.last?.hasPrefix("one-gate: ") == true, "\(ran.text.asOneLog)")
  }
}

@Test func testMainRunsOutsideAnyCheckoutAndHandlesLockAndSignals() throws {
  let program = try besideTheTests("one-gate")
  try inFolder { home in
    let projects = "\(home)/projects"
    try FileManager.default.createDirectory(atPath: projects, withIntermediateDirectories: true)
    let usage = "one-gate test-main <folder of the repositories>"
    let refused = try attempt(
      [program, "test-main"], in: home, environment: .ofThisProcess(adding: ["HOME": home]))
    #expect(refused.end == .exited(1))
    #expect(refused.text.asOneLog.contains(usage), "\(refused.text.asOneLog)")
    let words = [
      program, "test-main", projects, "--tell", "/usr/bin/true", "--alert", "/usr/bin/true",
    ]
    let ran = try attempt(words, in: home, environment: .ofThisProcess(adding: ["HOME": home]))
    #expect(ran.end == .exited(0), "\(ran.text.asOneLog)")
    // the first line says that where none follows, the open of its files has not returned
    #expect(
      ran.text.asOneLog.split(separator: "\n").dropFirst().first
        == "one-gate test-main: its files are open, and it looks at the clones now, in \(projects)",
      "\(ran.text.asOneLog)")
    #expect(FileManager.default.fileExists(atPath: "\(home)/.cache/one-gate/test-main/known"))
    let lockPath = "\(home)/.cache/onegate/locks/gate-test-main.lock"
    #expect(FileManager.default.fileExists(atPath: lockPath))

    // inside a checkout, whose description it does not read
    try inRepository(["one-gate.json": "not valid"]) { broken in
      let fromThere = try attempt(
        words, in: broken, environment: .ofThisProcess(adding: ["HOME": home]))
      #expect(fromThere.end == .exited(0), "\(fromThere.text.asOneLog)")
    }

    // while another process holds the lock: invalid words are refused immediately, and a waiting run ended by SIGTERM
    // exits 143 with the signal's line
    let lock = unsafe open(lockPath, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
    try #require(lock >= 0)
    defer {
      flock(lock, LOCK_UN)
      close(lock)
    }
    try #require(flock(lock, LOCK_EX | LOCK_NB) == 0)
    let refusedWhileLocked = try attempt(
      [program, "test-main"], in: home, environment: .ofThisProcess(adding: ["HOME": home]),
      stoppingAfter: secondsUntilATestGivesUp)
    #expect(refusedWhileLocked.end == .exited(1))
    #expect(refusedWhileLocked.text.asOneLog.contains(usage))
    let signalled = try attempt(
      [
        "bash", "-c",
        """
        HOME="$1" "$0" test-main "$2" --tell /usr/bin/true --alert /usr/bin/true >"$1/said" 2>&1 & pid=$!
        SECONDS=0; until grep -qs "waiting for the other run of the gate gate-test-main" "$1/said" || ! kill -0 $pid; do ((SECONDS < 600)) || exit 3; sleep 0.05; done
        kill -TERM $pid
        status=0; wait $pid || status=$?
        echo "status:$status"
        """, program, home, projects,
      ], in: home)
    let said = try String(contentsOfFile: "\(home)/said", encoding: .utf8)
    #expect(
      signalled.text.asOneLog == "status:\(128 + SIGTERM)", "\(signalled.text.asOneLog)\n\(said)")
    #expect(said.contains("gate: ended by SIGTERM, exit status 143"), "\(said)")
  }
}

/// What a look at the schedules has not come to is not begun after a signal, and that is no fault it has to tell: the
/// alert a signal ended is kept for the next look, and the other machine is not asked.
@Test func testMainThatASignalEndsInAnAlertSaysNoMoreThanThat() throws {
  try inFolder { home in
    let known = ".cache/one-gate/test-main/known/.watched.json"
    try write(
      [
        known: #"{"alerted": false, "unsentAlert": "an alert"}"#,
        "alert": "#!/bin/sh\nkill -TERM $PPID\nsleep 900\n", "projects/.keep": "",
      ], in: home)
    try makeExecutable("\(home)/alert")
    let ran = try attempt(
      [
        try besideTheTests("one-gate"), "test-main", "\(home)/projects", "--tell", "/usr/bin/true",
        "--alert", "\(home)/alert", "--watch", "watched.invalid",
      ], in: home, environment: .ofThisProcess(adding: ["HOME": home]),
      stoppingAfter: secondsUntilATestGivesUp)
    #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text.asOneLog)")
    let last = ran.text.asOneLog.split(separator: "\n").last ?? ""
    #expect(last.hasPrefix("gate: ended by SIGTERM, exit status 143, "), "\(ran.text.asOneLog)")
    #expect(
      ran.text.asOneLog.contains("an alert to the user did not go, and is sent again"),
      "\(ran.text.asOneLog)")
    // the last line tells of the signal, and no other
    #expect(!ran.text.asOneLog.contains("ended by signal"), "\(ran.text.asOneLog)")
    #expect(!ran.text.asOneLog.contains("watched.invalid"), "\(ran.text.asOneLog)")
    let kept = try String(contentsOfFile: "\(home)/\(known)", encoding: .utf8)
    #expect(kept.contains("an alert"), "\(kept)")
  }
}

#if os(Linux)
  /// In a folder whose name strace escapes and a shell would end a word at. Of the steps, `left` leaves a program
  /// running that opens a file once the last step runs, and `made`, the last, waits for that and reads what it wrote
  /// itself.
  @Test(.startsAStrace) func readsNamesTheFileAStepOpensAndItsReadsDoNot() throws {
    // each ends by itself where the other never comes to it
    func waits(for file: String, upTo seconds: Int) -> String {
      "n=0; until [ -e \(file) ]; do n=$((n + 1)); [ $n -lt \(20 * seconds) ] || exit 3; sleep 0.05; done"
    }
    // nobody waits for the program of `left` any more by then: a traced run is ended after three times that bound
    let pastEveryRun = 6 * programBound
    let steps = [
      ("whole", "cat a"), ("misses", "cat a b"),
      (
        "left",
        "setsid sh -c '\(waits(for: ".build/last", upTo: pastEveryRun)); cat late; : >.build/read; sleep 900; "
          + "echo 1 >.build/outlived' >/dev/null 2>&1 &"
      ),
      ("native", "cd kit && swift test --build-system native"),
      (
        "made",
        ": >.build/last; echo 1 >made; cat made; echo 1 >c; \(waits(for: ".build/read", upTo: 300))"
      ),
    ].map { describedStep($0.0, $0.1, reads: "a") }
    try inRepository([
      ".gitignore": ".build/\n", ".build/a": "", "a": "1", "b": "1", "c": "1", "late": "1",
      "kit/Package.swift": """
      // swift-tools-version: 6.2
      import PackageDescription

      let package = Package(name: "kit", targets: [.testTarget(name: "KitTests")])

      """,
      "kit/Tests/KitTests/KitTests.swift": "import Testing\n\n@Test func checks() {}\n",
      "one-gate.json": describedGate(steps.joined(separator: ",\n"), part: "p", systems: ["linux"]),
    ]) { made in
      let folder = "\(made)-é 'q"
      try FileManager.default.moveItem(atPath: made, toPath: folder)
      defer { try? FileManager.default.moveItem(atPath: folder, toPath: made) }
      let (end, text) = try oneGate("reads", in: folder)
      #expect(end == .exited(1), "\(text.asOneLog)")
      #expect(
        text.asOneLog.contains(
          "p/misses reads files its reads do not name:\n  b, which it opened\n"),
        "\(text.asOneLog)")
      #expect(
        text.asOneLog.contains(
          "p/left reads files its reads do not name:\n  late, which it opened\n"),
        "\(text.asOneLog)")
      let native = try #require(
        text.asOneLog.range(of: "p/native reads files its reads do not name:\n"))
      #expect(
        text.asOneLog[native.upperBound...].contains("  kit/Tests/KitTests/KitTests.swift, "),
        "\(text.asOneLog)")
      #expect(!text.asOneLog.contains("p/whole reads"))
      #expect(!text.asOneLog.contains("p/made reads"))
      // the program left running is not waited for
      #expect(!FileManager.default.fileExists(atPath: "\(folder)/.build/outlived"))
      let records = try gitAnswer(
        ["rev-parse", "--path-format=absolute", "--git-path", "gate-records"], in: folder)
      #expect(!FileManager.default.fileExists(atPath: records))
    }
  }

  /// A traced run that ran no test step is told by its own end on the last line of one-gate reads, which
  /// `one-gate test-main` tells one such run from another by: a check that stopped its part, or a refusal before any
  /// part, here of a worktree's link that git would not ignore.
  @Test(.startsAStrace) func readsThatJudgedNothingNamesTheEndOfTheTracedRun() throws {
    func lastLine(in folder: String) throws -> String {
      let (end, text) = try oneGate("reads", in: folder)
      #expect(end == .exited(69), "\(text.asOneLog)")
      return String(text.asOneLog.split(separator: "\n").last ?? "")
    }
    try inRepository([
      ".gitignore": "/data/\n", "a": "1",
      "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\nLABEL one-gate.reads=\"data\"\n",
      "one-gate.json": describedGate(
        describedStep("s", "true", reads: "a"), part: "p", systems: ["linux"],
        checks: [describedCheck("c", "echo the check fails; exit 1")]),
    ]) { folder in
      let stopped = try lastLine(in: folder)
      #expect(
        stopped.hasPrefix(
          "gate: the run ended with exit status 1 (stopped at p/c) before any test step"),
        "\(stopped)")
      try write(["data/x": "1"], in: folder)
      let worktree = "\(folder)-worktree"
      try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
      defer { try? FileManager.default.removeItem(atPath: worktree) }
      let refused = try lastLine(in: worktree)
      #expect(
        refused.hasPrefix("gate: the run ended with exit status 1 (refused: "), "\(refused)")
      #expect(refused.contains("write /data in .gitignore"), "\(refused)")
    }
  }

  @Test(.startsAStrace) func readsInAProcessThatIsTracedRunsNoStepAndSaysWhatTracesIt() throws {
    try inRepository([
      "a": "1",
      "one-gate.json": describedGate(
        describedStep("s", ": >../ran", reads: "a"), part: "p", systems: ["linux"]),
    ]) { folder in
      let (end, text) = try attempt(
        ["strace", "-f", "-o", "/dev/null", "env"] + onThisMachine() + [
          try besideTheTests("one-gate"), "reads",
        ], in: folder)
      #expect(end == .exited(69), "\(text.asOneLog)")
      #expect(
        text.asOneLog.wholeMatch(
          of:
            /gate: one-gate reads ran no step: this process is traced by process [0-9]+ \(strace\), and a process has one tracer only, so the strace it runs the steps under cannot start\. Run one-gate reads outside of that, .*/
        ) != nil, "\(text.asOneLog)")
      #expect(!FileManager.default.fileExists(atPath: "\(folder)/../ran"), "\(text.asOneLog)")
    }
  }

  /// A test that starts a strace skips in a traced gate, so a pass there would have the next run skip its step. A gate that
  /// a step of a traced one starts in another repository, as the tests of a gate do, records its own as ever.
  @Test(.startsAStrace) func aGateThatIsTracedRecordsNoPassAndOneItsStepStartsElsewhereDoes() throws
  {
    let program = try besideTheTests("one-gate")
    func gate(_ script: String) -> [String: String] {
      [
        "a": "1",
        "one-gate.json": describedGate(
          describedStep("s", script, reads: "a"), part: "p", systems: ["linux"]),
      ]
    }
    try inRepository(gate("echo ran >>../inner-ran")) { inner in
      try inRepository(
        gate("echo ran >>../ran; cd '\(inner)' && env -u ONE_GATE_CONTAINER '\(program)' test")
      ) { folder in
        func ran(_ file: String) -> Int {
          ((try? String(contentsOfFile: file, encoding: .utf8)) ?? "").split(separator: "\n").count
        }
        // the changed steps, and as in the container the whole, which records a pass of the tree
        for (count, words) in [(1, ["test"]), (2, ["test", "--all"])] {
          let (end, text) = try attempt(
            ["strace", "-f", "-o", "/dev/null", "env"]
              + (words.count > 1 ? ["ONE_GATE_CONTAINER=a test"] : onThisMachine())
              + [program] + words, in: folder)
          #expect(end == .exited(0), "\(text.asOneLog)")
          let said = text.asOneLog.matches(
            of:
              /gate: no .*, as this process is traced by process [0-9]+ \(strace\), and tests .* under a tracer.*; run it where nothing traces it to have its passes recorded\n/
          )
          #expect(said.count == 1, "\(text.asOneLog)")
          #expect(ran("\(folder)/../ran") == count, "\(text.asOneLog)")
        }
        // a shell that a gate of another tracer left running holds that one's name
        let (end, text) = try attempt(
          ["strace", "-f", "-o", "/dev/null", "env"] + onThisMachine()
            + ["ONE_GATE_TRACED_GATE=1 1", program, "test"], in: folder)
        #expect(end == .exited(0), "\(text.asOneLog)")
        #expect(
          text.asOneLog.contains(", as this process is traced by process "), "\(text.asOneLog)")
        // the gate inside passed once for its files, in the first
        #expect(ran("\(inner)/../inner-ran") == 1)
        let untraced = try oneGate("test", in: folder)
        #expect(untraced.end == .exited(0), "\(untraced.text.asOneLog)")
        #expect(ran("\(folder)/../ran") == 4, "\(untraced.text.asOneLog)")
        let again = try oneGate("test", in: folder)
        #expect(ran("\(folder)/../ran") == 4, "\(again.text.asOneLog)")
      }
    }
  }

  /// `one-gate test-main` runs one-gate reads in a worktree git added, which holds none of the main checkout's ignored
  /// files: they are linked there for a run on the machine, are no file of the repository its reads could miss, and stay
  /// after it.
  @Test(.startsAStrace) func readsInAWorktreeReadsTheMainCheckoutsIgnoredFiles() throws {
    try inRepository([
      ".gitignore": "/data\n*.bin\n", "a": "1",
      "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\nLABEL one-gate.reads=\"data rom.bin\"\n",
      "one-gate.json": describedGate(
        describedStep("data", "ls data && cat data/x rom.bin", reads: "a"), part: "p",
        systems: ["linux"]),
    ]) { folder in
      try write(["data/x": "1", "rom.bin": "1"], in: folder)
      let worktree = "\(folder)-worktree"
      try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
      defer { try? FileManager.default.removeItem(atPath: worktree) }
      let (end, text) = try oneGate("reads", in: worktree)
      #expect(end == .exited(0), "\(text.asOneLog)")
      let here = try answer(["realpath", worktree])
      #expect(
        text.asOneLog.contains(
          "gate: \(here)/data \(here)/rom.bin linked to the clone's main checkout "),
        "\(text.asOneLog)")
      #expect(
        text.asOneLog.contains("gate: 1 test steps opened no file that their reads do not name"),
        "\(text.asOneLog)")
      // the links stay, for the later runs here
      let main = try answer(["realpath", folder])
      #expect(
        try FileManager.default.destinationOfSymbolicLink(atPath: "\(worktree)/data")
          == "\(main)/data")
      // and a run of the changed steps there, on the machine itself
      let tested = try oneGate("test", in: worktree)
      #expect(tested.end == .exited(0), "\(tested.text.asOneLog)")
      #expect(tested.text.asOneLog.contains("p: data passed"), "\(tested.text.asOneLog)")
      #expect(try gitAnswer(["status", "--porcelain"], in: worktree) == "")
      #expect(
        !tested.text.asOneLog.contains(" linked to the clone's main checkout "),
        "\(tested.text.asOneLog)")
    }
  }

  /// Two runs in one worktree: the first links what it lacks, the second reads through the link, and the first ends
  /// while the second still reads. The links stay after a run, so no run takes away what another reads.
  @Test func aRunInAWorktreeReadsTheLinkAnotherRunThereMadeAfterThatRunEnded() throws {
    // the first run's step waits until the second's is in its step; the second's until the first has ended
    let script = """
      wait() { n=0; until [ -e "$ORDER/$1" ]; do n=$((n + 1)); [ $n -lt 6000 ] || exit 3; sleep 0.05; done; }
      if [ "$ROLE" = first ]; then : >"$ORDER/first-linked"; wait second-reading
      else : >"$ORDER/second-reading"; wait first-ended; fi
      cat data/x
      """
    try inRepository([
      ".gitignore": "/data\n", "a": "1",
      "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\nLABEL one-gate.reads=\"data\"\n",
      "one-gate.json": describedGate(
        describedStep("data", script, reads: "a"), part: "p", systems: ["linux"]),
    ]) { folder in
      let order = "\(folder)/../order"
      try FileManager.default.createDirectory(atPath: order, withIntermediateDirectories: true)
      try write(["data/x": "1"], in: folder)
      let worktree = "\(folder)-worktree"
      try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
      defer { try? FileManager.default.removeItem(atPath: worktree) }
      let (end, text) = try attempt(
        [
          "bash", "-c",
          """
          ROLE=first "$0" test >"$ORDER/first.txt" 2>&1 & one=$!
          SECONDS=0; until [ -e "$ORDER/first-linked" ] || ! kill -0 $one; do ((SECONDS < 600)) || exit 3; sleep 0.05; done
          ROLE=second "$0" test >"$ORDER/second.txt" 2>&1 & two=$!
          status=0; wait $one || status=$?; echo "first ended with $status"
          : >"$ORDER/first-ended"
          status=0; wait $two || status=$?; echo "second ended with $status"
          """, try besideTheTests("one-gate"),
        ], in: worktree, environment: .ofThisProcess(adding: ["ORDER": order]))
      let first = (try? String(contentsOfFile: "\(order)/first.txt", encoding: .utf8)) ?? ""
      let second = (try? String(contentsOfFile: "\(order)/second.txt", encoding: .utf8)) ?? ""
      #expect(end == .exited(0), "\(text.asOneLog)")
      #expect(
        text.asOneLog == "first ended with 0\nsecond ended with 0",
        "\(text.asOneLog)\n\(first)\n\(second)")
      #expect(
        (try? FileManager.default.destinationOfSymbolicLink(atPath: "\(worktree)/data")) != nil)
    }
  }

  private func withFakeDocker(
    _ script: String, _ work: (_ folder: String, _ environment: [String: String]) throws -> Void
  ) throws {
    try inRepository([
      ".gitignore": "/fakebin/\n", "src/a": "1",
      "one-gate.Dockerfile": "FROM swift:6.4.3-trixie\n",
      "one-gate.json": describedGate(describedStep("unit", "true"), systems: ["linux"]),
      "fakebin/docker": "#!/bin/sh\n\(script)\n",
    ]) { folder in
      try makeExecutable("\(folder)/fakebin/docker")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
      try work(folder, ["PATH": "\(folder)/fakebin:\(path)"])
    }
  }

  @Test func aRefusedDockerNamesTheDockerGroupFix() throws {
    try withFakeDocker(
      "echo 'permission denied while trying to connect to the Docker daemon socket' >&2; exit 1"
    ) { folder, environment in
      let (end, text) = try oneGate("test", "--all", in: folder, environment: environment)
      #expect(end == .exited(1))
      #expect(
        text.asOneLog.contains("this user needs to be in the group docker"), "\(text.asOneLog)")
    }
  }

  /// Some of docker's command lines end with 0 where its service refuses them, and answer nothing: no container of
  /// a run is begun on that, and what docker wrote is told.
  @Test func aDockerThatAnswersNothingAndEndsWithNoughtIsRefusedWithItsError() throws {
    try withFakeDocker(
      """
      echo "$1" >>"${0%/*}/calls"
      [ "$1" != info ] || echo 'ERROR: the planted service is away' >&2
      """
    ) { folder, environment in
      let (end, text) = try oneGate("test", "--all", in: folder, environment: environment)
      #expect(end == .exited(1), "\(text.asOneLog)")
      #expect(text.asOneLog.contains("ERROR: the planted service is away"), "\(text.asOneLog)")
      #expect(
        text.asOneLog.contains(
          "ended with exit status 0 and answered nothing: docker does not answer"),
        "\(text.asOneLog)")
      let calls = try String(contentsOfFile: "\(folder)/fakebin/calls", encoding: .utf8)
      #expect(calls == "info\n")
    }
  }

  /// One that is there and hangs is stopped at the bound of the question, and the refusal says what mends that.
  @Test func aDockerThatHangsIsRefusedAtTheBoundOfTheQuestion() throws {
    try withFakeDocker("exec sleep 900") { folder, environment in
      let (end, text) = try attempt(
        [try besideTheTests("interrupted-gate"), "asks-docker", "1"], in: folder,
        environment: .ofThisProcess(adding: environment))
      #expect(end == .exited(1), "\(text.asOneLog)")
      #expect(
        text.asOneLog.contains("gave no answer in 1 s and was stopped: docker does not answer"),
        "\(text.asOneLog)")
      #expect(text.asOneLog.contains("start it anew where it is there"), "\(text.asOneLog)")
      #expect(!text.asOneLog.contains("answered nothing"), "\(text.asOneLog)")
    }
  }

  /// Two runs that begin at once find the same container of a dead one, and one of them deletes it first. The run goes on
  /// all the same, to the copy of its own program for the container, where the one beside these tests is refused, as it
  /// has none of Swift's libraries in it.
  @Test func whatCannotBeDeletedOfADeadRunIsSaidAndStopsNoRun() throws {
    let dead = try answer(["sh", "-c", "echo $$"])
    let script = """
      case "$1" in
        info) echo systemd ;;
        ps) echo "gate-\(dead)-aaaaaaaa \(dead)" ;;
        rm) echo "No such container" >&2; exit 1 ;;
        images) echo "sha256:dead0000" ;;
        image) echo "\(dead)" ;;
        rmi) echo "image is being used" >&2; exit 1 ;;
      esac
      """
    try withFakeDocker(script) { folder, environment in
      let (_, text) = try oneGate("test", "--all", in: folder, environment: environment)
      #expect(
        text.asOneLog.contains(" reads Swift's libraries from this machine ("), "\(text.asOneLog)")
      #expect(text.asOneLog.contains("is not deleted: No such container"), "\(text.asOneLog)")
      #expect(text.asOneLog.contains("is not deleted: image is being used"), "\(text.asOneLog)")
      // not of a folder: those are the machine's own, where a run that was killed may have left one for this to delete
      #expect(!text.asOneLog.contains("gate: deleted the "), "\(text.asOneLog)")
    }
  }
#endif
