import Foundation
import Testing

@testable import OneGate

private let broken = Part("two") { (steps) throws(PartStopped) in
  try steps.step("unit") { throw Refused("unit broke") }
  try steps.step("slow") {}
  try steps.step("fuzz") { throw Refused("fuzz broke") }
}
private let one = Part("one") { (steps) throws(PartStopped) in
  try steps.step("unit") { throw Refused("broke") }
}
private let check = Part("check") { (steps) throws(PartStopped) in
  try steps.step("early") { throw Refused("broke") }
  try steps.check("layout") { throw Refused("the layout is another") }
}
private let clean = Part("clean") { (steps) throws(PartStopped) in
  try steps.step("unit") {}
}

/// The end a wait of a time answered, or nil when the program still ran: it is then given up.
private func end(of waited: consuming Waited) -> End? {
  switch consume waited {
  case .ended(let end): end
  case .running: nil
  }
}

/// Every step of `parts`, run on no repository: why the run failed, and what it said.
private func gate(_ parts: [Part]) -> (ends: [String], said: [Line]) {
  var said: [Line] = []
  let ran = runParts(parts, changed: nil, files: []) { said.append($0) }
  return (ran.ends, said)
}

@Test func everyFailingStepOfEveryPartIsNamedInOneRun() {
  let (ends, said) = gate([broken, one, clean])
  #expect(ends == ["failed at two/unit two/fuzz one/unit"])
  #expect(
    said == [
      .failed("two: unit failed after 0s: unit broke"), .passed("two: slow passed (0s)"),
      .failed("two: fuzz failed after 0s: fuzz broke"), .failed("one: unit failed after 0s: broke"),
      .passed("clean: unit passed (0s)"), .passed("clean: passed unit"),
    ])
}

@Test func aFailingCheckEndsTheGateWhereItIs() {
  let (ends, said) = gate([one, check, clean])
  #expect(ends == ["stopped at check/layout", "failed at one/unit check/early"])
  #expect(said.contains(.failed("check: layout failed after 0s: the layout is another")))
  #expect(!said.contains(.passed("clean: passed unit")))
}

@Test func aGateOfCleanPartsPasses() {
  let (ends, said) = gate([clean])
  #expect(ends.isEmpty)
  #expect(said == [.passed("clean: unit passed (0s)"), .passed("clean: passed unit")])
}

@Test func aProgramThatDoesNotEndWithZeroIsRefused() throws {
  #expect(throws: Refused.self) { try run(["false"]) }
  #expect(throws: Refused.self) { try run(["no-such-program-of-the-gate"]) }
  #expect(throws: Refused.self) { _ = try answer(["sh", "-c", "echo half; exit 3"]) }
  try run(["true"])
  #expect(try answer(["sh", "-c", "echo a; echo \"$B\""], environment: ["B": "b"]) == "a\nb")
}

@Test func aProgramsEndAndBothItsOutputsAreAnswered() throws {
  let failed = try attempt(["sh", "-c", "echo out; echo err >&2; exit 3"])
  #expect(failed.end == .exited(3))
  #expect(failed.text == "out\nerr")
  #expect(try attempt(["sh", "-c", "kill -9 $$"]).end == .signaled(9))
}

@Test func aProgramStillRunningAfterItsTimeHasNoEnd() throws {
  #expect(end(of: try Running(["sleep", "1"]).wait(upTo: 0.1)) == nil)
  #expect(end(of: try Running(["sh", "-c", "exit 4"]).wait(upTo: 10)) == .exited(4))
}

@Test func aWaitTheSystemRefusesIsNoEnd() {
  // this process's own pid is no child of it
  #expect(throws: Refused.self) { try Running.ended(getpid(), options: 0) }
}

