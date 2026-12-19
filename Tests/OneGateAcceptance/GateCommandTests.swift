import Foundation
import OneGate
import OneGateFixtures
import Testing

/// This checkout, whose `gate` launcher and OneGate a repository's gate uses here as it would from a tag.
private let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().path
/// The fixture names the checkout by a link beside its gate, ignored, as the checkout's own path (a Mac's copy is deep)
/// would make the manifest's line longer than the standard's layout takes.
private let link = "onegate"

private let manifest = """
  // swift-tools-version: 6.2
  import PackageDescription

  let strict: [SwiftSetting] = [
    .treatAllWarnings(as: .error), .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InternalImportsByDefault"), .strictMemorySafety(),
  ]

  let package = Package(
    name: "Gate", platforms: [.macOS(.v26)],
    dependencies: [.package(path: "../\(link)")],
    targets: [
      .executableTarget(
        name: "gate", dependencies: [.product(name: "OneGate", package: "\(link)")],
        swiftSettings: strict),
      .testTarget(name: "GateTests", swiftSettings: strict),
    ])

  """

@Test func gateBuildsTheRepositorysGateAndRunsItFromItsRootWithTheWordsGiven() throws {
  try inRepository([
    ".gitignore": ".build/\n/\(link)\n",
    "src/a": "1",
    "Gate/Package.swift": manifest,
    "Gate/Sources/gate/main.swift": """
    import OneGate

    let unit = Part("src") { (steps) throws(PartStopped) in
      try steps.step("unit", reads: ["src"]) {}
      try steps.step("held", reads: ["src"]) {
        try run(["sh", "-c", "grep -q 1 src/a || { echo held; sleep 60; }"])
      }
    }
    gateMain(
      on: [.linux, .macOS],
      test: TestCommand { _ in [unit] },
      commands: [
        Command("smoke", flags: ["--in-debian"]) { _, flags in
          say(.passed("smoke \\(flags["--in-debian"])"))
        }
      ])

    """,
    "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
  ]) { folder in
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/\(link)", withDestinationPath: checkout)
    let gate = try besideTheTests("gate-launcher")
    // from a folder below the root, and from a git hook, whose GIT_DIR names the repository another way
    let smoke = try attempt(
      [gate, "smoke", "--in-debian"], in: "\(folder)/src",
      environment: ["GIT_DIR": "\(folder)/.git"])
    #expect(smoke.end == .exited(0))
    #expect(smoke.text.hasSuffix("smoke true"))
    let alone = try attempt([gate], in: folder)
    #expect(alone.end == .exited(1))
    let aloneLines = alone.text.split(separator: "\n")
    try #require(aloneLines.count >= 2, "\(alone.text)")
    #expect(
      aloneLines[0].hasPrefix("gate: the launcher's commands are gate test-main "),
      "\(alone.text)")
    #expect(
      aloneLines.last?.hasPrefix("gate: the gate's commands are gate test ") == true,
      "\(alone.text)")
    #expect(aloneLines.last?.hasSuffix("gate smoke [--in-debian]") == true, "\(alone.text)")
    let usage = try attempt([gate, "smok"], in: folder)
    #expect(usage.end == .exited(1))
    // its version is told in RunTests
    #expect(usage.text.contains("gate: the gate has no command smok with the OneGate it pins, "))
    #expect(
      usage.text.hasSuffix(
        "that version in Gate/Package.swift: the gate's commands are gate test [--all [--give-way] [--note]], gate format, "
          + "gate gradle <folder> <Gradle's words>, gate passed [<commit>], gate reads [--give-way], gate shipped <folder>, gate simulator <device> <newest|version> -- <program> <words, one holding {udid}>, gate standard, gate systems, gate times, gate smoke "
          + "[--in-debian]"
      ))
    // as in the container, where this OneGate's folder is not
    let all = try attempt(
      [gate, "test", "--all"], in: folder, environment: ["ONEGATE_CONTAINER": "a test"])
    #expect(all.end == .exited(0), "\(all.text)")
    #expect(all.text.contains("gate: the files meet the standard"))
    #expect(all.text.contains("gate: its own tests passed"))
    #expect(all.text.contains("src: unit passed"))

    // a whole gate ended in a step by another program, its output in a file
    try write(["src/a": "2"], in: folder)
    let sender = try attempt(
      [
        "bash", "-c",
        """
        "$0" test >../said 2>&1 & gate=$!
        until grep -qs ^held ../said || ! kill -0 $gate; do sleep 0.05; done
        kill -INT $gate
        status=0; wait $gate || status=$?
        echo "process $$: $status"
        """, gate,
      ], in: folder)
    let said = try String(contentsOfFile: "\(folder)/../said", encoding: .utf8)
    let sent = try #require(sender.text.firstMatch(of: /^(process \d+): 130$/), "\(sender)")
    #expect(said.contains("gate: SIGINT, sent by \(sent.output.1) (bash -c "), "\(said)")
    let last = try #require(said.split(separator: "\n").last)
    #expect(last.hasPrefix("gate: ended by SIGINT, exit status 130, "), "\(last)")
    #expect(last.contains(" s into the step src/held. "), "\(last)")
    // the step unit passed before it, and runs again
    let recorded = " Recorded as passed: no step and no part, but before the signal the standard."
    #expect(last.hasSuffix(recorded), "\(last)")
  }
}

