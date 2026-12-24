import Testing

@testable import OneGate

private func found(in body: String) -> [String] {
  swiftFindings(
    in: "import Testing\n@Test func f() async throws {\n\(body)\n}\n", of: "Tests/ATests/A.swift",
    builtOnMacOS: false, by: [.errorIsNamed])
}

@Test(arguments: [
  "#expect(throws: (any Error).self) { try f() }", "#expect(throws: Error.self) { try f() }",
  "#expect(throws: (any Swift.Error).self) { try f() }",
  "#expect(throws: Swift.Error.self) { try f() }",
  "#expect(throws: (any Error).self, \"why\") { try f() }",
  "#expect(throws: (any Error).self, performing: f)",
  "try #require(throws: (any Error).self) { try f() }",
  "_ = #expect(throws: (any Error).self) { try f() }",
  "if a { #expect(throws: (any Error).self) { try f() } }",
  "try inFolder { folder in #expect(throws: (any Error).self) { try f() } }",
  "_ = try inFolder { folder in #expect(throws: (any Error).self) { try f() } }",
  "let a = try inFolder { b in\n#expect(throws: (any Error).self) { try f() }\nreturn b }",
  "#expect { try f() } throws: { _ in true }", "#expect { try f() } throws: { _ in return true }",
  "do { try f(); Issue.record(\"nothing was thrown\") } catch {}",
  "do { try f(); #expect(Bool(false), \"nothing was thrown\") } catch { /* as it should */ }",
])
func anExpectationOfAnyErrorIsFound(body: String) {
  #expect(found(in: body).count == 1)
}

@Test(arguments: [
  "#expect(throws: Kite.self) { try f() }", "#expect(throws: Kite.torn) { try f() }",
  "#expect(throws: Never.self) { try f() }", "#expect(throws: Kite.Error.self) { try f() }",
  // what reads the value may hold it to more
  "let error = #expect(throws: (any Error).self) { try f() }",
  "#expect(try #require(throws: (any Error).self) { try f() } is Kite)",
  "let error = try inFolder { folder in #expect(throws: (any Error).self) { try f() } }",
  "func g() -> (any Error)? { #expect(throws: (any Error).self) { try f() } }",
  "let error = if a { try #require(throws: (any Error).self) { try f() } } else { b }",
  "#expect { try f() } throws: { $0 is Kite }",
  // the first takes away what may be there or not, and the others judge what is thrown
  "do { try remove() } catch {}",
  "do { try f(); Issue.record(\"nothing was thrown\") } catch let error as Kite {}",
  "do { try f(); Issue.record(\"nothing was thrown\") } catch { #expect(error is Kite) }",
])
func anExpectationThatMayJudgeTheErrorIsPassedOver(body: String) {
  #expect(found(in: body) == [])
}

private let mend =
  ". Which it is, the failure of #expect(throws: Never.self) in its place says. Where the test cannot name the type, hold "
  + "what the error says: let error = try #require(throws: (any Error).self) { … }, then "
  + #"#expect("\(error)".contains("no such kite"))"#

@Test(
  arguments: [
    (
      "#expect(throws: Error.self) { try f() }", "#expect(throws: Error.self)",
      "write KiteError.self in place of Error.self, KiteError being the type that the code is to throw, or, where that is "
        + "Equatable, the case, KiteError.torn"
    ),
    (
      "try #require { try f() } throws: { _ in true }", "#require { … } throws: { _ in true }",
      "write #require(throws: KiteError.self), KiteError being the type that the code is to throw, or, where that is "
        + "Equatable, the case, #require(throws: KiteError.torn), in place of #require, and delete throws: and its closure"
    ),
    (
      "do { try f(); Issue.record(\"a\") } catch {}",
      "a do that records an issue where nothing is thrown, with catch {},",
      "write #expect(throws: KiteError.self), KiteError being the type that the code is to throw, or, where that is "
        + "Equatable, the case, #expect(throws: KiteError.torn), { … } in place of the do and its catch, … being what the "
        + "do holds before the issue"
    ),
  ] as [(String, String, String)])
func theFindingSaysHowTheErrorIsNamed(body: String, what: String, fix: String) {
  #expect(
    found(in: body) == [
      "Tests/ATests/A.swift:3: \(what) is met by any error, one of the test's own among them, as of a misspelt file name "
        + "[error-is-named]\n  fix: \(fix)\(mend)"
    ])
}

private enum KiteError: Error { case torn }

private struct NoSuchKite: Error, CustomStringConvertible { let description = "no such kite: Wing" }

/// What the findings write, each here as they write it, so that the compiler takes it by this target's settings.
@Test func eachWayToNameTheErrorHoldsWhatIsThrown() throws {
  func f() throws { throw KiteError.torn }
  #expect(throws: KiteError.self) { try f() }
  #expect(throws: KiteError.torn) { try f() }
  try #require(throws: KiteError.self) { try f() }
  try #require(throws: KiteError.torn) { try f() }
  let error = try #require(throws: (any Error).self) { throw NoSuchKite() }
  #expect("\(error)".contains("no such kite"))
}
