import Foundation
import Testing

@testable import GateRun

private let broken = Part("two", holds: "two") { steps in
  try steps.step("unit") { throw Refused("unit broke") }
  try steps.step("slow") {}
  try steps.step("fuzz") { throw Refused("fuzz broke") }
}
private let one = Part("one", holds: "one") { try $0.step("unit") { throw Refused("broke") } }
private let check = Part("check", holds: "check") { steps in
  try steps.step("early") { throw Refused("broke") }
  throw Refused("the layout is another")
}
private let clean = Part("clean", holds: "its tests") { try $0.step("unit") {} }

private func gate(_ parts: [Part]) -> (status: Int32, said: [Line]) {
  var said: [Line] = []
  let status = runGate(parts) { said.append($0) }
  return (status, said)
}

@Test func everyFailingStepOfEveryPartIsNamedInOneRun() {
  let (status, said) = gate([broken, one, clean])
  #expect(status == 1)
  #expect(
    said == [
      .failed("two: unit failed after 0s: unit broke"), .passed("two: slow passed (0s)"),
      .failed("two: fuzz failed after 0s: fuzz broke"), .failed("one: unit failed after 0s: broke"),
      .passed("clean: unit passed (0s)"), .passed("clean: its tests clean"),
      .failed("gate: failed at two/unit two/fuzz one/unit"),
    ])
}

@Test func aFailingCheckEndsTheGateWhereItIs() {
  let (status, said) = gate([one, check, clean])
  #expect(status == 1)
  #expect(said.last == .failed("gate: stopped at a check of check; failed at one/unit check/early"))
  #expect(said.contains(.failed("check: the layout is another")))
  #expect(!said.contains(.passed("clean: its tests clean")))
}

@Test func aGateOfCleanPartsPasses() {
  let (status, said) = gate([clean])
  #expect(status == 0)
  #expect(
    said == [
      .passed("clean: unit passed (0s)"), .passed("clean: its tests clean"),
      .passed("gate: every part passed: clean"),
    ])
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
  #expect(try Running(["sleep", "1"]).wait(upTo: 0.1) == nil)
  #expect(try Running(["sh", "-c", "exit 4"]).wait(upTo: 10) == .exited(4))
}

@Test func aWaitTheSystemRefusesIsNoEnd() {
  // this process's own pid is no child of it
  #expect(throws: Refused.self) { try Running.ended(getpid(), options: 0) }
}

@Test func anInterruptedStepLetsItsPartCleanUpBeforeTheGateEnds() throws {
  try inFolder { folder in
    let forwarded = "\(folder)/forwarded"
    let (end, text) = try attempt([try besideTheTests("interrupted-gate"), "step", forwarded])
    #expect(end == .exited(128 + SIGINT))
    #expect(text.contains("cleaned up"))
    #expect(!text.contains("after ran"))
    // the step's program got the signal too: it writes the file as it ends, after the gate is gone
    let limit = ContinuousClock.now + .seconds(10)
    while !FileManager.default.fileExists(atPath: forwarded), ContinuousClock.now < limit {
      usleep(20_000)
    }
    #expect(FileManager.default.fileExists(atPath: forwarded))
  }
}

@Test func aSignalAfterAPartsLastStepEndsTheGateBeforeTheNextPart() throws {
  let (end, text) = try attempt([try besideTheTests("interrupted-gate"), "check"])
  #expect(end == .exited(128 + SIGINT))
  #expect(text.contains("cleaned up"))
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
    "\($0)".hasPrefix("cannot start true in /no-such-folder-of-the-gate: ")
  }
}

@Test func aRunningProgramCanBeSignalled() throws {
  let sleeping = try Running(["sleep", "10"])
  try sleeping.signal(SIGTERM)
  #expect(try sleeping.wait(upTo: 10) == .signaled(SIGTERM))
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
