import Foundation
import OneGate
import OneGateFixtures
import Testing

private func end(of waited: consuming Waited) -> End? {
  switch consume waited {
  case .ended(let end): end
  case .running: nil
  }
}

@Test func aProgramThatDoesNotEndWithZeroIsRefused() throws {
  #expect(throws: Refused.self) {
    try run(["false"], output: .ofThisProcess, errors: .ofThisProcess)
  }
  #expect(throws: Refused.self) {
    try run(["no-such-program-of-the-gate"], output: .ofThisProcess, errors: .ofThisProcess)
  }
  #expect(throws: Refused.self) { _ = try answer(["sh", "-c", "echo half; exit 3"]) }
  try run(["true"], output: .ofThisProcess, errors: .ofThisProcess)
  #expect(
    try answer(
      ["sh", "-c", "echo a; echo \"$B\""], environment: .ofThisProcess(adding: ["B": "b"]))
      == "a\nb")
}

@Test func aProgramsEndAndBothItsOutputsAreAnswered() throws {
  let failed = try attempt(["sh", "-c", "echo out; echo err >&2; exit 3"])
  #expect(failed.end == .exited(3))
  #expect(failed.text.asOneLog == "out\nerr")
  #expect(try attempt(["sh", "-c", "kill -9 $$"]).end == .signaled(9))
}

@Test func aProgramStillRunningAfterItsTimeHasNoEnd() throws {
  #expect(
    end(
      of: try Running(["sleep", "600"], output: .ofThisProcess, errors: .ofThisProcess).wait(
        upTo: 0.1)) == nil)
  #expect(
    end(
      of: try Running(["sh", "-c", "exit 4"], output: .ofThisProcess, errors: .ofThisProcess).wait(
        upTo: Double(secondsUntilATestGivesUp))) == .exited(4))
}

/// The gate waits for the program it signalled to end, so its file is written before the gate ends. A program or a wait
/// that the signal did not end goes on for 900 s, past the test's bound on the gate, whose end is then `.stopped`.
private func interrupted(in place: String) throws -> (end: End, text: String, forwarded: Bool) {
  try inRepository(["a": "a"]) { folder in
    let forwarded = "\(folder)/forwarded"
    let (end, text) = try attempt(
      [try besideTheTests("interrupted-gate"), place, forwarded], in: folder,
      stoppingAfter: secondsUntilATestGivesUp)
    return (end, text.asOneLog, FileManager.default.fileExists(atPath: forwarded))
  }
}

@Test func anInterruptedStepLetsItsPartCleanUpBeforeTheGateEnds() throws {
  let (end, text, forwarded) = try interrupted(in: "step")
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
  #expect(!text.contains("after ran"))
  #expect(forwarded)
}

@Test func anInterruptedGateAnswersTheSignalsEndToItsCaller() throws {
  for place in ["step", "check", "between", "defer", "in-process", "check-in-process"] {
    let (end, text, _) = try interrupted(in: place)
    #expect(end == .exited(128 + SIGINT))
    #expect(text.contains("runGate answered \(128 + SIGINT)"), "\(place): \(text)")
    #expect(!text.contains(#"failed("gate:"#), "\(place): \(text)")
  }
}

@Test func aSignalBeforeAWaitBeganEndsTheWaitAndReachesTheProgram() throws {
  let (end, text, forwarded) = try interrupted(in: "before-wait")
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
  #expect(!text.contains("after ran"))
  #expect(forwarded)
}

@Test func aSignalEndsAWaitOfATimeAtOnce() throws {
  let (end, text, forwarded) = try interrupted(in: "wait-up-to")
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
  #expect(!text.contains("wait returned"))
  #expect(forwarded)
}

@Test func anInterruptedGateWaitsForEveryProcessOfTheProgramsGroupBeforeItsCleanup() throws {
  try inRepository(["a": "a"]) { folder in
    let late = "\(folder)/late"
    let (end, text) = try attempt(
      [try besideTheTests("interrupted-gate"), "group", late], in: folder)
    #expect(end == .exited(128 + SIGINT))
    #expect(text.asOneLog.contains("cleaned up"))
    // written half a second after the program ended, and before the gate did
    #expect(FileManager.default.fileExists(atPath: late))
  }
}

@Test func aFolderThatCannotBeRemovedIsRefused() throws {
  var kept = ""
  #expect {
    try inFolder { folder in
      kept = folder
      try FileManager.default.createDirectory(
        atPath: "\(folder)/locked/inside", withIntermediateDirectories: true)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o555], ofItemAtPath: "\(folder)/locked")
    }
  } throws: {
    "\($0)".hasPrefix("\(kept) cannot be removed: ")
  }
  try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: "\(kept)/locked")
  try FileManager.default.removeItem(atPath: kept)
}

