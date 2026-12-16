import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private func run(
  _ seconds: Int64, at began: Double, passed: Bool = true, commit: String? = nil,
  tests: [RunTimes.Test] = []
) -> RunTimes {
  RunTimes(
    began: Date(timeIntervalSince1970: began), commit: commit, on: "Linux, Swift 1",
    machine: "own, 4 cores", passed: passed, seconds: seconds,
    steps: [RunTimes.Step(name: "server/unit", seconds: seconds, passed: passed)],
    slowestTests: tests)
}

@Test func aTestsTimeIsReadOfTheLineThatEndsIt() throws {
  func read(_ line: String) -> String? {
    testTime(line[...]).map { "\($0.name) \($0.seconds)" }
  }
  #expect(read("✔ Test quick() passed after 0.011 seconds.") == "quick() 0.011")
  #expect(read("✘ Test slow() failed after 2.5 seconds with 1 issue.") == "slow() 2.5")
  #expect(read("✔ Test each(a:) with 3 test cases passed after 1.25 seconds.") == "each(a:) 1.25")
  #expect(
    read("Test Case '-[App.Tests testA]' passed (0.003 seconds).") == "-[App.Tests testA] 0.003")
  #expect(read("◇ Test quick() started.") == nil)
  #expect(read("✔ Test run with 3 tests in 1 suite passed after 0.011 seconds.") == nil)
}

@Test func aRunOfEveryStepKeepsItsTimesAndOneThatRanNoneKeepsNone() throws {
  try inRepository(["a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    let part = Part("server") { (steps) throws(PartStopped) in
      try steps.step("unit") {
        _ = swiftTestsPassedInAll("✔ Test quick() passed after 0.011 seconds.")
      }
      try steps.step("broken") { throw Refused("no") }
    }
    let timer = RunTimer()
    let status = RunTimer.$current.withValue(timer) {
      runGate([part], repository: folder, run: .all, say: { _ in })
    }
    let times = try #require(
      timer.times(
        commit: try repository.commitOfTheFiles(), on: "Linux, Swift 1", passed: status == 0))
    #expect(times.commit == repository.commit("HEAD"))
    #expect(!times.passed)
    #expect(times.steps.map(\.name) == ["server/unit", "server/broken"])
    #expect(times.steps.map(\.passed) == [true, false])
    #expect(times.slowestTests.map(\.name) == ["quick()"])
    #expect(try RunTimes.read(times.line()).map(\.steps) == [times.steps])

    #expect(RunTimer().times(commit: nil, on: "Linux, Swift 1", passed: true) == nil)
    try "2".write(toFile: "\(folder)/a", atomically: true, encoding: .utf8)
    #expect(try repository.commitOfTheFiles() == nil)
  }
}

/// A second run of a commit, as after one that failed, adds to what the first noted; another clone reads both.
@Test func theTimesOfEachRunOfACommitAreReadInAnotherClone() throws {
  try inRepository(["a": "1"]) { origin in
    let folder = URL(fileURLWithPath: origin).deletingLastPathComponent().path
    func cloned(_ name: String) throws -> Repository {
      try git(["clone", "--quiet", origin, "\(folder)/\(name)"], in: folder)
      for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
        try git(["config", key, value], in: "\(folder)/\(name)")
      }
      return try Repository(holding: "\(folder)/\(name)")
    }
    let here = try cloned("here")
    let commit = try #require(here.commit("HEAD"))
    var said: [Line] = []
    try noteTimes(run(60, at: 100, passed: false, commit: commit), in: here) { said.append($0) }
    let slow = RunTimes.Test(name: "slow()", seconds: 30)
    try noteTimes(run(90, at: 200, commit: commit, tests: [slow]), in: here) { said.append($0) }
    #expect(said.count == 2)

    var lines: [String] = []
    try sayTimes(on: [.current], in: try cloned("there")) {
      if case .passed(let text) = $0 { lines.append(text) }
    }
    let all = lines.joined(separator: "\n")
    #expect(all.contains("Linux, own, 4 cores: the last 2 runs of every step"), "\(all)")
    #expect(all.contains("\(commit.prefix(12)) failed after 60 s"), "\(all)")
    #expect(all.contains("90 s, none before: server/unit"), "\(all)")
    #expect(all.contains("30.0 s: slow()"), "\(all)")

    // origin gone: the run is told of it, and is no failure of its own
    try git(["remote", "set-url", "origin", "\(folder)/gone"], in: here.root)
    said = []
    try noteTimes(run(80, at: 300, commit: commit), in: here) { said.append($0) }
    guard case .failed(let why)? = said.first else {
      Issue.record("nothing is said of times that origin did not take")
      return
    }
    #expect(why.contains("changes nothing of how it ended"))
  }
}

@Test func aStepIsComparedWithTheMiddleOfThePassesBefore() {
  let said = timesSaid(
    of: [
      run(50, at: 5), run(10, at: 1), run(20, at: 2), run(30, at: 3), run(9, at: 4, passed: false),
    ],
    on: "a kind")
  #expect(said.contains("    50 s, 20 s before: server/unit"), "\(said)")
}

