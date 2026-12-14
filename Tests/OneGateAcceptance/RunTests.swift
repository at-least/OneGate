import OneGate
import Testing

private func isAll(_ run: Run) -> Bool {
  if case .all = run { return true }
  return false
}

private func changedGate(_ run: Run) -> String? {
  if case .changed(let gate) = run { return gate }
  return nil
}

@Test func theRunIsAllWhenAskedForAndTheGatesOwnWordsAreGivenBack() throws {
  let changed = try Run.asked(by: [], gate: "Gate")
  #expect(changedGate(changed.run) == "Gate")
  #expect(changed.rest == [])
  let all = try Run.asked(by: ["android", "--all", "server"], gate: "Gate")
  #expect(isAll(all.run))
  #expect(all.rest == ["android", "server"])
}

@Test func aWordThatStartsWithTwoDashesOtherThanAllIsRefused() {
  let refused = #expect(throws: Refused.self) { try Run.asked(by: ["--al"], gate: "Gate") }
  #expect(
    refused?.description
      == "the gate takes no --al: --all runs every step (make test all=1), and with none the steps that read a "
      + "change run (make test)")
}