/// What a program prints may be a secret.
@Test func aFolderOfACallIsOpenToItsUserAlone() throws {
  try inFolder { folder in
    let rights = try FileManager.default.attributesOfItem(atPath: folder)[.posixPermissions]
    #expect(rights as? Int == 0o700)
  }
}

#if os(Linux)
  /// Two calls at once would write over each other's output in one folder.
  @Test func eachCallHasAFolderOfItsOwnWithNoFileLeftToOpen() throws {
    try inFolder { temporary in
      let (_, text) = try attempt(
        [try besideTheTests("interrupted-gate"), "folders-with-no-file-left"],
        environment: .ofThisProcess(adding: ["TMPDIR": temporary]))
      let made = text.asOneLog.split(separator: "\n")
      #expect(made.count == 2, "\(text.asOneLog)")
      #expect(Set(made).count == 2, "\(text.asOneLog)")
    }
  }

  /// The file is where alone it can still be found, so its folder stays, and how the program ended is told.
  /// The refusal has no end, as a caller that asked for one alone would then say nothing of the folder.
  @Test(arguments: [("exit 3", End.exited(3)), ("kill -KILL $$", .signaled(9))])
  func whatAProgramPrintedAndCannotBeReadIsLeftAndSaid(_ last: String, end: End) throws {
    let refused = try #require(
      throws: Refused.self,
      performing: {
        try attempt(["sh", "-c", #"rm "$(readlink /proc/$$/fd/1)"; \#(last)"#])
      })
    #expect(refused.end == nil)
    let said = "\(refused)"
    #expect(
      said.contains(" ended with \(end), but what it printed cannot be read from "), "\(said)")
    let folder = try #require(
      said.firstMatch(of: /The folder (\S+) is not removed, .*: rm -rf '(\S+)' removes it/),
      "\(said)"
    )
    #expect(folder.output.1 == folder.output.2)
    #expect(try FileManager.default.contentsOfDirectory(atPath: "\(folder.output.1)") == [])
    try FileManager.default.removeItem(atPath: "\(folder.output.1)")
  }

  /// One that threw would be begun again at each look of the background, for its hours.
  @Test func aGateThatHangsIsJudgedByItsBoundWhereTheProcessesCannotBeRead() throws {
    try inFolder { folder in
      let (end, text) = try attempt(
        [try besideTheTests("interrupted-gate"), "ends-a-gate-at-its-bound", folder])
      #expect(end == .exited(0), "\(text.asOneLog)")
      #expect(
        text.asOneLog.contains("the gate ended with \(End.stopped(after: 1))"), "\(text.asOneLog)")
      #expect(text.asOneLog.contains("kite: sleep 900 ended with "), "\(text.asOneLog)")
      #expect(text.asOneLog.contains("in groups of its own may still run, "), "\(text.asOneLog)")
    }
  }
#endif

/// launchd starts a job that names no folder in `/`, and each program a gate asks prints into a folder of its call. On a
/// Mac, whose Foundation may ask the system for the temporary folder and not read TMPDIR, the answer alone may tell.
@Test func aCallFromTheRootFolderHasAFolderAndLeavesNothing() throws {
  try inFolder { temporary in
    let (end, text) = try oneGate(
      "trailers", "HEAD", in: "/", environment: ["TMPDIR": temporary])
    #expect(end == .exited(1), "\(text.asOneLog)")
    #expect(
      text.asOneLog.hasPrefix(
        "one-gate: no git repository holds /: run one-gate trailers in the commits' (git rev-parse ended with exit status "
          + "128: fatal: "), "\(text.asOneLog)")
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: temporary) == [], "\(text.asOneLog)")
  }
}

/// No program starts there, which is what is told, and not that its call has no folder.
@Test func aCallFromAFolderThatIsGoneHasAFolderAndLeavesNothing() throws {
  try inFolder { folder in
    let (gone, temporary) = ("\(folder)/gone", "\(folder)/temporary")
    for made in [gone, temporary] {
      try FileManager.default.createDirectory(atPath: made, withIntermediateDirectories: true)
    }
    let (end, text) = try attempt(
      [
        "sh", "-c", #"rmdir "$1" && exec "$2" trailers HEAD"#, "sh", gone,
        try besideTheTests("one-gate"),
      ], in: gone, environment: .ofThisProcess(adding: ["TMPDIR": temporary]))
    #expect(end == .exited(1), "\(text.asOneLog)")
    #expect(text.asOneLog.hasPrefix("one-gate: cannot start "), "\(text.asOneLog)")
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: temporary) == [], "\(text.asOneLog)")
  }
}