/// The interrupted gate's output, after it ended in `place`, and whether the program it waited for got the signal: the
/// gate waits for that program to end, so its file is written before the gate ends.
private func interrupted(in place: String) throws -> (end: End, text: String, forwarded: Bool) {
  try inRepository(["a": "a"]) { folder in
    let forwarded = "\(folder)/forwarded"
    let (end, text) = try attempt(
      [try besideTheTests("interrupted-gate"), place, forwarded], in: folder)
    return (end, text, FileManager.default.fileExists(atPath: forwarded))
  }
}

@Test func anInterruptedStepLetsItsPartCleanUpBeforeTheGateEnds() throws {
  let (end, text, forwarded) = try interrupted(in: "step")
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
  #expect(!text.contains("after ran"))
  #expect(forwarded)
}

@Test func aSignalBeforeAWaitBeganEndsTheWaitAndReachesTheProgram() throws {
  let (end, text, forwarded) = try interrupted(in: "before-wait")
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
  #expect(!text.contains("after ran"))
  #expect(forwarded)
}

@Test func aSignalEndsAWaitOfATimeAtOnce() throws {
  let began = ContinuousClock.now
  let (end, text, forwarded) = try interrupted(in: "wait-up-to")
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
  #expect(!text.contains("wait returned"))
  #expect(forwarded)
  // the program ends on the signal, well before the wait's 10 seconds
  #expect(ContinuousClock.now - began < .seconds(5))
}

@Test func anInterruptedGateWaitsForEveryProcessOfTheProgramsGroupBeforeItsCleanup() throws {
  try inRepository(["a": "a"]) { folder in
    let late = "\(folder)/late"
    let (end, text) = try attempt(
      [try besideTheTests("interrupted-gate"), "group", late], in: folder)
    #expect(end == .exited(128 + SIGINT))
    #expect(text.contains("cleaned up"))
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
    let began = ContinuousClock.now
    let (end, text) = try attempt(
      [try besideTheTests("interrupted-gate"), "twice", pid], in: folder)
    #expect(end == .signaled(SIGINT))
    #expect(!text.contains("cleaned up"))
    // the program it waited for ignores SIGINT and sleeps 10 seconds, and the gate's wait for its group is as long
    #expect(ContinuousClock.now - began < .seconds(5))
    let program = try #require(
      pid_t(
        try String(contentsOfFile: pid, encoding: .utf8).trimmingCharacters(
          in: .whitespacesAndNewlines)))
    #expect(kill(program, 0) == -1 && errno == ESRCH)
  }
}

