import Foundation
import OneGate
import OneGateFixtures
import Testing

/// A machine's temporary folder of the test's own, in which the runs have theirs.
private struct Machine {
  let folder: String

  var environment: [String: String] { asTheTemporaryFolder(folder) }

  /// The one folder that holds the runs' own.
  var ofTheRuns: String {
    #if os(macOS)
      "\(folder)/og"
    #else
      "\(folder)/og\(getuid())"
    #endif
  }

  func runs() throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: ofTheRuns).sorted()
  }

  func plant(_ files: [String: String], inTheRun name: String) throws {
    try write(files, in: "\(ofTheRuns)/\(name)")
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: ofTheRuns)
  }
}

private func onAMachine(
  _ gate: String, _ work: (_ machine: Machine, _ repository: String) throws -> Void
) throws {
  try inFolder { machine in
    try inRepository(["src/a": "1", "one-gate.json": gate]) { repository in
      try work(Machine(folder: machine), repository)
    }
  }
}

private func isThere(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

private func said(_ file: String, beside repository: String) throws -> String {
  try String(contentsOfFile: "\(repository)/../\(file)", encoding: .utf8)
    .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// All a step starts has it, by TMPDIR and by what mktemp asks, and it is gone however the step ended.
@Test(arguments: ["true", "false"])
func aRunHasATemporaryFolderOfItsOwnThatGoesWithIt(ends: String) throws {
  let step = describedStep(
    "makes", "echo $TMPDIR >../its; mktemp -d >../made; mkdir $TMPDIR/left; \(ends)")
  try onAMachine(describedGate(step)) { machine, repository in
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(ends == "true" ? 0 : 1), "\(run.text.asOneLog)")
    let its = try said("its", beside: repository)
    #expect(its.wholeMatch(of: /.*\/og[0-9]*\/[A-Za-z0-9]{6}\/?/) != nil, "\(its)")
    #expect(try said("made", beside: repository).contains(its), "\(its)")
    #expect(try machine.runs() == [])
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: machine.folder).count == 1,
      "\(run.text.asOneLog)")
  }
}

/// `swift package` leaves a folder of its compiler's and lock files at each call.
@Test func whatSwiftPMLeavesGoesWithTheRun() throws {
  let step = describedStep(
    "describes", "swift package dump-package >../dump && ls -A $TMPDIR >../left")
  try onAMachine(describedGate(step)) { machine, repository in
    try write(
      [
        "Package.swift": """
        // swift-tools-version: 6.2
        import PackageDescription

        let package = Package(name: "Kite")

        """
      ], in: repository)
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.text.asOneLog)")
    #expect(try said("left", beside: repository).contains("TemporaryDirectory."))
    #expect(try machine.runs() == [])
    #expect(try FileManager.default.contentsOfDirectory(atPath: machine.folder).count == 1)
  }
}

/// A gate that a step starts, of another clone as its own is held, whose folder goes first.
@Test func aRunInsideARunHasItsOwnWithinIt() throws {
  let outer = describedStep(
    "outer",
    "echo $TMPDIR >../outer; git clone --quiet . ../clone; (cd ../clone && one-gate test --step src/inner); "
      + "ls $TMPDIR/og* >../left")
  let inner = describedStep("inner", "echo $TMPDIR >../inner")
  try onAMachine(describedGate(outer, inner)) { machine, repository in
    let run = try oneGate(
      "test", "--step", "src/outer", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.text.asOneLog)")
    let (outer, inner) = (
      try said("outer", beside: repository), try said("inner", beside: repository)
    )
    #expect(inner.hasPrefix("\(outer)"), "\(inner) in \(outer)")
    #expect(inner.dropFirst(outer.count).wholeMatch(of: /\/?og[0-9]*\/[A-Za-z0-9]{6}\/?/) != nil)
    #expect(try said("left", beside: repository) == "")
    #expect(try machine.runs() == [])
  }
}

