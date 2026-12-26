import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// What `skip-says-why` finds in a Swift file that imports `framework`: each line, what stands there, and what to
/// write.
private func leftOut(_ code: String, importing framework: String = "Testing") -> [String] {
  swiftFindings(
    in: "import \(framework)\n\(code)\n", of: "Tests/KiteTests/A.swift", builtOnMacOS: true,
    by: [.skipSaysWhy])
}

private let words = "\"why it is left out here, and which run runs it\""

private func finding(_ what: String, _ fix: String, at line: Int = 2) -> String {
  "Tests/KiteTests/A.swift:\(line): \(what) leaves a test out and gives no reason, so a run that does not hold it cannot say why "
    + "[skip-says-why]\n  fix: write \(fix)"
}

@Test(arguments: [
  (
    "@Test(.enabled(if: mayMount)) func fly() {}", ".enabled(if: mayMount)",
    ".enabled(if: mayMount, \(words))"
  ),
  (
    "@Suite(.disabled(if: a && b)) struct Kites {}", ".disabled(if: a && b)",
    ".disabled(if: a && b, \(words))"
  ),
  (
    "@Test(.enabled(if: a, \"\")) func fly() {}", ".enabled(if: a, \"\")",
    ".enabled(if: a, \(words))"
  ),
  (
    "@Test(.enabled(if: a, nil)) func fly() {}", ".enabled(if: a, nil)", ".enabled(if: a, \(words))"
  ),
  ("@Test(.disabled()) func fly() {}", ".disabled()", ".disabled(\(words))"),
  (
    "@Test(\"flies\", .disabled(\" \"), .tags(.a)) func fly() {}", ".disabled(\" \")",
    ".disabled(\(words))"
  ),
  (
    "@Test(.enabled { try has(a) }) func fly() {}", ".enabled { try has(a) }",
    ".enabled(\(words)) { … } with the closure that stands there"
  ),
  ("let a: any Trait = .enabled(if: b)", ".enabled(if: b)", ".enabled(if: b, \(words))"),
  (
    "let a = ConditionTrait.disabled()", "ConditionTrait.disabled()",
    "ConditionTrait.disabled(\(words))"
  ),
  ("@Test func fly() throws { try Test.cancel() }", "Test.cancel()", "Test.cancel(\(words))"),
  ("func fly() throws { throw XCTSkip() }", "XCTSkip()", "XCTSkip(\(words))"),
  ("func fly() throws { try XCTSkipIf(a) }", "XCTSkipIf(a)", "XCTSkipIf(a, \(words))"),
  (
    "func fly() throws { try XCTSkipUnless(a, \"\") }", "XCTSkipUnless(a, \"\")",
    "XCTSkipUnless(a, \(words))"
  ),
])
func aTestLeftOutWithNoWordsIsFoundWithWhatToWrite(code: String, what: String, fix: String) {
  let framework = code.contains("XCTSkip") ? "XCTest" : "Testing"
  #expect(leftOut(code, importing: framework) == [finding(what, fix)])
  // in no test, `disabled` is anything's
  #expect(leftOut(code, importing: "Kites") == [])
}

/// The mark is at the line of the trait, and not of what it stands behind.
@Test func aCallWhoseNameStandsOnSeveralLinesIsFoundByTheWholeOfIt() {
  #expect(
    leftOut("@Test func fly() throws { try Testing\n.Test\n.cancel() }")
      == [finding("Testing.Test.cancel(…)", "Test.cancel(\(words))", at: 4)])
  let trait = "Testing.ConditionTrait.disabled"
  #expect(
    leftOut("let mayFly = Testing\n.ConditionTrait\n.disabled()")
      == [finding("\(trait)(…)", "\(trait)(\(words))", at: 4)])
}

@Test func aConditionOfManyLinesIsFoundAtItsOwnLine() {
  let code = "@Test(\n  .tags(.a),\n  .enabled(\n    if: a)\n) func fly() {}"
  #expect(leftOut(code) == [finding(".enabled(…)", ".enabled(if: a, \(words))", at: 4)])
}

@Test(arguments: [
  "@Test(.enabled(if: a, \"no kite here\")) func fly() {}",
  "@Test(.disabled(\"later\")) func fly() {}",
  "@Test(.disabled(if: a, why)) func fly() {}",
  "@Test(.disabled(\"no \\(kite)\") { a }) func fly() {}",
  "@Test(.enabled(\"\\(kite)\") { a }) func fly() {}",
  "@Test func fly() throws { try Test.cancel(\"no kite\") }", "let a = button.disabled()",
  "let a = show(.disabled())", "let a = \".enabled(if: a)\"", "// @Test(.disabled())",
  "@Test func fly() throws { throw XCTSkip(\"no server\") }",
  "@Test func fly() throws { try XCTSkipIf(a, \"no server\", file: b) }",
])
func aTestLeftOutWithItsReasonIsNoFinding(code: String) {
  #expect(leftOut(code) == [])
}

