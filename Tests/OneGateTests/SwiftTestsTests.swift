import Foundation
import OneGateFixtures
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
