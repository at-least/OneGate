import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func found(in body: String, isInATest: Bool = true) -> [String] {
  swiftFindings(
    in: "import Testing\n\(isInATest ? "@Test " : "")func f() async throws {\n\(body)\n}\n",
    of: "Tests/ATests/A.swift", builtOnMacOS: false, by: [.errorIsNamed])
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
  "do { try f(); Issue.record(\"nothing was thrown\"); return } catch {}",
  "do { try f(); #expect(Bool(false), \"nothing was thrown\") } catch { /* as it should */ }",
  "do { try f(); Issue\n.record(\"nothing was thrown\") } catch {}",
  "#expect(throws: (any Swift\n.Error)\n.self) { try f() }",
  "#expect(\"must fail\") { try f() } throws: { _ in true }",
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
  "let error = switch a { case 1: #expect(throws: (any Error).self) { try f() }\ndefault: b }",
  "var thrown: (any Error)? { #expect(throws: (any Error).self) { try f() } }",
  "var thrown: (any Error)? { get { #expect(throws: (any Error).self) { try f() } } }",
  "do throws(Kite) { try f(); Issue.record(\"nothing was thrown\") } catch {}",
  // another Error than Swift's
  "enum Error: Swift.Error {}\n#expect(throws: Error.self) { try f() }",
  "typealias Error = Kite.Error\n#expect(throws: Error.self) { try f() }",
  // the first takes away what may be there or not, and the others judge what is thrown
  "do { try remove() } catch {}", "do { try remove(); return } catch {}",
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
      "#expect(\"must fail\") { try f() } throws: { _ in true }",
      "#expect { … } throws: { _ in true }",
      "write #expect(throws: KiteError.self, \"must fail\"), KiteError being the type that the code is to throw, or, where "
        + "that is Equatable, the case, #expect(throws: KiteError.torn, \"must fail\"), in place of "
        + "#expect(\"must fail\"), and delete throws: and its closure"
    ),
    (
      "#expect(\n\"must fail\") { try f() } throws: { _ in\ntrue }", "#expect { … } throws: …",
      "write #expect(throws: KiteError.self, …), KiteError being the type that the code is to throw, or, where that is "
        + "Equatable, the case, #expect(throws: KiteError.torn, …), in place of #expect(…), and delete throws: and its "
        + "closure; … is what stands in the parentheses now"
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

/// `test-decides` refuses an `#expect` there.
@Test(
  arguments: [
    (
      "#expect(throws: Error.self) { try f() }",
      "write KiteError.self in place of Error.self, KiteError being the type that the code is to throw, or, where that is "
        + "Equatable, the case, KiteError.torn; and try #require in place of #expect, \(asNoTest)"
    ),
    (
      "await #expect { try await f() } throws: { _ in true }",
      "write try await #require(throws: KiteError.self), KiteError being the type that the code is to throw, or, where that "
        + "is Equatable, the case, try await #require(throws: KiteError.torn), in place of await #expect, and delete throws: "
        + "and its closure, \(asNoTest)"
    ),
    (
      "do { try f(); Issue.record(\"a\") } catch {}",
      "write try #require(throws: KiteError.self), KiteError being the type that the code is to throw, or, where that is "
        + "Equatable, the case, try #require(throws: KiteError.torn), { … } in place of the do and its catch, … being what "
        + "the do holds before the issue, \(asNoTest)"
    ),
  ] as [(String, String)])
func theFindingInAHelperWritesARequire(body: String, fix: String) {
  #expect(
    found(in: body, isInATest: false).first?.components(separatedBy: "\n  fix: ").last
      == "\(fix). Which it is, a test's failure says where the call stands there without the expectation. Where the test "
      + "cannot name the type, hold what the error says: let error = try #require(throws: (any Error).self) { … }, then "
      + #"try #require("\(error)".contains("no such kite"))"#)
}

private let asNoTest = "in a function that throws, as this one is no @Test"

@Test func theErrorOfAnExtendedTypeMayBeItsOwn() {
  let text =
    "import Testing\nextension Kite {\n@Test func f() { #expect(throws: Error.self) { try g() } }\n}\n"
  #expect(swiftFindings(in: text, of: "A.swift", builtOnMacOS: false, by: [.errorIsNamed]) == [])
}

#if os(Linux)
  /// Each shape with what its finding says done to it, by the type and by the case, is built with the macros of the
  /// toolchain, whose place on macOS is Xcode's to say.
  @Test func eachExpectationIsBuiltOnceItsErrorIsNamed() throws {
    let tried = ["#expect(throws: (any Error).self)", "try #require(throws: Error.self)"]
    let shapes =
      tried.map { "\($0) { try f() }" } + [
        "#expect { try f() } throws: { _ in true }",
        "try await #require { try await g() } throws: { _ in true }",
        "#expect(\"must fail\") { try f() } throws: { _ in true }",
        "#expect() { try f() } throws: { _ in true }",
        "#expect(\"must fail, as g()\", sourceLocation: #_sourceLocation) { try f() } throws: { _ in true }",
        "await #expect(sourceLocation: #_sourceLocation) { try await g() } throws: { _ in true }",
        "try #require(\"must fail\", sourceLocation: #_sourceLocation) { try f() } throws: { _ in true }",
        "#expect(\n\"must fail\",\nsourceLocation: #_sourceLocation\n) { try f() } throws: { _ in true }",
        "await #expect(throws: (any Error).self) { try await g() }",
        "do { try f(); Issue.record(\"a\") } catch {}",
        "do { try await g(); Issue.record(\"a\") } catch {}",
        "do { try f(); Issue.record(\"a\"); return } catch {}",
        "do { let got = try h(); Issue.record(\"it gave \\(got)\") } catch {}",
      ]
    var tests: [String] = []
    for (shape, isInATest) in shapes.flatMap({ [($0, true), ($0, false)] }) {
      let fix = try #require(
        found(in: shape, isInATest: isInATest).first?.split(separator: "\n  fix: write ").last)
      for name in ["KiteError.self", "KiteError.torn"] {
        var mended: String
        if let said = fix.firstMatch(
          of:
            /^KiteError.self in place of (.*?), KiteError being .*?(?:; and (.*?) in place of (.*?), in a .*)?\. Which/
        ) {
          mended = shape.replacing(said.1, with: name)
          if let (new, old) = said.2.flatMap({ new in said.3.map { (new, $0) } }) {
            mended = mended.replacing(old, with: new)
          }
        } else {
          let said = try #require(
            fix.firstMatch(
              of:
                /^((?:try )?(?:await )?#\w+\(throws: )KiteError.self(.*?)\), KiteError being .*? in place of (.*?)(?:, and delete throws: and its closure| and its catch)/
            )
          )
          // what the finding shows as … is all that stands between the parentheses
          let held = shape.firstMatch(of: /#\w+\(([^{]*)\) \{/).map { String($0.1) } ?? ""
          let macro = "\(said.1)\(name)\(said.2.replacing("…", with: held)))"
          let old = said.3.replacing("…", with: held)
          if shape.hasPrefix("do") {
            #expect(
              fix.contains("a let that the issue alone read is written _ =")
                == shape.contains("let"))
            let body = try #require(shape.firstMatch(of: /do { (.*); Issue/)).1
            mended = "\(macro) { \(body.replacing("let got =", with: "_ =")) }"
          } else {
            mended = shape.replacing(#/ throws: \{.*\}$/#, with: "").replacing(old, with: macro)
          }
        }
        let function = "func a\(tests.count)() async throws { \(mended) }"
        let text = isInATest ? "@Test \(function)" : function
        #expect(
          swiftFindings(
            in: "import Testing\n\(text)\n", of: "Tests/ATests/A.swift", builtOnMacOS: true) == [],
          "\(text)")
        tests.append(text)
      }
    }
    let text = """
      import Testing
      enum KiteError: Error { case torn }
      func f() throws { throw KiteError.torn }
      func g() async throws { throw KiteError.torn }
      func h() throws -> Int { throw KiteError.torn }
      \(tests.joined(separator: "\n"))

      """
    try inFolder { folder in try buildTestsByTheStandard(text, in: folder) }
  }
#endif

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
