import Testing

@testable import OneGate

@Test func aPassThatStillChangesIsRunAgainUntilItChangesNone() throws {
  var said: [String?] = ["changed a", "changed b", nil]
  var passes = 0
  try rewriteUntilUnchanged(by: "ktfmt") {
    passes += 1
    return said.removeFirst()
  }
  #expect(passes == 3)
}

@Test func aPassThatStillChangesOnItsFourthIsRefusedWithWhatItSaid() {
  #expect {
    try rewriteUntilUnchanged(by: "ktfmt") { "still uneven" }
  } throws: {
    "\($0)"
      == "still uneven\nktfmt still changed a file on its fourth pass: git diff shows what that pass changed; write it in a shape ktfmt leaves as it is"
  }
}