@Test(
  arguments: [
    ("import org.junit.Ignore\n\n@Ignore\n@Test fun a() {}", ["3: @Ignore"]),
    ("import org.junit.Ignore\n@Test @Ignore() fun a() {}", ["2: @Ignore"]),
    ("import kotlin.test.*\n@Ignore(\"\") class A", ["2: @Ignore"]),
    ("import org.junit.jupiter.api.*\n@Disabled(value = \" \") fun a() {}", ["2: @Disabled"]),
    ("@org.junit.Ignore fun a() {}", ["1: @Ignore"]),
    ("import org.junit.Ignore\n@Ignore(\"no server\") fun a() {}", []),
    ("import org.junit.Ignore\n@Ignore(why) fun a() {}", []),
    ("import org.junit.Ignore\n// @Ignore\nval a = \"@Ignore\"", []),
    ("import androidx.room.Ignore\nimport org.junit.*\n@Ignore val a = 1", []),
    ("import org.junit.Ignore\n/* a /* b */ @Ignore */ @Ignore fun a() {}", ["2: @Ignore"]),
    ("import org.junit.Ignore\r\n// it's\r\n@Ignore fun a() {}", ["3: @Ignore"]),
    ("import org.junit.Ignore\nval `it's` = 1; @Ignore fun a() {}", ["2: @Ignore"]),
    ("@Ignore val a = 1", []), ("import org.junit.Ignore\n@IgnoreCase val a = 1", []),
  ] as [(String, [String])])