@Test(arguments: [("HUP", SIGHUP), ("INT", SIGINT), ("TERM", SIGTERM)])
func aSignalWhileTheGateIsBuiltIsSaid(name: String, signal: Int32) throws {
  // a build that goes on, until it is ended itself
  let build =
    "#!/bin/sh\ntrap 'echo ended >build; exit' TERM\nkill -\(name) $PPID\nwhile :; do :; done\n"
  try inRepository(["Gate/Package.swift": "", "bin/swift": build]) { folder in
    try run(["chmod", "+x", "\(folder)/bin/swift"])
    let path = "\(folder)/bin:/usr/bin:/bin"
    let (end, text) = try attempt(
      [try besideTheTests("gate-launcher"), "test"], in: folder, environment: ["PATH": path])
    #expect(end == .exited(128 + signal))
    #expect(
      text
        == "gate: ended by SIG\(name), exit status \(128 + signal), while its program was built, and the build with it: "
        + "no check and no step ran",
      "\(text)")
    #expect(FileManager.default.fileExists(atPath: "\(folder)/build"))
  }
}

@Test func aBuildThatFailsAndSaysNothingIsSaid() throws {
  try inRepository(["Gate/Package.swift": "", "bin/swift": "#!/bin/sh\nexit 137\n"]) { folder in
    try run(["chmod", "+x", "\(folder)/bin/swift"])
    let path = "\(folder)/bin:/usr/bin:/bin"
    let (end, text) = try attempt(
      [try besideTheTests("gate-launcher"), "test"], in: folder, environment: ["PATH": path])
    #expect(end == .exited(137))
    #expect(text.contains("gate: swift build ended with 137 and said nothing"))
  }
}

/// What the build said is shown, and a last line of the gate's own names its status.
@Test func aBuildThatFailsAndSaysWhyEndsWithItsStatus() throws {
  let build = "#!/bin/sh\necho 'error: a.swift:1: no such module' >&2\nexit 1\n"
  try inRepository(["Gate/Package.swift": "", "bin/swift": build]) { folder in
    try run(["chmod", "+x", "\(folder)/bin/swift"])
    let path = "\(folder)/bin:/usr/bin:/bin"
    let (end, text) = try attempt(
      [try besideTheTests("gate-launcher"), "test"], in: folder, environment: ["PATH": path])
    #expect(end == .exited(1))
    let lines = text.split(separator: "\n")
    try #require(lines.count == 2, "\(text)")
    #expect(lines[0] == "error: a.swift:1: no such module")
    #expect(
      lines[1]
        == "gate: swift build --package-path Gate --product gate --build-system native ended with 1, saying the "
        + "above, so no gate ran")
  }
}

