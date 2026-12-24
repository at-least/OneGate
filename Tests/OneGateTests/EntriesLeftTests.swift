import Foundation
import OneGate
import Testing

@testable import OneGateSteps

@Test(arguments: [
  ("TemporaryDirectory.k3J9xQ", "TemporaryDirectory."), ("gate-kite-412-aB3dE9", "gate-"),
  ("_home_kite_.build.lock", "_home_"), ("tmp4821", "tmp4"), ("kite", "kite"), ("42", "42"),
  ("8864D1EC-E253-4FF7-9D28-0E9AC47046B7", "a bare UUID"),
])
func anEntryIsToldByWhatItsNameBeginsWith(name: String, beginning: String) {
  #expect(NamesInAFolder.beginning(of: name) == beginning)
}

private func names(_ counts: [String: Int]) -> NamesInAFolder {
  var names = NamesInAFolder()
  for (beginning, count) in counts {
    for at in 0..<count { names.add("\(beginning).\(at)") }
  }
  return names
}

/// Those that were there before are another step's.
@Test func theEntriesAStepLeftAreCountedWithTheMostFrequentBeginnings() {
  let before = names(["kite": 500, "a": 3])
  let after = names(["kite": 502, "a": 3, "b": 90, "c": 10, "d": 5, "e": 4])
  #expect(
    after.saidOfThoseLeft(since: before, in: "/tmp/x")
      == "left 111 entries in the run's temporary folder /tmp/x: 90 of b.…, 10 of c.…, 5 of d.…: what makes one is to "
      + "delete it")
}

@Test func aLongBeginningIsToldCut() {
  let long = String(repeating: "k", count: 90)
  #expect(
    names([long: 200]).saidOfThoseLeft(since: names([:]), in: "/")?
      .contains("200 of \(String(repeating: "k", count: 40))…") == true)
}

@Test func asManyAsTheBoundAreNotTold() {
  let before = names(["a": 3])
  #expect(names(["a": 3 + entriesLeftUnsaid]).saidOfThoseLeft(since: before, in: "/") == nil)
  #expect(names(["a": 4 + entriesLeftUnsaid]).saidOfThoseLeft(since: before, in: "/") != nil)
}

/// Nothing bounds how many beginnings there are, and those past the bound are counted all the same.
@Test func beginningsPastTheBoundAreCountedAsEntries() {
  var many = NamesInAFolder()
  let letters = Array("abcdefghijklmnopqrstuvwxyz").map(String.init)
  for one in letters { for two in letters { for three in letters { many.add(one + two + three) } } }
  #expect(many.count == 26 * 26 * 26)
  #expect(many.byBeginning.count == NamesInAFolder.beginningsKept)
}
