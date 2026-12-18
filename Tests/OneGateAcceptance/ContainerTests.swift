#if os(Linux)
  import Foundation
  import OneGate
  import OneGateFixtures
  import Testing

  private let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().path

  private let manifest = """
    // swift-tools-version: 6.2
    import PackageDescription

    let strict: [SwiftSetting] = [
      .treatAllWarnings(as: .error),
      .enableUpcomingFeature("ExistentialAny"),
      .enableUpcomingFeature("MemberImportVisibility"),
      .enableUpcomingFeature("InternalImportsByDefault"),
      .strictMemorySafety(),
    ]

    let package = Package(
      name: "trial-gate",
      platforms: [.macOS(.v26)],
      dependencies: [.package(path: "../onegate")],
      targets: [
        .executableTarget(
          name: "gate", dependencies: [.product(name: "OneGate", package: "onegate")],
          swiftSettings: strict),
        .testTarget(name: "GateTests", swiftSettings: strict),
      ])

    """

  /// The whole way of a full run, from no Dockerfile to its pass recorded in the clone.
  @Test func aFullRunSeesWhatItsDockerfileNamesAndNothingElseOfTheMachine() throws {
    let name = "a-test-\(UUID().uuidString)"
    let mark = "\(NSHomeDirectory())/.cache/\(name)"
    try "of this machine".write(toFile: mark, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(atPath: mark) }
    try inRepository([
      ".gitignore": ".build/\n/kept/\n/out/\n",
      "src/a": "1",
      "Gate/Package.swift": manifest,
      "Gate/Sources/gate/main.swift": """
      import Foundation
      import OneGate

      let unit = Part("src") { (steps) throws(PartStopped) in
        try steps.step("home", reads: ["src"]) {
          let mark = "\\(NSHomeDirectory())/.cache/\(name)"
          guard !FileManager.default.fileExists(atPath: mark) else {
            throw Refused("the machine's home folder is here")
          }
          try "x".write(
            toFile: "\\(NSHomeDirectory())/written", atomically: true, encoding: .utf8)
          if getuid() == 0 { throw Refused("a step runs as root") }
          // as Go leaves its modules
          try run(["bash", "-c", "mkdir -p ~/go/mod && touch ~/go/mod/a && chmod 555 ~/go/mod"])
        }
        try steps.step("tool", reads: ["src"]) { try run(["tree", "--version"]) }
        // what ships, built in the container and kept on the machine: in a run that reads no file git ignores
        let ships =
          FileManager.default.fileExists(atPath: "kept")
          ? nil : Shipped(["out/app"], testedBy: "uses")
        try steps.step("build", reads: ["src"], ships: ships) {
          try run(["sh", "-c", "mkdir -p out && echo app >out/app"])
        }
        try steps.step("uses", reads: ["src"]) { try run(["grep", "-q", "app", "out/app"]) }
        try steps.step("held", reads: ["src"]) {
          try run(["sh", "-c", "grep -q 1 src/a || { echo held; sleep 600; }"])
        }
        if FileManager.default.fileExists(atPath: "/run/systemd/system") {
          try steps.step("broken", reads: ["src"]) {
            try passing(["sh", "-c", "echo why it failed; exit 1"], fix: "mend it")
          }
          try steps.step("unit", reads: ["src"]) {
            guard ProcessInfo.processInfo.environment["SET_BY"] == "dockerfile" else {
              throw Refused("the Dockerfile's ENV is not a step's")
            }
            let score = try answer([
              "systemd-run", "--user", "--quiet", "--wait", "--pipe", "--collect", "cat",
              "/proc/self/oom_score_adj",
            ])
            guard let score = Int(score), score < 1000 else {
              throw Refused("a unit has the score \\(score), so a step can mark none to be killed first")
            }
            // a unit of the user's manager is held to the limits it is given, as a wall round a program is
            let held = try answer([
              "systemd-run", "--user", "--quiet", "--wait", "--pipe", "--collect",
              "-p", "MemoryMax=1073741824", "-p", "TasksMax=30", "sh", "-c",
              "c=/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup); cat $c/memory.max $c/pids.max",
            ])
            guard held == "1073741824\\n30" else {
              throw Refused("a unit given 1 GiB and 30 tasks has \\(held)")
            }
          }
        }
        // the label gives it, for an emulator
        try steps.step("device", reads: ["src"]) {
          guard FileHandle(forUpdatingAtPath: "/dev/kvm") != nil else {
            throw Refused("/dev/kvm cannot be opened to read and write")
          }
        }
        if FileManager.default.fileExists(atPath: "kept") {
          try steps.step("kept", reads: ["src"]) {
            guard try String(contentsOfFile: "kept/file", encoding: .utf8) == "of no commit" else {
              throw Refused("kept/file is another")
            }
            if FileManager.default.isWritableFile(atPath: "kept/file") {
              throw Refused("kept/file can be written")
            }
          }
        }
      }
      gateMain(on: [.linux], test: TestCommand { _ in [unit] })

      """,
      "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
    ]) { folder in
      for path in ["Package.swift", "Package.resolved", "Sources", "Tests"] {
        try FileManager.default.createDirectory(
          atPath: "\(folder)/onegate", withIntermediateDirectories: true)
        try FileManager.default.copyItem(
          atPath: "\(checkout)/\(path)", toPath: "\(folder)/onegate/\(path)")
      }
      let gate = try besideTheTests("gate-launcher")
      func all() throws -> (end: End, text: String) {
        try attempt([gate, "test", "--all"], in: folder)
      }
      let none = try all()
      #expect(none.end == .exited(1))
      #expect(none.text.contains("Gate/Dockerfile is not there"), "\(none.text)")
      #expect(none.text.contains("\nFROM swift:"), "\(none.text)")

      func dockerfile(_ packages: String, labels: String = "") throws {
        let swift = try answer(["swift", "--version"]).split(separator: " ")
          .first { $0.first?.isNumber == true }
        try """
        FROM swift:\(try #require(swift))-trixie
        RUN apt-get update -q && apt-get install -qy --no-install-recommends \(packages)
        \(labels)
        """.write(toFile: "\(folder)/Gate/Dockerfile", atomically: true, encoding: .utf8)
      }
      let device = "LABEL onegate.devices=\"/dev/kvm\"\n"
      let labels =
        "LABEL onegate.boots=systemd\nLABEL onegate.reads=\"kept/file\"\nENV SET_BY=dockerfile\n"
        + device
      try FileManager.default.createDirectory(
        atPath: "\(folder)/kept", withIntermediateDirectories: true)
      try "of no commit".write(
        toFile: "\(folder)/kept/file", atomically: true, encoding: .utf8)
      try dockerfile("curl systemd systemd-sysv dbus-user-session", labels: labels)
      let booted = try all()
      #expect(booted.end == .exited(1))
      #expect(booted.text.contains("; it is given this machine's /dev/kvm"), "\(booted.text)")
      for step in ["home", "unit", "kept", "device"] {
        #expect(booted.text.contains("src: \(step) passed"), "\(booted.text)")
      }
      #expect(
        booted.text.contains("add the Debian package that holds tree to its apt-get install"),
        "\(booted.text)")

      let printed = try #require(booted.text.firstMatch(of: /all it printed: (\S+)/)).output.1
      #expect(
        try String(contentsOfFile: String(printed), encoding: .utf8).contains("why it failed"))

      try FileManager.default.removeItem(atPath: "\(folder)/kept")
      try dockerfile("curl tree", labels: device)
      // what ships is a commit's
      try git(["add", "--all"], in: folder)
      try git(["commit", "--quiet", "--message", "the Dockerfile"], in: folder)
      let passed = try all()
      #expect(passed.end == .exited(0), "\(passed.text)")
      #expect(
        passed.text.contains("gate: out/app, shipped by the run in the container, are kept in "),
        "\(passed.text)")
      try inFolder { target in
        let given = try attempt([gate, "shipped", target], in: folder)
        #expect(given.end == .exited(0), "\(given.text)")
        #expect(try String(contentsOfFile: "\(target)/out/app", encoding: .utf8) == "app\n")
      }
      let home = try #require(passed.text.firstMatch(of: /gate-[0-9]+-[0-9a-f]{8}/)).output
      #expect(
        !FileManager.default.fileExists(
          atPath: "\(NSHomeDirectory())/.cache/onegate/containers/\(home)"))
      let again = try all()
      #expect(again.text.contains("src already passed on Linux"), "\(again.text)")

      // the third run ran no step, and has no times
      let (_, times) = try attempt([gate, "times"], in: folder)
      #expect(times.contains("the last 2 runs of every step"), "\(times)")
      #expect(times.contains(" s, none before: src/tool"), "\(times)")
      #expect(times.contains(" s before: src/home"), "\(times)")
      #expect(times.contains(": gate/image"), "\(times)")

      // given up as a run that gives way is: as its container starts, in a step, and in one of a container that systemd
      // boots, where no signal reaches the gate inside
      try "2".write(toFile: "\(folder)/src/a", atomically: true, encoding: .utf8)
      for (line, step, boots) in [
        ("every step runs in a container", "", false), ("^held", "src/held", false),
        ("^held", "src/held", true),
      ] {
        if boots {
          try dockerfile(
            "curl tree systemd systemd-sysv dbus-user-session",
            labels: "LABEL onegate.boots=systemd\nENV SET_BY=dockerfile\n")
        }
        // by a shell, as a program Foundation starts from a test's thread has every signal blocked
        let given = try attempt(
          [
            "bash", "-c",
            """
            "$0" test --all >said 2>&1 & pid=$!
            until grep -qs "$1" said || ! kill -0 $pid; do sleep 0.05; done
            kill -TERM $pid
            SECONDS=0; status=0; wait $pid || status=$?
            echo "ended with $status"
            ((SECONDS < 30)) || echo "after $SECONDS s"
            """, gate, line,
          ], in: folder)
        let said = try String(contentsOfFile: "\(folder)/said", encoding: .utf8)
        #expect(given.text == "ended with \(128 + SIGTERM)", "\(given.text) \(said)")
        let name = try #require(said.firstMatch(of: /gate-[0-9]+-[0-9a-f]{8}/)).output
        #expect(
          try answer(["docker", "ps", "--all", "--quiet", "--filter", "name=\(name)"]).isEmpty)
        let left = try answer([
          "docker", "ps", "--all", "--filter", "label=onegate.gate", "--format", "{{.Mounts}}",
        ])
        #expect(!left.contains(folder))
        let last = try #require(said.split(separator: "\n").last)
        #expect(last.hasPrefix("gate: ended by SIGTERM, exit status 143, "), "\(said)")
        #expect(last.contains(" s into the run in the container \(name)"), "\(said)")
        for deleted in ["the container \(name)", "the image sha256:", "/containers/\(name)"] {
          #expect(last.contains(deleted), "\(said)")
        }
        #expect(last.contains(" Left: nothing it knows of."), "\(said)")
        // the gate in the container says its own, and the one outside where that was
        if !step.isEmpty {
          let isSaidInside = said.contains(" s into the step \(step). Ended: sh -c ")
          #expect(isSaidInside == !boots, "\(said)")
          #expect(last.contains("container \(name) (which was in the step \(step))."), "\(said)")
        }
      }

      // onegate-background runs in a worktree git added, which holds no file git ignores: there kept/file is the main
      // checkout's. Its src/a is the commit's, so no step is held
      let worktree = "\(folder)-worktree"
      try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
      defer { try? FileManager.default.removeItem(atPath: worktree) }
      try FileManager.default.createDirectory(
        atPath: "\(folder)/kept", withIntermediateDirectories: true)
      try "of no commit".write(
        toFile: "\(folder)/kept/file", atomically: true, encoding: .utf8)
      try dockerfile("curl tree", labels: "LABEL onegate.reads=\"kept/file\"\n" + device)
      for path in ["onegate", "Gate/Dockerfile"] {
        try? FileManager.default.removeItem(atPath: "\(worktree)/\(path)")
        try FileManager.default.copyItem(
          atPath: "\(folder)/\(path)", toPath: "\(worktree)/\(path)")
      }
      let added = try attempt([gate, "test", "--all"], in: worktree)
      #expect(added.end == .exited(0), "\(added.text)")
      #expect(added.text.contains("src: kept passed"), "\(added.text)")
      #expect(
        added.text.contains(
          "kept/file of the clone's main checkout \(folder), as this worktree has none"),
        "\(added.text)")
    }
  }

  /// A process in the container's root cgroup while its systemd boots keeps systemd from giving the root its controllers,
  /// and the user's manager, made then, has none: no unit of it is held to a limit. So nothing is started in the container
  /// before they are given. Its systemd here starts 3 s late, as on a busy machine, and a docker beside the real one notes
  /// what the root had been given at each docker exec.
  @Test func nothingIsStartedInAContainerSystemdBootsBeforeItsRootHasItsControllers() throws {
    try inRepository([
      ".gitignore": ".build/\n/fakebin/\n",
      "src/a": "1",
      "Gate/Package.swift": manifest,
      "Gate/Sources/gate/main.swift": """
      import OneGate

      let unit = Part("src") { (steps) throws(PartStopped) in
        try steps.step("unit", reads: ["src"]) {
          let held = try answer([
            "systemd-run", "--user", "--quiet", "--wait", "--pipe", "--collect",
            "-p", "MemoryMax=1073741824", "-p", "TasksMax=30", "sh", "-c",
            "c=/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup); cat $c/memory.max $c/pids.max",
          ])
          guard held == "1073741824\\n30" else {
            throw Refused("a unit given 1 GiB and 30 tasks has \\(held)")
          }
        }
      }
      gateMain(on: [.linux], test: TestCommand { _ in [unit] })

      """,
      "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
    ]) { folder in
      for path in ["Package.swift", "Package.resolved", "Sources", "Tests"] {
        try FileManager.default.createDirectory(
          atPath: "\(folder)/onegate", withIntermediateDirectories: true)
        try FileManager.default.copyItem(
          atPath: "\(checkout)/\(path)", toPath: "\(folder)/onegate/\(path)")
      }
      let swift = try answer(["swift", "--version"]).split(separator: " ")
        .first { $0.first?.isNumber == true }
      try """
      FROM swift:\(try #require(swift))-trixie
      RUN apt-get update -q && apt-get install -qy --no-install-recommends curl systemd systemd-sysv dbus-user-session
      RUN rm /sbin/init && printf '#!/bin/sh\\nsleep 3\\nexec /lib/systemd/systemd "$@"\\n' >/sbin/init && chmod +x /sbin/init
      LABEL onegate.boots=systemd
      """.write(toFile: "\(folder)/Gate/Dockerfile", atomically: true, encoding: .utf8)
      try run(["git", "add", "-A"], in: folder)
      try run(["git", "commit", "--quiet", "-m", "Dockerfile"], in: folder)
      let docker = try programOnPath("docker")
      try FileManager.default.createDirectory(
        atPath: "\(folder)/fakebin", withIntermediateDirectories: true)
      try """
      #!/bin/sh
      if [ "$1" = exec ]; then
        for word in "$@"; do
          case $word in gate-*-*) name=$word ;; esac
        done
        pid=$(\(docker) inspect --format '{{.State.Pid}}' "$name")
        cgroup=$(sed -n 's/^0:://p' /proc/$pid/cgroup)
        echo "[$(cat /sys/fs/cgroup${cgroup%/init.scope}/cgroup.subtree_control)]" >>"\(folder)/fakebin/execs"
      fi
      exec \(docker) "$@"
      """.write(toFile: "\(folder)/fakebin/docker", atomically: true, encoding: .utf8)
      try run(["chmod", "+x", "\(folder)/fakebin/docker"])
      let path = try #require(ProcessInfo.processInfo.environment["PATH"])
      let ran = try attempt(
        [try besideTheTests("gate-launcher"), "test", "--all"], in: folder,
        environment: ["PATH": "\(folder)/fakebin:\(path)"])
      #expect(ran.end == .exited(0), "\(ran.text)")
      #expect(ran.text.contains("src: unit passed"), "\(ran.text)")
      let execs = try String(contentsOfFile: "\(folder)/fakebin/execs", encoding: .utf8)
        .split(separator: "\n")
      #expect(!execs.isEmpty)
      #expect(execs.allSatisfy { $0.contains("memory") && $0.contains("pids") }, "\(execs)")
    }
  }
#endif