@Test func aBuildWithAStaleModuleCacheNamesTheFix() throws {
  let build =
    "#!/bin/sh\necho \"error: file '/other/x.pcm' was compiled with module cache path '/other'\" >&2\nexit 1\n"
  try inRepository(["Gate/Package.swift": "", "bin/swift": build]) { folder in
    try run(["chmod", "+x", "\(folder)/bin/swift"])
    let path = "\(folder)/bin:/usr/bin:/bin"
    let (end, text) = try attempt(
      [try besideTheTests("gate-launcher"), "test"], in: folder, environment: ["PATH": path])
    #expect(end == .exited(1))
    #expect(
      text.hasSuffix(
        "gate: Gate/.build was built in another folder (a gate moved to Gate/): remove Gate/.build and run gate again"
      ), "\(text)")
  }
}

@Test func gateWithoutSwiftOnPathOrInSwiftlyIsRefused() throws {
  try inFolder { home in
    let (end, text) = try attempt(
      [try besideTheTests("gate-launcher"), "test"], in: home,
      environment: ["HOME": home, "PATH": "\(home)/empty"])
    #expect(end == .exited(1))
    #expect(
      text
        == "gate: no swift on the PATH: install a Swift toolchain (swiftly on Linux, Xcode on macOS)",
      "\(text)")
  }
}

@Test func gateFindsSwiftInSwiftlyUnsetsGitHookVariablesAndSendsBuildOutputToStderr() throws {
  let variables = gitVariablesOfAHook.joined(separator: " ")
  let swift = """
    #!/bin/sh
    echo "build:$*"
    /bin/mkdir -p Gate/.build/debug
    /bin/cat >Gate/.build/debug/gate <<'EOF'
    #!/bin/sh
    echo "words:$*"
    for v in \(variables); do
      eval "val=\\${$v-UNSET}"
      echo "$v=$val"
    done
    EOF
    /bin/chmod +x Gate/.build/debug/gate
    """
  try inRepository(["Gate/Package.swift": "", "sub/a": "1"]) { folder in
    try inFolder { home in
      let swiftly = "\(home)/.local/share/swiftly/bin"
      try FileManager.default.createDirectory(atPath: swiftly, withIntermediateDirectories: true)
      try #require(
        FileManager.default.createFile(
          atPath: "\(swiftly)/swift", contents: Data(swift.utf8),
          attributes: [.posixPermissions: 0o755]))
      // git alone on PATH (no /bin, which holds swift on usrmerge Linux images)
      let gitPath = try programOnPath("git")
      let bin = "\(home)/git-only"
      try FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
      try FileManager.default.createSymbolicLink(
        atPath: "\(bin)/git", withDestinationPath: gitPath)
      let stdoutFile = "\(home)/stdout"
      let stderrFile = "\(home)/stderr"
      var environment: [String: String] = ["HOME": home, "PATH": bin]
      for variable in gitVariablesOfAHook {
        environment[variable] = "/bogus/\(variable)"
      }
      let end = try Running(
        [try besideTheTests("gate-launcher"), "one", "two"],
        in: "\(folder)/sub", environment: environment,
        output: stdoutFile, errors: stderrFile
      ).wait()
      let stdout = try String(contentsOfFile: stdoutFile, encoding: .utf8)
      let stderr = try String(contentsOfFile: stderrFile, encoding: .utf8)
      #expect(end == .exited(0), "stdout: \(stdout)\nstderr: \(stderr)")
      #expect(
        stderr == "build:build --package-path Gate --product gate --build-system native --quiet\n",
        "\(stderr)")
      let expected =
        (["words:one two"] + gitVariablesOfAHook.map { "\($0)=UNSET" }).joined(separator: "\n")
        + "\n"
      #expect(stdout == expected, "\(stdout)")
    }
  }
}