@Test func aStepThatNamesTMPDIRKeepsItsOwn() throws {
  let step = describedStep("says", "echo $TMPDIR >../its").replacing(
    #""fix""#, with: #""environment": { "TMPDIR": "/kite" }, "fix""#)
  try onAMachine(describedGate(step)) { machine, repository in
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.text.asOneLog)")
    #expect(try said("its", beside: repository) == "/kite")
  }
}

/// The lock of a killed run is let go by the kernel. The next run, of any repository and of a subcommand that runs no gate
/// too, removes that one's folder, with a link in it and not what the link names, and neither one whose run goes on nor
/// anything else of the machine's folder.
@Test func whatAKilledRunLeftGoesWithTheNextAndNothingElse() throws {
  let step = describedStep(
    "dies",
    "mkdir $TMPDIR/made && ln -s / $TMPDIR/made/root && ln -s $PWD/.. $TMPDIR/link; kill -KILL $PPID"
  )
  try onAMachine(describedGate(step)) { machine, repository in
    let killed = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(killed.end == .signaled(SIGKILL), "\(killed.text.asOneLog)")
    let left = try machine.runs()
    #expect(left.count == 1, "\(left)")
    try machine.plant(["a": "a"], inTheRun: "aliveA")
    try machine.plant(["a": "a"], inTheRun: "is-no-run")
    try write(["gate-kite-1-aaaaaa/a": "a", "aaaaaa/a": "a"], in: machine.folder)
    let held = unsafe open("\(machine.ofTheRuns)/aliveA", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    defer { close(held) }
    #expect(flock(held, LOCK_EX | LOCK_NB) == 0)

    let next = try oneGate("systems", in: repository, environment: machine.environment)
    #expect(next.end == .exited(0), "\(next.text.asOneLog)")
    #expect(
      next.text.asOneLog.contains(
        "one-gate: removing the temporary folders of runs that were killed, in "),
      "\(next.text.asOneLog)")
    #expect(
      next.text.asOneLog.contains(
        "one-gate: removed 1 temporary folder of runs that were killed, in "),
      "\(next.text.asOneLog)")
    #expect(try machine.runs() == ["aliveA", "is-no-run"], "\(next.text.asOneLog)")
    for kept in ["gate-kite-1-aaaaaa/a", "aaaaaa/a"] {
      #expect(isThere("\(machine.folder)/\(kept)"))
    }
    #expect(isThere("\(repository)/src/a"))
    let last = try oneGate("systems", in: repository, environment: machine.environment)
    #expect(!last.text.asOneLog.contains("removed"), "\(last.text.asOneLog)")
  }
}

/// The next run removes the rest.
@Test func noFolderOfAKilledRunIsBegunAfterASignal() throws {
  try onAMachine(describedGate(describedStep("unit", "true"))) { machine, repository in
    for name in ["ended1", "ended2"] { try machine.plant(["a": "a"], inTheRun: name) }
    let run = try attempt(
      [try besideTheTests("interrupted-gate"), "deletes-what-killed-runs-left"], in: repository,
      environment: .ofThisProcess(adding: machine.environment))
    #expect(run.end == .exited(128 + SIGTERM), "\(run.text.asOneLog)")
    #expect(!run.text.asOneLog.contains("began the work"), "\(run.text.asOneLog)")
    #expect(try machine.runs().count == 1, "\(run.text.asOneLog)")
  }
}

/// A gate in the background goes on for hours and starts gates that make their own; its words here are refused before it
/// begins, as this machine's own would.
@Test(arguments: [(["version"], false), (["test-main", "kite"], false), (["systems"], true)])
func aSubcommandThatStartsNothingItselfMakesNoFolder(words: [String], makesOne: Bool) throws {
  try onAMachine(describedGate(describedStep("unit", "true"))) { machine, repository in
    let run = try attempt(
      [try besideTheTests("one-gate")] + words, in: repository,
      environment: .ofThisProcess(adding: machine.environment), stoppingAfter: 60)
    #expect(isThere(machine.ofTheRuns) == makesOne, "\(run.text.asOneLog)")
  }
}