/// Its name is what is wrong here, and the temporary folder is in order.
@Test func aFolderThatCannotBeMadeIsRefusedWithItsWholePath() throws {
  try inFolder { folder in
    let name = String(repeating: "a", count: 250)
    let long = "\(folder)/\(name)"
    try FileManager.default.createDirectory(atPath: long, withIntermediateDirectories: true)
    let (end, text) = try oneGate("trailers", "HEAD", in: long)
    #expect(end == .exited(1), "\(text.asOneLog)")
    #expect(
      text.asOneLog.contains(
        /^one-gate: cannot make the folder \/.*\/gate-a{250}-\d+-XXXXXX, whose XXXXXX mkdtemp fills in: File name too long:/
      ), "\(text.asOneLog)")
  }
}

@Test func aFolderIsNamedForTheRepositoryAndTheProcess() throws {
  let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).lastPathComponent
  try inFolder { folder in
    let name = URL(fileURLWithPath: folder).lastPathComponent
    #expect(name.hasPrefix("gate-\(here)-\(getpid())-"))
  }
}

@Test func aSecondSignalKillsThePartsProgramsAndEndsTheGateAtOnce() throws {
  try inRepository(["a": "a"]) { folder in
    let pid = "\(folder)/pid"
    // the program it waited for ignores SIGINT and sleeps 900 s, and has as many to end by itself: only the clock tells
    // a gate that waits those out before it ends by the signal, so it is stopped before they are over
    let (end, text) = try attempt(
      [try besideTheTests("interrupted-gate"), "twice", pid], in: folder,
      stoppingAfter: secondsUntilATestGivesUp)
    #expect(end == .signaled(SIGINT))
    #expect(!text.asOneLog.contains("cleaned up"))
    let program = try #require(
      pid_t(
        try String(contentsOfFile: pid, encoding: .utf8).trimmingCharacters(
          in: .whitespacesAndNewlines)))
    #expect(try isGone(program))
  }
}

@Test func aProgramGivenNoWordsIsRefused() {
  #expect {
    try run([], output: .ofThisProcess, errors: .ofThisProcess)
  } throws: {
    "\($0)"
      == "no program to start: the words given are empty: give the program's name, or its path, as the first word"
  }
}

@Test func aSignalInAStepsOwnWorkLetsTheCleanupRunItsPrograms() throws {
  let (end, text, _) = try interrupted(in: "in-process")
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
  #expect(!text.contains("after ran"))
}

@Test func aSignalInACheckAfterAPartsLastStepEndsTheGateBeforeTheNextPart() throws {
  let (end, text, _) = try interrupted(in: "check")
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
  #expect(!text.contains("after ran"))
}

@Test func aSignalInAChecksOwnWorkStopsThePartBeforeItsNextCheck() throws {
  let (end, text, _) = try interrupted(in: "check-in-process")
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
  #expect(!text.contains("raises passed"))
  #expect(!text.contains("after ran"))
}

@Test func aProgramRunsInTheFolderNamed() throws {
  try inFolder { folder in
    // Foundation's resolving takes /private off a path on macOS, and pwd -P does not
    guard let resolved = unsafe realpath(folder, nil) else {
      throw Refused("cannot resolve \(folder)")
    }
    defer { unsafe free(resolved) }
    let real = unsafe String(cString: resolved)
    let printed = try answer(["pwd", "-P"], in: folder)
    #expect(printed == real)
  }
}

@Test func aProgramInAFolderThatIsNotThereIsRefusedNamingTheFolder() throws {
  #expect {
    try run(
      ["true"], in: "/no-such-folder-of-the-gate", output: .ofThisProcess, errors: .ofThisProcess)
  } throws: {
    "\($0)"
      == "cannot start true: the folder /no-such-folder-of-the-gate it is to start in is not there or is no folder: "
      + "make it before this start, or name another in in:"
  }
}

