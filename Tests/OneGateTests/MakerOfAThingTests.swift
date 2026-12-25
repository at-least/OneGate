import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// The system gives the number of a process that has ended to another, so what the one before made is a killed run's though
/// a process has its number.
@Test func aThingOfAProcessWhoseNumberAnotherHasNowIsLeft() throws {
  let own = try MakerOfAThing.thisProcess()
  #expect(try own.text.wholeMatch(of: Regex(shapeOfAMaker("\(getpid())"))) != nil, "\(own.text)")
  #expect(try MakerOfAThing(own.text[...])?.isGone() == false)
  #expect(MakerOfAThing(own.text[...]) == own)
  let before = "\(getpid())_1b00000000"
  #expect(isLeft("a folder", by: before[...]) { _ in })
}

/// What a OneGate made that wrote the number alone goes once no process has that, and what names no process never.
@Test func aThingThatNamesANumberAloneIsLeftOnceNoProcessHasIt() throws {
  #expect(!isLeft("a folder", by: "\(getpid())") { _ in })
  #expect(isLeft("a folder", by: "2147483000") { _ in })
  #expect(isLeft("a folder", by: "2147483000_1b00000000") { _ in })
  for of in [nil, "", "polish", "_1b00000000"] as [Substring?] {
    #expect(!isLeft("a folder", by: of) { _ in }, "\(of ?? "none")")
  }
}

/// MachineTests, which no run of the gate by itself holds, find by these shapes what a review of the program made.
@Test func whatAReviewMakesHasTheShapeThatTheTestsLookForItBy() throws {
  let number = "\(getpid())"
  let unit = "\(try unitOfAReview()).service"
  #expect(try unit.wholeMatch(of: Regex(shapeOfAReviewsUnit(by: number))) != nil, "\(unit)")
  let folder = try inFolder { home in
    try withAReviewsFolder(home: home, say: { _ in }) { ($0 as NSString).lastPathComponent }
  }
  #expect(
    try folder.wholeMatch(of: Regex(shapeOfAReviewsFolder(by: number))) != nil, "\(folder)")
}