/// The lines of the end tell of it, the last of them once it is gone.
@Test func aSignalEndsTheRunWithItsFolderRemoved() throws {
  let step = describedStep("waits", "mkdir $TMPDIR/left; kill -TERM $PPID; sleep 900")
  try onAMachine(describedGate(step)) { machine, repository in
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(128 + SIGTERM), "\(run.text.asOneLog)")
    let last = String(run.text.asOneLog.split(separator: "\n").last ?? "")
    #expect(last.hasPrefix("gate: ended by SIGTERM, exit status 143, "), "\(last)")
    #expect(last.contains("the run's temporary folder "), "\(last)")
    #expect(last.contains(" Left: nothing it knows of."), "\(last)")
    #expect(run.text.asOneLog.components(separatedBy: "gate: ended by ").count == 2)
    #expect(try machine.runs() == [])
  }
}

@Test func aStepThatLeavesManyFoldersIsToldOfAndPasses() throws {
  let step = describedStep(
    "leaves", "i=0; while [ $i -lt 130 ]; do mkdir $TMPDIR/Kite.$i; i=$((i + 1)); done")
  try onAMachine(describedGate(step, describedStep("tidy", "true"))) { machine, repository in
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(0), "\(run.text.asOneLog)")
    let told = run.text.asOneLog.split(separator: "\n").filter { $0.contains(" entries in ") }
    #expect(told.count == 1, "\(run.text.asOneLog)")
    #expect(
      told.first?.hasPrefix("src: leaves left 130 entries in the run's temporary folder ") == true)
    #expect(told.first?.contains(": 130 of Kite.…: ") == true, "\(told)")
  }
}

/// One that others may write in could be another user's, who would read what the programs of a run write there.
@Test func aFolderOfTheRunsThatOthersMayWriteInIsRefused() throws {
  try onAMachine(describedGate(describedStep("unit", "true"))) { machine, repository in
    try FileManager.default.createDirectory(
      atPath: machine.ofTheRuns, withIntermediateDirectories: false)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o777], ofItemAtPath: machine.ofTheRuns)
    let run = try oneGate("test", "src", in: repository, environment: machine.environment)
    #expect(run.end == .exited(1), "\(run.text.asOneLog)")
    #expect(
      run.text.asOneLog.contains(
        "others may write in that, and so put theirs in its place: chmod go-w "),
      "\(run.text.asOneLog)")
    #expect(!run.text.asOneLog.contains("src: "), "\(run.text.asOneLog)")
  }
}

#if os(Linux)
  /// What the failure names is there after the run and after the next, and nothing beside it is.
  @Test func theFolderThatAFailureNamesStaysPastTheRunsEnd() throws {
    let step = describedStep("hides", #"mkdir $TMPDIR/left; rm "$(readlink /proc/$$/fd/1)""#)
    try onAMachine(describedGate(step)) { machine, repository in
      let run = try oneGate("test", "src", in: repository, environment: machine.environment)
      #expect(run.end == .exited(1), "\(run.text.asOneLog)")
      let told = try #require(
        run.text.asOneLog.firstMatch(of: /The folder (\S+) is not removed/), "\(run.text.asOneLog)")
      let folder = String(told.output.1)
      #expect(folder.hasPrefix("\(try realPath(machine.ofTheRuns))/"), "\(folder)")
      #expect(isThere(folder), "\(run.text.asOneLog)")
      #expect(!isThere("\(folder)/../left"), "\(run.text.asOneLog)")
      let next = try oneGate("systems", in: repository, environment: machine.environment)
      #expect(isThere(folder), "\(next.text.asOneLog)")
      #expect(!next.text.asOneLog.contains("one-gate: "), "\(next.text.asOneLog)")
      try FileManager.default.removeItem(atPath: folder)
      _ = try oneGate("systems", in: repository, environment: machine.environment)
      #expect(try machine.runs() == [])
    }
  }
#endif