@Test func aProgramStartsWithNoSignalBlockedOrIgnored() throws {
  // blocked on this thread alone, which starts the program
  var interrupt = sigset_t()
  var before = sigset_t()
  unsafe sigemptyset(&interrupt)
  unsafe sigaddset(&interrupt, SIGINT)
  unsafe pthread_sigmask(SIG_BLOCK, &interrupt, &before)
  defer { unsafe pthread_sigmask(SIG_SETMASK, &before, nil) }
  #expect(try attempt(["sh", "-c", "kill -INT $$; echo survived"]).end == .signaled(SIGINT))
  // ignored by the whole test process: writing to a closed pipe is a refusal, not an end, in Swift anyway
  signal(SIGPIPE, SIG_IGN)
  #expect(try attempt(["sh", "-c", "kill -PIPE $$; echo survived"]).end == .signaled(SIGPIPE))
}

@Test func aProgramStartsWithNoDescriptorOfThisProcessButItsInputAndOutputs() throws {
  let held = unsafe open("/dev/null", O_RDONLY)
  try #require(held > 2)
  defer { close(held) }
  #expect(
    try Running(
      ["sh", "-c", "test -e /dev/fd/1 && test -e /dev/fd/2"], output: .ofThisProcess,
      errors: .ofThisProcess
    ).wait() == .exited(0))
  #expect(try attempt(["test", "-e", "/dev/fd/\(held)"]).end == .exited(1))
}

@Test func aWaitOfATimeThatEndsWithNoEndGivesBackTheProgramToWaitForAgain() throws {
  try inFolder { folder in
    let asked = "\(folder)/asked"
    let script =
      #"n=0; until [ -e "$1" ]; do n=$((n + 1)); [ $n -lt 6000 ] || exit 3; sleep 0.05; done"#
    switch try Running(
      ["sh", "-c", script, "sh", asked], output: .ofThisProcess, errors: .ofThisProcess
    ).wait(upTo: 0.1) {
    case .ended(let end):
      Issue.record(
        "sh, which waits for the file \(asked), ended within wait(upTo: 0.1) with \(end): wanted it still running"
      )
    case .running(let waiting):
      try Data().write(to: URL(fileURLWithPath: asked))
      #expect(end(of: try waiting.wait(upTo: Double(secondsUntilATestGivesUp))) == .exited(0))
    }
  }
}

@Test func aProgramGivenUpUnwaitedFreesItsPlace() throws {
  // each still runs when it is given up
  for _ in 0..<300 {
    _ = try Running(["sleep", "0.2"], output: .ofThisProcess, errors: .ofThisProcess).wait(upTo: 0)
  }
  try run(["true"], output: .ofThisProcess, errors: .ofThisProcess)
}

@Test func aProgramGivenUpIsEndedWithEveryProcessOfItsGroup() throws {
  try inFolder { folder in
    let pids = "\(folder)/pids"
    do {
      let running = try Running(
        [
          "sh", "-c", #"sleep 900 & echo "$$ $!" > "$1.part"; mv "$1.part" "$1"; wait"#, "sh", pids,
        ], output: .ofThisProcess, errors: .ofThisProcess)
      while !FileManager.default.fileExists(atPath: pids) { usleep(10_000) }
      _ = consume running
    }
    for pid in try String(contentsOfFile: pids, encoding: .utf8).split(separator: " ") {
      let number = try #require(pid_t(pid.trimmingCharacters(in: .whitespacesAndNewlines)))
      let signalled = kill(number, 0)
      let error = errno
      #expect(signalled == -1)
      #expect(error == ESRCH)
    }
  }
}

/// `swift test` starts the process that holds the tests in a group of its own, which no signal to the gate's reaches.
@Test func aProgramGivenUpIsEndedWithWhatItStartedInAnotherGroup() throws {
  try inFolder { folder in
    let pidFile = "\(folder)/pid"
    do {
      // its output goes nowhere, so that one left running holds no pipe of the tests open
      let child =
        #"setpgrp(0, 0); open(F, ">$ARGV[0].part"); print F $$; close F; "#
        + #"rename("$ARGV[0].part", $ARGV[0]); exec("sleep", "900")"#
      let running = try Running(
        ["sh", "-c", #"perl -e "$1" "$2" & wait"#, "sh", child, pidFile],
        output: .file("/dev/null"),
        errors: .file("/dev/null"))
      while !FileManager.default.fileExists(atPath: pidFile) { usleep(10_000) }
      _ = consume running
    }
    let child = try #require(pid_t(String(contentsOfFile: pidFile, encoding: .utf8)))
    defer { kill(child, SIGKILL) }
    #expect(try isGone(child))
  }
}

@Test func aProgramIsFoundOnThePathItIsGiven() throws {
  try inFolder { folder in
    // written by another process: a file this one wrote can be held open by a program another test starts, and is
    // then busy to run
    try run(
      [
        "sh", "-c", #"printf '#!/bin/sh\necho found\n' > "$1"; chmod +x "$1""#, "sh",
        "\(folder)/only-here",
      ], output: .ofThisProcess, errors: .ofThisProcess)
    let path = "\(folder):\(ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")"
    let printed = try answer(["only-here"], environment: .ofThisProcess(adding: ["PATH": path]))
    #expect(printed == "found")
    #expect {
      try run(
        ["only-here"], environment: .ofThisProcess(adding: ["PATH": "/usr/bin:/bin"]),
        output: .ofThisProcess, errors: .ofThisProcess)
    } throws: {
      "\($0)".hasPrefix(
        "cannot start only-here: no folder of the PATH holds only-here (/usr/bin:/bin): ")
    }
    #expect(
      try answer(
        ["only-here"], in: folder, environment: .ofThisProcess(adding: ["PATH": ".:/usr/bin:/bin"]))
        == "found")
  }
}