@Test func aFileTheContainerIsToReadIsThereAndInNoCommit() throws {
  try inRepository([".gitignore": "/kept\n", "a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    func refusal(_ path: String) -> String {
      do {
        try refuseReadsTheCheckoutLacks([path], repository: repository)
        return ""
      } catch { return "\(error)" }
    }
    #expect(refusal("kept").contains("/kept is not there: put it there"))
    #expect(refusal("a").contains("git does not ignore it"))
    #expect(refusal("/kept").contains("no path from the repository's root"))
    #expect(refusal("../a").contains("no path from the repository's root"))
    try "/own\n".write(
      toFile: "\(folder)/.git/info/exclude", atomically: true, encoding: .utf8)
    try "1".write(toFile: "\(folder)/own", atomically: true, encoding: .utf8)
    #expect(refusal("own").contains(".git/info/exclude alone ignores it"))
    try "1".write(toFile: "\(folder)/kept", atomically: true, encoding: .utf8)
    #expect(refusal("kept") == "")
  }
}

/// Docker starts a container outside the session whose limit a run on the machine itself would have.
@Test func theMemoryARunMayTakeIsTheLowestLimitOfTheGroupsItIsIn() {
  let limits = ["/a": "30\n", "/a/b": "max\n", "/a/b/c": "40\n"]
  #expect(lowestLimit(of: "/a/b/c") { limits[$0] } == 30)
  #expect(lowestLimit(of: "/a/b/c") { _ in "max\n" } == nil)
  #expect(lowestLimit(of: "/") { _ in "5\n" } == nil)
}

@Test func aStepCheckedWithSwiftTestsPassedKeepsItsTestsTimes() throws {
  try inRepository(["a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    let output = """
      ✔ Test quick() passed after 0.011 seconds.
      ✔ Test run with 1 test in 1 suite passed after 0.011 seconds.
      """
    let part = Part("server") { (steps) throws(PartStopped) in
      try steps.step("unit") {
        guard swiftTestsPassed(output, counts: [1]) else { throw Refused("no") }
      }
    }
    let timer = RunTimer()
    let status = RunTimer.$current.withValue(timer) {
      runGate([part], repository: folder, run: .all, say: { _ in })
    }
    let times = try #require(
      timer.times(
        commit: try repository.commitOfTheFiles(), on: "Linux, Swift 1", passed: status == 0))
    #expect(times.slowestTests.map(\.name) == ["quick()"])
  }
}

@Test func aStepRunningXCTestThroughPassingKeepsItsTestsTimes() throws {
  try inRepository(["a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    let part = Part("app") { (steps) throws(PartStopped) in
      try steps.step("ui") {
        try passing(
          ["sh", "-c", "printf \"Test Case '-[App.Tests testA]' passed (1.500 seconds).\\n\""],
          fix: "mend")
      }
    }
    let timer = RunTimer()
    let status = RunTimer.$current.withValue(timer) {
      runGate([part], repository: folder, run: .all, say: { _ in })
    }
    let times = try #require(
      timer.times(
        commit: try repository.commitOfTheFiles(), on: "macOS, Swift 1", passed: status == 0))
    #expect(times.slowestTests.map(\.name) == ["-[App.Tests testA]"])
  }
}

@Test func aRunWhoseFilesChangedWhileItRanNotesNoTimesOnHEAD() throws {
  try inRepository([
    "Gate/Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let strict: [SwiftSetting] = [
      .treatAllWarnings(as: .error), .enableUpcomingFeature("ExistentialAny"),
      .enableUpcomingFeature("MemberImportVisibility"),
      .enableUpcomingFeature("InternalImportsByDefault"), .strictMemorySafety(),
    ]

    let package = Package(
      name: "Gate", platforms: [.macOS(.v26)],
      targets: [.testTarget(name: "GateTests", swiftSettings: strict)])

    """,
    "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
    ".gitignore": ".build/\n",
  ]) { folder in
    let origin = "\(folder)/../origin"
    try git(["init", "--quiet", "--bare", origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: folder)
    }
    let part = Part("p") { (steps) throws(PartStopped) in
      try steps.step("dirty") {
        try "changed".write(toFile: "\(folder)/dirty", atomically: true, encoding: .utf8)
      }
    }
    let status = gateRun(
      ["test", "--all", "--note"], on: [.current], test: TestCommand { _ in [part] }, commands: [],
      repository: folder, inAContainer: true
    ) { _ in }
    #expect(status == 1)
    let repository = try Repository(holding: folder)
    let head = try #require(repository.commit("HEAD"))
    try repository.fetchNotes(timesFolder)
    #expect(repository.note(of: head, in: timesRef(of: .current)) == nil)
  }
}

@Test func aTestsLineWithPassedAfterInItsDisplayNameOrASuitesOrIssuesLineIsReadRight() {
  func read(_ line: String) -> String? {
    testTime(line[...]).map { "\($0.name) \($0.seconds)" }
  }
  #expect(
    read("✘ Test \"it passed after a retry\" failed after 2.500 seconds with 1 issue.")
      == "\"it passed after a retry\" 2.5")
  #expect(
    testsStartedAndNotEnded(
      """
      ◇ Test "it passed after a retry" started.
      ✘ Test "it passed after a retry" failed after 2.500 seconds with 1 issue.
      """) == [])
  #expect(
    read("✘ Test \"foo() passed after bar\" failed after 2.500 seconds with 1 issue.")
      == "\"foo() passed after bar\" 2.5")
  #expect(read("✔ Suite \"My Test Suite\" passed after 0.500 seconds.") == nil)
  #expect(
    read(
      "✘ Test check() recorded an issue at T.swift:1:1: Expectation failed: read(\"✔ Test a() passed after 0.011 seconds.\") → nil"
    ) == nil)
  #expect(read("✘ Test slow() skipped: \"timed out after 12.5 seconds\"") == nil)
  #expect(read("✘ Test \"waits (5.0 seconds)\" skipped.") == nil)
}
