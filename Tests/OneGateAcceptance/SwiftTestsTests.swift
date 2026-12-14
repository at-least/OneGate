import Foundation
import OneGate
import OneGateFixtures
import Testing

@Test func aFolderSwiftCannotListIsRefused() throws {
  let folder = FileManager.default.temporaryDirectory.path
  // a folder that holds no package: swift test list fails, and its words say why
  #expect(throws: Refused.self) { _ = try swiftTests(package: "\(folder)/no-package-of-the-gate") }
}

@Test func aSwiftTestRunPassesOnlyWithOneRunOfEachCount() {
  let output = """
    ✔ Test run with 3 tests in 0 suites passed after 0.1 seconds.
    ✔ Test run with 5 tests in 1 suite passed after 0.2 seconds.
    """
  #expect(swiftTestsPassed(output, counts: [5, 3]))
  #expect(!swiftTestsPassed(output, counts: [3]))
  #expect(!swiftTestsPassed(output, counts: []))
  #expect(!swiftTestsPassed(output + "\n✔ Test run with 0 tests passed", counts: [5, 3]))
  #expect(swiftTestsRan(output) == 8)
}

@Test func oneRunCannotStandForTwoTargetsOfOneCount() {
  let output = "✔ Test run with 3 tests in 0 suites passed after 0.1 seconds."
  #expect(!swiftTestsPassed(output, counts: [3, 3]))
}

@Test func noCountOrARunOfNoTestIsNoPass() {
  #expect(!swiftTestsPassed("", counts: []))
  // a test target that ran no test exits 0 too
  #expect(!swiftTestsPassed("✔ Test run with 0 tests passed after 0.001 seconds.", counts: [0]))
}

@Test func aRunThatFailedIsNoPass() {
  let output = "✘ Test run with 3 tests in 0 suites failed after 0.1 seconds with 1 issue."
  #expect(!swiftTestsPassed(output, counts: [3]))
  #expect(swiftTestsRan(output) == 0)
}

@Test func theTestsOfEachTargetAreCountedAsTheCompilerBuiltThem() throws {
  try inFolder { package in
    try write(
      [
        "Package.swift": """
        // swift-tools-version: 6.2
        import PackageDescription

        let package = Package(
          name: "Counted", targets: [.target(name: "Counted"), .testTarget(name: "CountedTests", dependencies: ["Counted"])])
        """,
        "Sources/Counted/Counted.swift": "public let counted = 1\n",
        "Tests/CountedTests/CountedTests.swift": "import Testing\n",
      ], in: package)
    try run(["swift", "build", "--build-tests", "--quiet"], in: package)
    let refused = #expect(throws: Refused.self) { try swiftTests(package: package) }
    #expect(
      refused?.description
        == "swift test list in \(package) lists no test: build its tests first (swift build --build-tests)"
    )

    try write(
      [
        "Tests/CountedTests/CountedTests.swift": """
        import Testing

        @Test func one() {}

        struct Suite {
          @Test func two() {}
        }

        // a test inside a string literal is none
        let written = "@Test func three() {}"
        """
      ], in: package)
    try run(["swift", "build", "--build-tests", "--quiet"], in: package)
    #expect(try swiftTests(package: package) == ["CountedTests": 2])
  }
}

@Test func aFailedRunBesideThePassedOnesIsNoPass() {
  let output = """
    ✔ Test run with 5 tests in 1 suite passed after 0.2 seconds.
    ✘ Test run with 3 tests in 1 suite failed after 0.1 seconds with 1 issue.
    """
  #expect(!swiftTestsPassed(output, counts: [5]))
}