/// A program that gave no answer is no refusal of its: a look at a repository that takes one for the other passes over what
/// it could not read.
@Test func aQuestionIsAnsweredWithNothingWhereTheProgramRefusesItAloneAndThrowsWhereItGaveNoAnswer()
  throws
{
  try inFolder { folder in
    let answered = try answerWhereItPasses(["echo", "yes"], in: folder)
    #expect(answered == "yes")
    let refused = try answerWhereItPasses(["false"], in: folder)
    #expect(refused == nil)
    #expect(throws: Refused.self) { try answerWhereItPasses(["no-such-program"], in: folder) }
    #expect(throws: Refused.self) {
      try answerWhereItPasses(["sh", "-c", "kill -KILL $$"], in: folder)
    }
  }
}

@Test func aProgramPathNotFromTheRootIsReadInTheFolderItStartsIn() throws {
  try inFolder { folder in
    try run(
      [
        "sh", "-c",
        #"mkdir -p "$1/sub/bin"; printf '#!/bin/sh\necho here\n' > "$1/sub/bin/tool"; chmod +x "$1/sub/bin/tool""#,
        "sh", folder,
      ], output: .ofThisProcess, errors: .ofThisProcess)
    #expect(try answer(["./bin/tool"], in: "\(folder)/sub") == "here")
    #expect(try answer(["bin/tool"], in: "\(folder)/sub") == "here")
    #expect {
      try run(["./bin/none"], in: "\(folder)/sub", output: .ofThisProcess, errors: .ofThisProcess)
    } throws: {
      "\($0)"
        == "cannot start ./bin/none: \(folder)/sub/./bin/none, ./bin/none read in the folder it starts in, is no "
        + "file that runs: give its path from that folder, or from the root"
    }
  }
}

@Test func aProgramIsFoundOnThePathGivenOrThisProcesses() throws {
  try inFolder { folder in
    try run(
      [
        "sh", "-c", #"printf '#!/bin/sh\n' > "$1"; chmod +x "$1""#, "sh", "\(folder)/only-here",
      ], output: .ofThisProcess, errors: .ofThisProcess)
    #expect(try programOnPath("only-here", path: "/usr/bin:\(folder)") == "\(folder)/only-here")
    #expect {
      try programOnPath("only-here", path: "/usr/bin:/bin")
    } throws: {
      // the way to have it is another in the container of a whole run
      "\($0)".hasPrefix("no folder of the PATH holds only-here (/usr/bin:/bin): ")
    }
    let found = try answer(
      [try besideTheTests("interrupted-gate"), "finds", "only-here"],
      environment: .ofThisProcess(adding: ["PATH": "/usr/bin:/bin:\(folder)"]))
    #expect(found == "\(folder)/only-here")
  }
}

@Test func aFolderOfTheProgramsNameOnThePathIsPassedOver() throws {
  try inFolder { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/first/true", withIntermediateDirectories: true)
    let path = "\(folder)/first:\(ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")"
    try run(
      ["true"], environment: .ofThisProcess(adding: ["PATH": path]), output: .ofThisProcess,
      errors: .ofThisProcess)
  }
}

@Test func aProgramReadsTheFileGivenAsItsInput() throws {
  try inFolder { folder in
    let input = "\(folder)/input"
    let output = "\(folder)/output"
    try Data("given\n".utf8).write(to: URL(fileURLWithPath: input))
    // bounded: a program that read this process's input instead could wait on it
    let ended = end(
      of: try Running(["cat"], input: input, output: .file(output), errors: .ofThisProcess).wait(
        upTo: Double(secondsUntilATestGivesUp)))
    #expect(ended == .exited(0))
    #expect(try String(contentsOfFile: output, encoding: .utf8) == "given\n")
  }
}