/// git's own words say why, as a worktree whose main checkout moved is a checkout git cannot read.
@Test func aCheckoutGitCannotReadIsRefusedInGitsWords() throws {
  let gate = try besideTheTests("gate-launcher")
  try inRepository(["a": "a"]) { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/moved", withIntermediateDirectories: false)
    try Data("gitdir: /nowhere/x\n".utf8).write(to: URL(fileURLWithPath: "\(folder)/moved/.git"))
    let refused = try attempt([gate, "test"], in: "\(folder)/moved")
    #expect(refused.end == .exited(128))
    // git's words, which Linux's git ends with the folder named and Apple's with "(null)"
    let lines = refused.text.split(separator: "\n")
    try #require(lines.count == 2, "\(refused.text)")
    #expect(lines[0].hasPrefix("fatal: not a git repository"), "\(refused.text)")
    // the folder as the shell has it, /private/var/… on macOS
    let here = try answer(["pwd", "-P"], in: "\(folder)/moved")
    #expect(
      lines[1]
        == "gate: git rev-parse --show-toplevel ended with 128 in \(here), saying the above: run gate inside the "
        + "repository's checkout")
  }
}

@Test func gateAloneOutsideARepositoryWithAGateListsLauncherCommandsAndSaysNoRepository() throws {
  let gate = try besideTheTests("gate-launcher")
  try inFolder { empty in
    let (end, text) = try attempt([gate], in: empty)
    #expect(end == .exited(1))
    let lines = text.split(separator: "\n")
    try #require(lines.count == 2, "\(text)")
    #expect(lines[0].hasPrefix("gate: the launcher's commands are gate test-main "), "\(text)")
    #expect(lines[1].contains("there is no repository with a Gate/ here"), "\(text)")
    #expect(lines[1].hasSuffix(", so no repository command"), "\(text)")
  }
}

@Test func gateTestMainRunsOutsideAnyCheckoutAndHandlesLockAndSignals() throws {
  let gate = try besideTheTests("gate-launcher")
  try inFolder { home in
    let projects = "\(home)/projects"
    try FileManager.default.createDirectory(atPath: projects, withIntermediateDirectories: true)
    let refused = try attempt([gate, "test-main"], in: home, environment: ["HOME": home])
    #expect(refused.end == .exited(1))
    #expect(refused.text.contains("gate test-main <folder of the repositories>"), "\(refused.text)")
    let ran = try attempt(
      [gate, "test-main", projects, "--tell", "/usr/bin/true", "--alert", "/usr/bin/true"],
      in: home, environment: ["HOME": home])
    #expect(ran.end == .exited(0), "\(ran.text)")
    #expect(ran.text.contains("the gates may open"), "\(ran.text)")
    #expect(FileManager.default.fileExists(atPath: "\(home)/.cache/onegate/background/known"))
    let lockPath = "\(home)/.cache/onegate/locks/gate-test-main.lock"
    #expect(FileManager.default.fileExists(atPath: lockPath))

    // runs inside a checkout whose Gate/ does not build, without reading Gate/
    try inRepository(["Gate/Package.swift": "not valid swift"]) { brokenRepo in
      let fromRepo = try attempt(
        [gate, "test-main", projects, "--tell", "/usr/bin/true", "--alert", "/usr/bin/true"],
        in: brokenRepo, environment: ["HOME": home])
      #expect(fromRepo.end == .exited(0), "\(fromRepo.text)")
    }

    // while another process holds gate-test-main.lock: invalid words are refused immediately, and a waiting run
    // interrupted by SIGTERM exits 143 with the signal summary
    let lockFd = unsafe open(lockPath, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
    try #require(lockFd >= 0)
    defer {
      flock(lockFd, LOCK_UN)
      close(lockFd)
    }
    try #require(flock(lockFd, LOCK_EX | LOCK_NB) == 0)

    let refusedWhileLocked = try attempt(
      [gate, "test-main"], in: home, environment: ["HOME": home], stoppingAfter: 10)
    #expect(refusedWhileLocked.end == .exited(1))
    #expect(refusedWhileLocked.text.contains("gate test-main <folder of the repositories>"))

    let signalled = try attempt(
      [
        "bash", "-c",
        """
        HOME="$1" "$0" test-main "$2" --tell /usr/bin/true --alert /usr/bin/true >"$1/said" 2>&1 & pid=$!
        SECONDS=0; until grep -qs "waiting for the other run of the gate gate-test-main" "$1/said" || ! kill -0 $pid; do ((SECONDS < 15)) || exit 3; sleep 0.05; done
        kill -TERM $pid
        status=0; wait $pid || status=$?
        echo "status:$status"
        """, gate, home, projects,
      ], in: home)
    let said = try String(contentsOfFile: "\(home)/said", encoding: .utf8)
    #expect(signalled.text == "status:\(128 + SIGTERM)", "\(signalled.text)\n\(said)")
    #expect(said.contains("gate: ended by SIGTERM, exit status 143"), "\(said)")
  }
}

@Test func gateOutsideARepositoryWithAGateIsRefusedWithWhatAGateIs() throws {
  let gate = try besideTheTests("gate-launcher")
  try inRepository(["a": "a"]) { folder in
    let refused = try attempt([gate, "test"], in: folder)
    #expect(refused.end == .exited(1))
    #expect(
      refused.text
        == "gate: \(try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)) holds no Gate/Package.swift: a "
        + "repository's gate is a Swift package on OneGate at Gate/")
  }
}

