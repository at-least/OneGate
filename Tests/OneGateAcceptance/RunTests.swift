import OneGate
import Testing

@Test func theRunIsAllWhenAskedForAndOtherwiseTheChangedStepsOfTheGate() throws {
  #expect(try Run.asked(by: [], gate: "Gate") == .changed(gate: "Gate"))
  #expect(try Run.asked(by: ["--all"], gate: "Gate") == .all)
}

@Test func aGateWithNoWordsOfItsOwnRefusesAWord() {
  let refused = #expect(throws: Refused.self) {
    try Run.asked(by: ["--all", "tset"], gate: "Gate")
  }
  #expect(
    refused?.description
      == "the gate takes no tset: --all runs every step (make test all=1), and with none the steps that read a "
      + "change run (make test)")
}

@Test func aGateWithWordsOfItsOwnIsGivenThemBackInTheirOrder() throws {
  let changed = try Run.askedWithWords(by: [], gate: "Gate")
  #expect(changed.run == .changed(gate: "Gate"))
  #expect(changed.words == [])
  let all = try Run.askedWithWords(by: ["android", "--all", "server"], gate: "Gate")
  #expect(all.run == .all)
  #expect(all.words == ["android", "server"])
}

@Test func aWordThatStartsWithTwoDashesOtherThanAllIsRefused() {
  for asked in [
    { () throws -> Void in _ = try Run.asked(by: ["--al"], gate: "Gate") },
    { () throws -> Void in _ = try Run.askedWithWords(by: ["--al"], gate: "Gate") },
  ] {
    let refused = #expect(throws: Refused.self) { try asked() }
    #expect(
      refused?.description
        == "the gate takes no --al: --all runs every step (make test all=1), and with none the steps that read a "
        + "change run (make test)")
  }
}