@Test func aRefusalNamesAProgramsFirstTwelveWordsAndCountsTheRest() {
  let words = ["sh", "-c", "exit 1"] + (1...11).map(String.init)
  let refused = #expect(throws: Refused.self) {
    try run(words, output: .ofThisProcess, errors: .ofThisProcess)
  }
  #expect(
    refused?.description
      == "sh -c exit 1 1 2 3 4 5 6 7 8 9 and 2 more words ended with exit status 1")
}

@Test func theLocksSwiftPMLeftForAFolderAreRemovedWithIt() throws {
  var made = ""
  try inFolder { folder in
    made = folder
    try FileManager.default.createDirectory(
      atPath: "\(folder)/Sources/L", withIntermediateDirectories: true)
    try Data(
      "// swift-tools-version: 6.2\nimport PackageDescription\nlet package = Package(name: \"L\", targets: [.target(name: \"L\")])\n"
        .utf8
    ).write(to: URL(fileURLWithPath: "\(folder)/Package.swift"))
    try Data("let l = 1\n".utf8).write(to: URL(fileURLWithPath: "\(folder)/Sources/L/L.swift"))
    try run(
      ["swift", "build", "--quiet", "--scratch-path", "\(folder)/linux/.build"], in: folder,
      output: .ofThisProcess, errors: .ofThisProcess)
    #expect(!locksOf(folder).isEmpty)
  }
  #expect(locksOf(made) == [])
}

/// The lock files in the temporary folder whose name holds `folder`'s.
private func locksOf(_ folder: String) -> [String] {
  let name = URL(fileURLWithPath: folder).lastPathComponent
  return
    ((try? FileManager.default.contentsOfDirectory(
      atPath: FileManager.default.temporaryDirectory.path)) ?? []).filter {
      $0.contains(name) && $0.hasSuffix(".lock")
    }
}

@Test func aFolderIsRemovedWhenItsWorkThrows() {
  var used = ""
  let refused = #expect(throws: Refused.self) {
    try inFolder { folder in
      used = folder
      try Data().write(to: URL(fileURLWithPath: "\(folder)/file"))
      throw Refused("broke")
    }
  }
  #expect(refused?.description == "broke")
  #expect(!FileManager.default.fileExists(atPath: used))
}

@Test func aFileOfTheProgramsNameThatCannotRunIsPassedOver() throws {
  try inFolder { folder in
    try run(
      ["sh", "-c", #"mkdir "$1"; echo 'exit 3' > "$1/true""#, "sh", "\(folder)/first"],
      output: .ofThisProcess, errors: .ofThisProcess)
    let path = "\(folder)/first:\(ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")"
    try run(
      ["true"], environment: .ofThisProcess(adding: ["PATH": path]), output: .ofThisProcess,
      errors: .ofThisProcess)
  }
}

@Test func aProgramGivenUpIsEndedAtOnce() throws {
  let began = ContinuousClock.now
  _ = try Running(
    ["sleep", "900"], in: "/", environment: .ofThisProcess(), output: .ofThisProcess,
    errors: .ofThisProcess, endingWithin: 900
  ).wait(upTo: 0.1)
  // it is gone either way, so only the clock tells that neither its own end nor its seconds to end by itself, 900 s
  // each, were waited for
  #expect(ContinuousClock.now - began < .seconds(secondsUntilATestGivesUp))
}