func aTestInKotlinLeftOutWithNoWordsIsFound(text: String, found: [String]) {
  let all = testsInKotlinLeftOutWithNoWords(in: text)
  #expect(all.map { "\($0.line): \($0.what.prefix { $0 != " " })" } == found)
  for one in all { #expect(one.fix == "write \(one.what.prefix { $0 != " " })(\(words))") }
}

@Test(
  arguments: [
    ("test('a', { skip: true }, () => {})", ["skip: true": "skip: \(words)"]),
    (
      "test('a', { skip: !has.server, only: 1 }, f)",
      ["skip: !has.server": "skip: !has.server && \(words)"]
    ),
    ("test('a', (t) => t.skip())", ["t.skip()": "t.skip(\(words))"]),
    ("test('a', { skip: 'no server' }, f)", [:]), ("test('a', { skip: away }, f)", [:]),
    ("test('a', { skip: !has && 'no server' }, f)", [:]), ("test('a', { skip: false }, f)", [:]),
    ("test('a', (t) => t.skip('no server'))", [:]), ("test.skip('a', f)", [:]),
    ("// { skip: true }\nconst a = '{ skip: true }'", [:]),
  ] as [(String, [String: String])])
func aTestOfNodesLeftOutWithNoWordsIsFound(code: String, found: [String: String]) {
  let all = testsOfNodeLeftOutWithNoWords(in: "import test from 'node:test'\n\(code)\n")
  #expect(all.map(\.line) == found.map { _ in 2 })
  for (what, fix) in found {
    #expect(all.first?.what.hasPrefix("\(what) leaves a test out ") == true)
    #expect(all.first?.fix == "write \(fix)")
  }
  // another's `skip` is of something else
  #expect(testsOfNodeLeftOutWithNoWords(in: code).isEmpty)
}

/// Where a skip with no words is code, each is found at its line; `t.skip()` stands for one.
@Test(
  arguments: [
    // a template holds no code, over lines too, and no comment
    ("const a = `t.skip()`", []), ("const a = `\n{ skip: true }\n`\nt.skip()", [4]),
    ("const a = `it's`; t.skip()", [1]), ("const a = `/*{}/*b*/`\nt.skip()", [2]),
    ("const a = `//`; t.skip()", [1]), ("const a = `\\``; t.skip()", [1]),
    ("const a = '`'\nt.skip()\nconst b = '`'", [2]), ("const a = `\"`\nt.skip()", [2]),
    // but what stands in ${…}, with the strings, braces and templates in it
    ("const a = `${t.skip()}`", [1]), ("const a = `${'t.skip()'}`; t.skip()", [1]),
    ("const a = `${{ b: '}' }.b} t.skip()`", []),
    ("const a = `${f(() => { return `t.skip() ${b}` })} t.skip()`\nt.skip()", [2]),
    ("const a = `$t.skip() {t.skip()} \\${t.skip()}`", []),
    ("const a = `${b /* } */} t.skip()`", []),
    // a block comment ends at the first end
    ("/* src/* */\nt.skip()", [2]), ("/* /* */ t.skip() /* */", [1]),
    ("/*\n t.skip()\n*/\nt.skip()", [4]),
    // a regular expression opens no string and no comment
    ("a.replace(/'/g, b); t.skip()", [1]), ("a.replace(/`/g, b)\nt.skip()", [2]),
    ("const a = /[/'\"`]\\/'/.test(b); t.skip()", [1]), ("return /`/.test(b)\nt.skip()", [2]),
    ("const a = `${/`}/.test(b)}`; t.skip()", [1]), ("const a = b => /`/\nt.skip()", [2]),
    ("const a = /{ skip: true }/", []),
    // and a division is none
    ("const a = b / 2; t.skip(); c / 2", [1]), ("const a = (b) / 2; t.skip(); c / 2", [1]),
    ("const a = b[0] / 2; t.skip(); c / 2", [1]), ("const a = b++ / 2; t.skip(); c / 2", [1]),
    ("const a = <b c={d} />; t.skip(); <br />", [1]), ("const a = <b></b>; t.skip(); <a></a>", [1]),
    // an end of a line of two bytes
    ("// it's\r\nt.skip()\r\nconst a = 'b'\r\nt.skip()", [2, 4]),
    ("const a = 'it\\\r\nt.skip()'\r\nt.skip()", [3]),
  ] as [(String, [Int])])
func aSkipOfNodesIsReadByTheRulesOfJavaScript(code: String, lines: [Int]) {
  let found = testsOfNodeLeftOutWithNoWords(in: "import test from 'node:test'; \(code)\n")
  #expect(found.map(\.line) == lines, "\(found)")
}

/// `skip: ''` leaves nothing out, as node takes an empty text for no.
@Test(
  arguments: [
    ("t.skip('')", "t.skip('')", "t.skip(\(words))"),
    ("t.skip(\"  \")", "t.skip(\"  \")", "t.skip(\(words))"),
    ("t.skip(` `)", "t.skip(` `)", "t.skip(\(words))"),
    ("t.skip(\n  '',\n)", "t.skip('')", "t.skip(\(words))"),
    ("test('a', { skip: '   ' }, f)", "skip: '   '", "skip: \(words)"),
    ("test('a', { skip: \"\t\", only: 1 }, f)", "skip: \"\t\"", "skip: \(words)"),
    ("test('a', { skip: ` ` }, f)", "skip: ` `", "skip: \(words)"),
    ("test('a', { skip: '' }, f)", nil, ""), ("test('a', { skip: \"\" }, f)", nil, ""),
    ("test('a', { skip: `` }, f)", nil, ""), ("t.skip('.')", nil, ""), ("t.skip(`${a}`)", nil, ""),
    ("t.skip(' a ')", nil, ""), ("t.skip('\"')", nil, ""), ("t.skip('' + why)", nil, ""),
    ("test('a', { skip: ' ' + why }, f)", nil, ""), ("const a = \"t.skip('')\"", nil, ""),
  ] as [(String, String?, String)])
func anEmptyTextIsNoReasonOfNodes(code: String, what: String?, fix: String) {
  let found = testsOfNodeLeftOutWithNoWords(in: "import test from 'node:test'\n\(code)\n")
  #expect(
    found.map(\.what).map { $0.components(separatedBy: " leaves a test")[0] }
      == [what].compactMap(\.self))
  #expect(found.map(\.fix) == [what].compactMap(\.self).map { _ in "write \(fix)" })
  #expect(found.allSatisfy { $0.line == 2 })
}

@Test func whatIsLeftOutInOtherLanguagesIsToldAmongWhatIsComing() throws {
  let files = [
    "src/a.kt": "import org.junit.Ignore\n\n@Ignore class A\n",
    "test/a.test.mjs":
      "import test from \"node:test\";\n\ntest(\"a\", { skip: true }, () => {});\n",
  ]
  try inRepository(files) { folder in
    let refused = #expect(throws: Refused.self) {
      try placesLeft(
        by: OwnRules(swift: [.skipSaysWhy]), afterTheStandard: nil, repository: folder,
        systems: [.linux],
        frozen: [],
        describedBy: PackagesDescribed())
    }
    let said = refused?.description ?? ""
    #expect(said.contains("src/a.kt:3: @Ignore leaves a test out"), "\(said)")
    #expect(said.contains("test/a.test.mjs:3: skip: true leaves a test out"), "\(said)")
    #expect(said.contains("\n2 places are left that a later version refuses"), "\(said)")
  }
}
