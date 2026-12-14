import Foundation
import Testing

@testable import OneGate

@Test func swiftTestListsTestsAreCountedByTarget() {
  let list = """
    Building for debugging...
    OneGateTests.aTreeThatPassed()
    OneGateTests.Suite/aTestInASuite()
    OtherTests.one(name:)
    warning: some line with spaces()
    """
  #expect(swiftTestsByTarget(list: list) == ["OneGateTests": 2, "OtherTests": 1])
}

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