@Test func aProgramGivenUpThatIgnoresTheSignalIsKilledWithItsGroup() throws {
  try inFolder { folder in
    let pid = "\(folder)/pid"
    do {
      // its output goes nowhere, so that one left running holds no pipe of the tests open
      let script = #"""
        trap '' TERM; echo $$ > "$1.part"; mv "$1.part" "$1"
        i=0; while [ $i -lt 900 ]; do sleep 1; i=$((i + 1)); done
        """#
      let running = try Running(
        ["sh", "-c", script, "sh", pid], output: .file("/dev/null"), errors: .file("/dev/null"))
      while !FileManager.default.fileExists(atPath: pid) { usleep(10_000) }
      _ = consume running
    }
    let program = try #require(
      pid_t(
        try String(contentsOfFile: pid, encoding: .utf8).trimmingCharacters(
          in: .whitespacesAndNewlines)))
    #expect(try isGone(program))
  }
}

/// One killed and not yet waited for is a zombie: none that runs.
private func isRunning(_ pid: pid_t) throws -> Bool {
  let state = try attempt(["ps", "-o", "stat=", "-p", "\(pid)"]).text.asOneLog
  return !state.isEmpty && !state.hasPrefix("Z")
}

/// Whether a program that was killed is gone: a busy system may take its time to end it. One that nobody killed runs for
/// longer than this asks.
private func isGone(_ pid: pid_t) throws -> Bool {
  let limit = ContinuousClock.now + .seconds(secondsUntilATestGivesUp)
  while ContinuousClock.now < limit {
    if try !isRunning(pid) { return true }
    usleep(10_000)
  }
  return false
}

@Test func whatTheGatePrintedComesBeforeWhatItsProgramsPrint() throws {
  let (_, text, _) = try interrupted(in: "check")
  let lines = withoutTheMachine(text).split(separator: "\n").filter {
    $0.contains("first passed") || $0.contains("cleaned up")
  }
  #expect(lines == [#"passed("held: first passed (0s)")"#, "cleaned up"])
}

@Test func aCheckOrAStepBegunAfterASignalDoesNotRun() throws {
  for place in ["between", "between-step"] {
    let (end, text, _) = try interrupted(in: place)
    #expect(end == .exited(128 + SIGINT))
    #expect(text.contains("cleaned up"))
    #expect(!text.contains("after ran"))
  }
}

@Test func aSignalInAPartsDeferEndsTheGateBeforeTheNextPart() throws {
  let (end, text, _) = try interrupted(in: "defer")
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
  #expect(!text.contains("after ran"))
}

@Test func anInterruptedPartsFolderIsRemoved() throws {
  let (end, text, _) = try interrupted(in: "folder")
  #expect(end == .exited(128 + SIGINT))
  let line = try #require(text.split(separator: "\n").first { $0.hasPrefix("folder ") })
  let folder = String(line.dropFirst("folder ".count))
  #expect(folder.contains("-held-"))
  #expect(!FileManager.default.fileExists(atPath: folder))
}

@Test func anInterruptedPartsFolderThatCannotBeRemovedIsSaid() throws {
  let (end, text, _) = try interrupted(in: "folder-locked")
  #expect(end == .exited(128 + SIGINT))
  let line = try #require(text.split(separator: "\n").first { $0.hasPrefix("folder ") })
  let folder = String(line.dropFirst("folder ".count))
  defer {
    try? FileManager.default.setAttributes(
      [.posixPermissions: 0o755], ofItemAtPath: "\(folder)/locked")
    try? FileManager.default.removeItem(atPath: folder)
  }
  #expect(text.contains(#"failed("held: \#(folder) cannot be removed: "#), "\(text)")
}

/// The library starts no program named without its path where there is no PATH, so one-gate sets one for all it starts.
@Test func oneGateStartedWithNoPathFindsTheSystemsPrograms() throws {
  try inRepository(["a": "a"]) { folder in
    let (end, text) = try attempt(
      ["env", "-u", "PATH", "\(try folderOfOneGate())/one-gate", "trailers", "HEAD"], in: folder)
    #expect(end == .exited(1), "\(text.asOneLog)")
    #expect(text.asOneLog.contains("Gate:"), "\(text.asOneLog)")
    #expect(!text.asOneLog.contains("PATH"), "\(text.asOneLog)")
  }
}

func recordsOfPasses(in folder: String) throws -> [String] {
  let records = try gitAnswer(
    ["rev-parse", "--path-format=absolute", "--git-path", "gate-records"], in: folder)
  return (try? FileManager.default.contentsOfDirectory(atPath: records)) ?? []
}

@Test func aGateRunByAGitHookGatesTheRepositoryItRunsIn() throws {
  try inRepository(["b": "b"]) { other in
    try inRepository(["a": "a"]) { folder in
      // a hook runs with GIT_DIR naming the repository that runs it
      let (end, text) = try attempt(
        [try besideTheTests("interrupted-gate"), "passes"], in: folder,
        environment: .ofThisProcess(adding: [
          "GIT_DIR": "\(other)/.git", "GIT_INDEX_FILE": "\(other)/.git/index",
        ]))
      #expect(end == .exited(0), "\(text.asOneLog)")
      // a pass is of the program that gave it, so it is looked for by its file: one of the tree, and none of the other's
      #expect(try recordsOfPasses(in: folder).count == 1)
      #expect(try recordsOfPasses(in: other) == [])
    }
  }
}

@Test func aWaitBegunAfterASignalEndsThoughTheProgramIgnoresIt() throws {
  let (end, text, _) = try interrupted(in: "before-wait-ignored")
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
  #expect(!text.contains("after ran"))
  // the program sleeps 900 s with SIGINT ignored and says its own end: it was killed, as in a wait under way
  #expect(!text.contains("ended by itself"), "\(text)")
}

@Test func aWaitOfNoTimeAnswersTheEndOfAProgramThatEnded() throws {
  try inFolder { folder in
    let pid = "\(folder)/pid"
    let script = #"echo $$ > "$1.part"; mv "$1.part" "$1"; exit 4"#
    let ended = try Running(
      ["sh", "-c", script, "sh", pid], output: .ofThisProcess, errors: .ofThisProcess)
    while !FileManager.default.fileExists(atPath: pid) { usleep(10_000) }
    let program = try #require(
      pid_t(
        try String(contentsOfFile: pid, encoding: .utf8).trimmingCharacters(
          in: .whitespacesAndNewlines)))
    while try isRunning(program) { usleep(10_000) }
    #expect(end(of: try ended.wait(upTo: 0)) == .exited(4))
  }
}

/// What an earlier run left in a log of a fixed name was read as the later one's.
@Test func anOutputFileHoldsWhatTheLastProgramPrintedAlone() throws {
  try inFolder { folder in
    let log = "\(folder)/log"
    for word in ["first run", "last"] {
      let script = "echo \(word); echo its error >&2"
      let end = try Running(["sh", "-c", script], output: .file(log), errors: .file(log)).wait()
      #expect(end == .exited(0))
    }
    #expect(try String(contentsOfFile: log, encoding: .utf8) == "last\nits error\n")
  }
}

@Test func anOutputFileThatCannotBeOpenedIsNamed() throws {
  #expect {
    _ = try Running(
      ["true"], output: .file("/no-such-folder-of-the-gate/output"), errors: .ofThisProcess)
  } throws: {
    "\($0)".hasPrefix("cannot start true or open /no-such-folder-of-the-gate/output: ")
  }
}

@Test func aProgramPastItsBoundIsStoppedWithItsGroupAndWhatItPrintedIsKept() throws {
  try inFolder { folder in
    let pids = "\(folder)/pids"
    let script = #"sleep 900 & echo "$$ $!" > "$1"; echo before; wait; echo "ended by itself""#
    let (end, text) = try attempt(["sh", "-c", script, "sh", pids], stoppingAfter: 20)
    #expect(end == .stopped(after: 20))
    #expect(text.asOneLog == "before")
    for pid in try String(contentsOfFile: pids, encoding: .utf8).split(separator: " ") {
      let number = try #require(pid_t(pid.trimmingCharacters(in: .whitespacesAndNewlines)))
      let signalled = kill(number, 0)
      let error = errno
      #expect(signalled == -1)
      #expect(error == ESRCH)
    }
  }
  let refused = #expect(throws: Refused.self) {
    try run(["sleep", "900"], output: .ofThisProcess, errors: .ofThisProcess, stoppingAfter: 1)
  }
  #expect(
    refused?.description
      == "sleep 900 ended with its stop past its bound of 1 s, with its group: end what it waited for (a test that "
      + "hangs, a lock another process holds), or give it longer")
}

@Test func anAnswerKeepsTheErrorsApartAndARefusalSaysThemBeforeTheEnd() throws {
  #expect(try answer(["sh", "-c", "echo '{}'; echo warning >&2"]) == "{}")
  let refused = #expect(throws: Refused.self) {
    try answer(["sh", "-c", "echo out; echo 'error: no manifest' >&2; exit 3"])
  }
  #expect(
    refused?.description
      == "error: no manifest\nsh -c echo out; echo 'error: no manifest' >&2; exit 3 ended with exit status 3"
  )
}

@Test func eachWayOfRunningAProgramStopsItPastTheBoundGiven() throws {
  let stopped = End.stopped(after: 1)
  #expect(
    try Running(["sleep", "900"], output: .ofThisProcess, errors: .ofThisProcess).wait(
      stoppingAfter: 1) == stopped)
  #expect(throws: Refused.self) { _ = try answer(["sleep", "900"], stoppingAfter: 1) }
  let refused = #expect(throws: Refused.self) {
    try passing(["sleep", "900"], stoppingAfter: 1, fix: "mend it")
  }
  #expect(refused?.description == "sleep 900 ended with \(stopped): mend it")
}
