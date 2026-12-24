import Testing

@testable import OneGate
@testable import OneGateSteps

@Test func aPassThatStillChangesIsRunAgainUntilItChangesNone() throws {
  var said: [String?] = ["changed a", "changed b", nil]
  var passes = 0
  let refused = try rewriteUntilUnchanged(by: "ktfmt") {
    passes += 1
    return said.removeFirst()
  }
  #expect(refused == nil)
  #expect(passes == 3)
}

@Test func aPassThatStillChangesOnItsFourthIsRefusedWithWhatItSaid() throws {
  let refused = try rewriteUntilUnchanged(by: "ktfmt") { "still uneven" }
  #expect(
    refused?.description
      == "still uneven\nktfmt still changed a file on its pass 4: git diff shows what its passes changed; write it in a shape ktfmt leaves as it is"
  )
}
