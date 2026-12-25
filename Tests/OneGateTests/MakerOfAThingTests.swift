import Foundation
import OneGateFixtures
import Testing

@testable import OneGateSteps

/// The system gives the number of a process that has ended to another, so what the one before made is a killed run's though
/// a process has its number.
@Test func aThingOfAProcessWhoseNumberAnotherHasNowIsLeft() throws {
  let own = try MakerOfAThing.thisProcess()
  #expect(own.text.contains(#/^[0-9]+_[0-9a-z]+$/#), "\(own.text)")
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