@Test func aProgramGivenNoWordsIsRefused() {
  #expect {
    try run([])
  } throws: {
    "\($0)" == "no program to start: the words given are empty"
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
    try run(["true"], in: "/no-such-folder-of-the-gate")
  } throws: {
    "\($0)"
      == "cannot start true: the folder /no-such-folder-of-the-gate it is to start in is not there or is no folder"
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

/// The path of `program`, built beside these tests: in the folder of their bundle, or one that holds it.
private func besideTheTests(_ program: String) throws -> String {
  var folder = Bundle(for: Marker.self).bundleURL
  while folder.path != "/" {
    let path = folder.appending(path: program).path
    if FileManager.default.isExecutableFile(atPath: path) { return path }
    folder.deleteLastPathComponent()
  }
  throw Refused("\(program) is in no folder that holds the tests: swift test builds it")
}

/// A class of this test image, by which Foundation finds its bundle.
private final class Marker {}

@Test func aWaitOfATimeThatEndsWithNoEndGivesBackTheProgramToWaitForAgain() throws {
  switch try Running(["sleep", "0.5"]).wait(upTo: 0.1) {
  case .ended(let end):
    Issue.record("sleep 0.5 ended within 0.1 s: \(end)")
  case .running(let sleeping):
    #expect(end(of: try sleeping.wait(upTo: 10)) == .exited(0))
  }
}

@Test func aProgramGivenUpUnwaitedFreesItsPlace() throws {
  // each still runs when it is given up
  for _ in 0..<300 {
    _ = try Running(["sleep", "0.2"]).wait(upTo: 0)
  }
  try run(["true"])
}

@Test func aProgramGivenUpIsEndedWithEveryProcessOfItsGroup() throws {
  try inFolder { folder in
    let pids = "\(folder)/pids"
    do {
      let running = try Running([
        "sh", "-c", #"sleep 10 & echo "$$ $!" > "$1.part"; mv "$1.part" "$1"; wait"#, "sh", pids,
      ])
      while !FileManager.default.fileExists(atPath: pids) { usleep(10_000) }
      _ = consume running
    }
    // given up, the program and its own are gone before the next line runs
    for pid in try String(contentsOfFile: pids, encoding: .utf8).split(separator: " ") {
      let number = try #require(pid_t(pid.trimmingCharacters(in: .whitespacesAndNewlines)))
      #expect(kill(number, 0) == -1 && errno == ESRCH)
    }
  }
}

@Test func aProgramIsFoundOnThePathItIsGiven() throws {
  try inFolder { folder in
    // written by another process: a file this one wrote can be held open by a program another test starts, and is
    // then busy to run
    try run([
      "sh", "-c", #"printf '#!/bin/sh\necho found\n' > "$1"; chmod +x "$1""#, "sh",
      "\(folder)/only-here",
    ])
    let path = "\(folder):\(ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")"
    let printed = try answer(["only-here"], environment: ["PATH": path])
    #expect(printed == "found")
    #expect {
      try run(["only-here"])
    } throws: {
      "\($0)".hasPrefix("cannot start only-here: no folder of its PATH holds it")
    }
    // a folder of PATH not from the root is read in the folder the program starts in
    #expect(
      try answer(["only-here"], in: folder, environment: ["PATH": ".:/usr/bin:/bin"]) == "found")
  }
}

@Test func aFolderOfTheProgramsNameOnThePathIsPassedOver() throws {
  try inFolder { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/first/true", withIntermediateDirectories: true)
    let path = "\(folder)/first:\(ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")"
    try run(["true"], environment: ["PATH": path])
  }
}

@Test func aCheckSaysItsSecondsAndAFailingOneEndsTheGate() {
  let checked = Part("p") { (steps) throws(PartStopped) in
    try steps.check("layout") {}
    try steps.check("build") { throw Refused("broke") }
    try steps.step("unit") {}
  }
  let (ends, said) = gate([checked, clean])
  #expect(ends == ["stopped at p/build"])
  #expect(said == [.passed("p: layout passed (0s)"), .failed("p: build failed after 0s: broke")])
}

@Test func aCheckAnswersWhatItMadeAndAStepWhatItMadeOrNil() {
  let made = Part("p") { (steps) throws(PartStopped) in
    let products = try steps.check("build") { "products" }
    let tested = try steps.step("unit") { "\(products) tested" }
    let failed = try steps.step("fuzz") { () throws -> String in throw Refused("broke") }
    try steps.check("report") {
      if tested != "products tested" || failed != nil {
        throw Refused("made \(String(describing: tested))")
      }
    }
  }
  #expect(gate([made]).said.contains(.passed("p: report passed (0s)")))
}

@Test func aPartsLastLineNamesItsChecksAndStepsThatPassedAndThoseSkipped() {
  let part = Part("p") { (steps) throws(PartStopped) in
    try steps.check("build") {}
    try steps.step("unit", reads: ["a"]) {}
    let skipped = try steps.step("fuzz", reads: ["b"]) { "fuzzed" }
    try steps.check("report") {
      if skipped != nil { throw Refused("a skipped step made \(skipped ?? "")") }
    }
  }
  var said: [Line] = []
  let ran = runParts([part, Part("empty") { _ in }], changed: ["a/x"], files: ["a/x", "b/x"]) {
    said.append($0)
  }
  #expect(ran.ends.isEmpty)
  #expect(ran.skipped == ["p/fuzz"])
  #expect(said.contains(.passed("p: passed build unit report; skipped fuzz")))
  #expect(said.last == .passed("empty: passed, with no check or test step"))
}