#if os(Linux)
  /// In a folder whose name strace escapes and a shell would end a word at. Of the steps, `left` leaves a program
  /// running that opens a file once the next step runs, and `made` reads what it wrote itself.
  @Test func gateReadsNamesTheFileAStepOpensAndItsReadsDoNot() throws {
    try inRepository([
      ".gitignore": ".build/\n/\(link)\n", ".build/a": "", "a": "1", "b": "1", "c": "1",
      "late": "1",
      "kit/Package.swift": """
      // swift-tools-version: 6.2
      import PackageDescription

      let package = Package(name: "kit", targets: [.testTarget(name: "KitTests")])

      """,
      "kit/Tests/KitTests/KitTests.swift": "import Testing\n\n@Test func checks() {}\n",
      "Gate/Package.swift": manifest,
      "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
      "Gate/Sources/gate/main.swift": """
      import OneGate

      func sh(_ script: String) throws {
        let (end, text) = try attempt(["sh", "-c", script])
        if end != .exited(0) { throw Refused(text) }
      }

      let part = Part("p") { (steps) throws(PartStopped) in
        steps.step("whole", reads: ["a"]) { try sh("cat a") }
        steps.step("misses", reads: ["a"]) { try sh("cat a b") }
        steps.step("left", reads: ["a"]) {
          try sh("setsid sh -c 'sleep 1; cat late; sleep 100; echo 1 >.build/outlived' >/dev/null 2>&1 &")
        }
        steps.step("native", reads: ["a"]) {
          try sh("cd kit && swift test --build-system native")
        }
        steps.step("made", reads: ["a"]) { try sh("echo 1 >made; cat made; echo 1 >c; sleep 2") }
      }
      gateMain(on: [.linux], test: TestCommand { _ in [part] })

      """.replacingOccurrences(of: "  steps.step", with: "  try steps.step"),
    ]) { made in
      let folder = "\(made)-é 'q"
      try FileManager.default.moveItem(atPath: made, toPath: folder)
      defer { try? FileManager.default.moveItem(atPath: folder, toPath: made) }
      try FileManager.default.createSymbolicLink(
        atPath: "\(folder)/\(link)", withDestinationPath: checkout)
      let (end, text) = try attempt([try besideTheTests("gate-launcher"), "reads"], in: folder)
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains("p/misses reads files its reads do not name:\n  b, which it opened\n"),
        "\(text)")
      #expect(
        text.contains("p/left reads files its reads do not name:\n  late, which it opened\n"),
        "\(text)")
      let native = try #require(text.range(of: "p/native reads files its reads do not name:\n"))
      #expect(
        text[native.upperBound...].contains("  kit/Tests/KitTests/KitTests.swift, "), "\(text)")
      #expect(!text.contains("p/whole reads"))
      #expect(!text.contains("p/made reads"))
      // the program left running is not waited for
      #expect(!FileManager.default.fileExists(atPath: "\(folder)/.build/outlived"))
      let records = try gitAnswer(
        ["rev-parse", "--path-format=absolute", "--git-path", "gate-records"], in: folder)
      #expect(!FileManager.default.fileExists(atPath: records))
    }
  }

  /// A traced run that ran no test step is told by its own end on gate reads's last line, which `gate test-main`
  /// tells one such run from another by: a check that stopped its part, or the gate's refusal before any part.
  @Test func gateReadsThatJudgedNothingNamesTheEndOfTheTracedRun() throws {
    try inRepository([
      ".gitignore": ".build/\n/\(link)\n/refuse\n", "a": "1",
      "Gate/Package.swift": manifest,
      "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
      "Gate/Sources/gate/main.swift": """
      import Foundation
      import OneGate

      let part = Part("p") { (steps) throws(PartStopped) in
        try steps.check("c") { throw Refused("the check fails") }
        try steps.step("s", reads: ["a"]) {}
      }
      gateMain(
        on: [.linux],
        test: TestCommand { _ in
          if FileManager.default.fileExists(atPath: "refuse") { throw Refused("the gate refuses\\nits run") }
          return [part]
        })

      """,
    ]) { folder in
      try FileManager.default.createSymbolicLink(
        atPath: "\(folder)/\(link)", withDestinationPath: checkout)
      func lastLine() throws -> String {
        let (end, text) = try attempt([try besideTheTests("gate-launcher"), "reads"], in: folder)
        #expect(end == .exited(69), "\(text)")
        return String(text.split(separator: "\n").last ?? "")
      }
      #expect(
        try lastLine().hasPrefix(
          "gate: the run ended with exit status 1 (stopped at p/c) before any test step"))
      try write(["refuse": ""], in: folder)
      #expect(
        try lastLine().hasPrefix(
          "gate: the run ended with exit status 1 (refused: the gate refuses its run: the gate's commands are "
        ))
    }
  }

  /// `gate test-main` runs gate reads in a worktree git added, which holds none of the main checkout's ignored files:
  /// they are linked there for a run on the machine, are no file of the repository its reads could miss, and stay after it.
  @Test func gateReadsInAWorktreeReadsTheMainCheckoutsIgnoredFiles() throws {
    try inRepository([
      ".gitignore": ".build/\n/\(link)\n/data\n*.bin\n", "a": "1",
      "Gate/Dockerfile": "FROM swift:6.4.3-trixie\nLABEL onegate.reads=\"data rom.bin\"\n",
      "Gate/Package.swift": manifest,
      "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
      "Gate/Sources/gate/main.swift": """
      import OneGate

      let part = Part("p") { (steps) throws(PartStopped) in
        try steps.step("data", reads: ["a"]) { try run(["sh", "-c", "ls data && cat data/x rom.bin"]) }
      }
      gateMain(on: [.linux], test: TestCommand { _ in [part] })

      """,
    ]) { folder in
      try FileManager.default.createDirectory(
        atPath: "\(folder)/data", withIntermediateDirectories: true)
      try "1".write(toFile: "\(folder)/data/x", atomically: true, encoding: .utf8)
      try "1".write(toFile: "\(folder)/rom.bin", atomically: true, encoding: .utf8)
      let worktree = "\(folder)-worktree"
      try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
      defer { try? FileManager.default.removeItem(atPath: worktree) }
      try FileManager.default.createSymbolicLink(
        atPath: "\(worktree)/\(link)", withDestinationPath: checkout)
      let (end, text) = try attempt([try besideTheTests("gate-launcher"), "reads"], in: worktree)
      #expect(end == .exited(0), "\(text)")
      let here = try answer(["realpath", worktree])
      #expect(
        text.contains("gate: \(here)/data \(here)/rom.bin linked to the clone's main checkout "),
        "\(text)")
      #expect(
        text.contains("gate: 1 test steps opened no file that their reads do not name"), "\(text)")
      // the links stay, for the later runs here
      let main = try answer(["realpath", folder])
      #expect(
        try FileManager.default.destinationOfSymbolicLink(atPath: "\(worktree)/data")
          == "\(main)/data")
      // and a gate test there, on the machine itself
      let tested = try attempt([try besideTheTests("gate-launcher"), "test"], in: worktree)
      #expect(tested.end == .exited(0), "\(tested.text)")
      #expect(tested.text.contains("p: data passed"), "\(tested.text)")
      let status = try gitAnswer(["status", "--porcelain"], in: worktree)
      // the build's Package.resolved is there, and nothing of the links
      #expect(status == "?? Gate/Package.resolved", "\(status)")
      #expect(!tested.text.contains(" linked to the clone's main checkout "), "\(tested.text)")
    }
  }

  /// Two runs in one worktree: the first links what it lacks, the second reads through the link, and the first ends
  /// while the second still reads. The links stay after a run, so no run takes away what another reads.
  @Test func aRunInAWorktreeReadsTheLinkAnotherRunThereMadeAfterThatRunEnded() throws {
    let order = FileManager.default.temporaryDirectory.appendingPathComponent(
      "order-\(UUID().uuidString)"
    ).path
    try FileManager.default.createDirectory(atPath: order, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: order) }
    try inRepository([
      ".gitignore": ".build/\n/\(link)\n/data\n", "a": "1",
      "Gate/Dockerfile": "FROM swift:6.4.3-trixie\nLABEL onegate.reads=\"data\"\n",
      "Gate/Package.swift": manifest,
      "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
      "Gate/Sources/gate/main.swift": """
      import OneGate

      // the first run's step waits until the second's is in its step; the second's until the first has ended
      let script = \"""
        wait() { SECONDS=0; until [ -e "$ORDER/$1" ]; do ((SECONDS < 300)) || exit 3; sleep 0.05; done; }
        if [ "$ROLE" = first ]; then : >"$ORDER/first-linked"; wait second-reading
        else : >"$ORDER/second-reading"; wait first-ended; fi
        cat data/x
        \"""
      let part = Part("p") { (steps) throws(PartStopped) in
        try steps.step("data", reads: ["a"]) { try run(["bash", "-c", script]) }
      }
      gateMain(on: [.linux], test: TestCommand { _ in [part] })

      """,
    ]) { folder in
      try FileManager.default.createDirectory(
        atPath: "\(folder)/data", withIntermediateDirectories: true)
      try "1".write(toFile: "\(folder)/data/x", atomically: true, encoding: .utf8)
      let worktree = "\(folder)-worktree"
      try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
      defer { try? FileManager.default.removeItem(atPath: worktree) }
      try FileManager.default.createSymbolicLink(
        atPath: "\(worktree)/\(link)", withDestinationPath: checkout)
      let gate = try besideTheTests("gate-launcher")
      // built once before, so the two runs do not wait for each other's build
      _ = try attempt([gate, "standard"], in: worktree)
      let (end, text) = try attempt(
        [
          "bash", "-c",
          """
          ROLE=first "$0" test >"$ORDER/first.txt" 2>&1 & one=$!
          SECONDS=0; until [ -e "$ORDER/first-linked" ]; do ((SECONDS < 600)) || exit 3; sleep 0.05; done
          ROLE=second "$0" test >"$ORDER/second.txt" 2>&1 & two=$!
          status=0; wait $one || status=$?; echo "first ended with $status"
          : >"$ORDER/first-ended"
          status=0; wait $two || status=$?; echo "second ended with $status"
          """, gate,
        ], in: worktree, environment: ["ORDER": order])
      let first = (try? String(contentsOfFile: "\(order)/first.txt", encoding: .utf8)) ?? ""
      let second = (try? String(contentsOfFile: "\(order)/second.txt", encoding: .utf8)) ?? ""
      #expect(end == .exited(0), "\(text)")
      #expect(text == "first ended with 0\nsecond ended with 0", "\(text)\n\(first)\n\(second)")
      #expect(
        (try? FileManager.default.destinationOfSymbolicLink(atPath: "\(worktree)/data")) != nil)
    }
  }

  private func withFakeDocker(
    _ script: String, _ work: (_ folder: String, _ environment: [String: String]) throws -> Void
  ) throws {
    try inRepository([
      ".gitignore": ".build/\n/\(link)\n/fakebin/\n",
      "src/a": "1",
      "Gate/Dockerfile": "FROM swift:6.4.3-trixie\n",
      "Gate/Package.swift": manifest,
      "Gate/Sources/gate/main.swift": """
      import OneGate

      let unit = Part("src") { (steps) throws(PartStopped) in try steps.step("unit", reads: ["src"]) {} }
      gateMain(on: [.linux], test: TestCommand { _ in [unit] })

      """,
      "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
    ]) { folder in
      try FileManager.default.createSymbolicLink(
        atPath: "\(folder)/\(link)", withDestinationPath: checkout)
      try FileManager.default.createDirectory(
        atPath: "\(folder)/fakebin", withIntermediateDirectories: true)
      try "#!/bin/sh\n\(script)\n".write(
        toFile: "\(folder)/fakebin/docker", atomically: true, encoding: .utf8)
      try run(["chmod", "+x", "\(folder)/fakebin/docker"])
      let swiftFolder = URL(fileURLWithPath: try programOnPath("swift")).deletingLastPathComponent()
        .path
      let path = "\(folder)/fakebin:\(swiftFolder):/usr/local/bin:/usr/bin:/bin"
      try work(folder, ["PATH": path])
    }
  }

  @Test func aRefusedDockerNamesTheDockerGroupFix() throws {
    try withFakeDocker(
      "echo 'permission denied while trying to connect to the Docker daemon socket' >&2; exit 1"
    ) { folder, environment in
      let (end, text) = try attempt(
        [try besideTheTests("gate-launcher"), "test", "--all"], in: folder, environment: environment
      )
      #expect(end == .exited(1))
      #expect(text.contains("this user needs to be in the group docker"), "\(text)")
    }
  }

  /// Two runs that begin at once find the same container of a dead one, and one of them deletes it first.
  @Test func whatCannotBeDeletedOfADeadRunIsSaidAndStopsNoRun() throws {
    let dead = try answer(["sh", "-c", "echo $$"])
    let script = """
      case "$1" in
        ps) echo "gate-\(dead)-aaaaaaaa \(dead)" ;;
        rm) echo "No such container" >&2; exit 1 ;;
        images) echo "sha256:dead0000" ;;
        image) echo "\(dead)" ;;
        rmi) echo "image is being used" >&2; exit 1 ;;
        build) echo "reached build" >&2; exit 1 ;;
      esac
      """
    try withFakeDocker(script) { folder, environment in
      let (_, text) = try attempt(
        [try besideTheTests("gate-launcher"), "test", "--all"], in: folder, environment: environment
      )
      #expect(text.contains("reached build"), "\(text)")
      #expect(text.contains("is not deleted: No such container"), "\(text)")
      #expect(text.contains("is not deleted: image is being used"), "\(text)")
      // not of a folder: those are the machine's own, where a run that was killed may have left one for this to delete
      #expect(!text.contains("gate: deleted the "), "\(text)")
    }
  }
#endif
