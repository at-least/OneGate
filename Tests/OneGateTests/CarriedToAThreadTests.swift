import Foundation
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGateSteps

/// By threads of the call's own, and by the system's.
@Test(arguments: [true, false])
func aThreadHasWhatTheWorkThatStartedItHas(isOfTheCall: Bool) throws {
  let (time, timer) = (TimeOfAStep(by: { .now }), RunTimer())
  @Sendable func seen(_ item: Int) -> [String] {
    during("the wait \(item)") {
      [
        PlaceOfAThread.current ?? "none", "\(TimeOfAStep.current === time)",
        "\(RunTimer.current === timer)", "\(EndOfASignal.isSaidByACaller)",
      ]
    }
  }
  let all = TimeOfAStep.$current.withValue(time) {
    RunTimer.$current.withValue(timer) {
      EndOfASignal.$isSaidByACaller.withValue(true) {
        during("the check") {
          isOfTheCall
            ? eachOnAThread([1, 2, 3], atMost: 3, seen) : atOnce([1, 2, 3], seen)
        }
      }
    }
  }
  #expect(all == (1...3).map { ["the wait \($0) in the check", "true", "true", "true"] })
}

/// What runs beside the thread that says where the run is says no place of its own, nor do the threads it starts; and once
/// it is over this thread's own say theirs again.
@Test func aThreadBesideTheOneThatSaysThePlaceSaysNone() {
  @Sendable func seen(_ item: Int) -> String {
    during("the wait \(item)") { PlaceOfAThread.current ?? "none" }
  }
  during("the run") {
    let beside = besideTheThreadThatSaysThePlace {
      [seen(0)] + eachOnAThread([1, 2], atMost: 2, seen)
    }
    #expect(beside == ["the run", "the run", "the run"])
    #expect(seen(3) == "the wait 3 in the run")
  }
}

/// Each waits for a lock of its own meanwhile, and has its own wait left out of its time; the one that ends first is told
/// once the other has ended, by its own time.
@Test func theTimesOfChecksSideBySideAreEachTheirOwn() throws {
  try inRepository(["a": "1"]) { repository in
    let start = ContinuousClock.now
    let seconds = Mutex(0)
    let part = Part(
      "app", kinds: [], tools: [], clock: { start + .seconds(seconds.withLock { $0 }) }
    ) { (steps) throws(PartStopped) in
      let hasEnded = DispatchSemaphore(value: 0)
      try steps.checks([
        CheckThatReads(name: "first", recorded: nil, reads: nil) {
          TimeOfAStep.current?.waited(.seconds(2), for: "the kite")
          seconds.withLock { $0 = 5 }
          hasEnded.signal()
        },
        CheckThatReads(name: "second", recorded: nil, reads: nil) {
          hasEnded.wait()
          // the first's thread has nothing left to do but to end its time
          usleep(200_000)
          seconds.withLock { $0 = 60 }
        },
      ])
    }
    var said: [Line] = []
    let timer = RunTimer()
    _ = try RunTimer.$current.withValue(timer) {
      try runParts([part], running: .byHand, files: ["a"], root: repository) { said.append($0) }
    }
    #expect(
      said.contains(.passed("app: first passed (3s, after a wait of 2s for the kite)")), "\(said)")
    #expect(said.contains { "\($0)".contains("app: second passed (") }, "\(said)")
    let times = try #require(timer.times(commit: nil, on: "a kind", passed: true))
    #expect(times.steps.first?.seconds == 3)
    #expect(times.steps.first?.waits == [RunTimes.Wait(what: "the kite", seconds: 2)])
  }
}

/// A step before them, of an earlier part, removed the folder.
@Test func checksSideBySideAreRefusedWhereTheRunsFolderIsGone() throws {
  try inFolder { folder in
    let made = "\(folder)/og-abcdef"
    try FileManager.default.createDirectory(atPath: made, withIntermediateDirectories: false)
    var its = stat()
    #expect(unsafe lstat(made, &its) == 0)
    let folders = FoldersOfARun(
      temporary: FolderOfARun(path: made, identity: IdentityOfAFolder(its)), cache: nil)
    let part = Part("app", kinds: [], tools: []) { (steps) throws(PartStopped) in
      try steps.check("tidies") {
        Issue.record("a check was run in a folder that is gone")
      }
    }
    let beside = Part("app", kinds: [], tools: []) { (steps) throws(PartStopped) in
      try steps.checks(
        ["a", "b"].map { name in
          CheckThatReads(name: name, recorded: nil, reads: nil) { Issue.record("\(name) ran") }
        })
    }
    try FileManager.default.removeItem(atPath: made)
    for one in [part, beside] {
      var said: [String] = []
      let ran = try FolderOfTheRun.$current.withValue(folders) {
        try runParts([one], running: .byHand, files: [], root: folder) { said.append("\($0)") }
      }
      #expect(!ran.ends.isEmpty)
      #expect(said.contains { $0.contains("is gone after what ran before app/") }, "\(said)")
    }
  }
}
