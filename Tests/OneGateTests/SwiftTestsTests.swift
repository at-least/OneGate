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

@Test func aTestNamedWithARawIdentifierIsCounted() {
  // as swift test list printed it, Swift 6.4.3 on Linux, for @Test func `a test with spaces`() and two others
  let list = """
    ATests.Suite/inSuite()
    ATests.`a test with spaces`()
    ATests.plain()
    """
  #expect(swiftTestsByTarget(list: list) == ["ATests": 3])
}

@Test func aLineThatIsNotATestsDeclarationIsNotCounted() {
  // the lines a build prints around the list, an empty one, and a name with no "()" after it hold no count
  let list = """
    Building for debugging...

    OneGateTests.aTreeThatPassed
    some helper()
    """
  #expect(swiftTestsByTarget(list: list) == [:])
}
