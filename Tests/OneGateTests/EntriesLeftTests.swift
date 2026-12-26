import Foundation
import OneGate
import Testing

@testable import OneGateSteps

@Test(arguments: [
  ("kite.k3J9xQ", "kite."), ("gate-kite-412-aB3dE9", "gate-"),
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

/// The names as SwiftPM and swiftc left them in runs on Linux and on macOS. Nobody can mend what makes them.
@Test func whatTheToolchainLeavesIsNotCountedAndIsSaidBesideTheRest() {
  let ofOneCall = [
    "TemporaryDirectory.k3J9xQ", "_private_tmp_kite_.build.lock",
    "_home_kite_.build_workspace-state.json.lock", "swift-generated-sources",
  ]
  var after = NamesInAFolder()
  for _ in 0...entriesLeftUnsaid { for name in ofOneCall { after.add(name) } }
  #expect(after.count == 0)
  #expect(after.saidOfThoseLeft(since: names([:]), in: "/tmp/x") == nil)

  let others = ["_kite", "kite.lock", "TemporaryDirectory", "a-TemporaryDirectory.k3J9xQ"]
  for _ in 0..<entriesLeftUnsaid { for name in others { after.add(name) } }
  #expect(after.count == others.count * entriesLeftUnsaid)
  #expect(
    after.saidOfThoseLeft(since: names([:]), in: "/tmp/x")?.hasPrefix(
      "left 400 entries in the run's temporary folder /tmp/x, beside 404 of the Swift toolchain's own, which are no "
        + "fault: 100 of ") == true)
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
  #expect((1...NamesInAFolder.beginningsKept).contains(many.byBeginning.count))
  #expect(
    many.saidOfThoseLeft(since: names([:]), in: "/tmp/x")?.hasSuffix(
      ", and more is not known, as the names there begin in more than 1000 ways, too many to count each: what makes one is "
        + "to delete it") == true)
  #expect(
    many.saidOfThoseLeft(since: beginnings(10_000), in: "/tmp/x")
      == "left 7576 entries in the run's temporary folder /tmp/x: how they begin is not known, as the names there begin in "
      + "more than 1000 ways, too many to count each: what makes one is to delete it")
}

/// So many names, each of a beginning of its own.
private func beginnings(_ count: Int) -> NamesInAFolder {
  var names = NamesInAFolder()
  for name in namesOfTheirOwn(count) { names.add(name) }
  return names
}

private func namesOfTheirOwn(_ count: Int) -> [String] {
  (0..<count).map { at in
    String([at / 676, at / 26 % 26, at % 26].map { Character(UnicodeScalar(UInt8(97 + $0))) })
  }
}

/// The folder's list has them in any order.
@Test(arguments: [0, 500, 1000])
func whatAStepLeftBehindAThousandOtherBeginningsIsNamed(after others: Int) throws {
  let own = namesOfTheirOwn(NamesInAFolder.beginningsKept)
  let left = (0..<150).map { "kite.\($0)" }
  var after = NamesInAFolder()
  for name in own.prefix(others) + left + own.dropFirst(others) { after.add(name) }
  let said = try #require(after.saidOfThoseLeft(since: beginnings(own.count), in: "/tmp/x"))
  #expect(
    said
      == "left 150 entries in the run's temporary folder /tmp/x: at least 149 of kite.…, and more is not known, as the "
      + "names there begin in more than 1000 ways, too many to count each: what makes one is to delete it"
  )
}
