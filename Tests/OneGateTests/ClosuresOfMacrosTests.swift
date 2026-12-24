import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private func findings(_ text: String) -> [String] {
  swiftFindings(in: text, of: "ATests/A.swift", builtOnMacOS: true, by: [.closureBesideAMacro])
}

/// The lines of `body`, the first of which is 1, that are found where it is the body of `around`, whose `…` it takes.
private func lines(_ body: String, in around: String = "run { … }") -> [Int] {
  let parts = around.components(separatedBy: "…")
  let text = "func a() {\n\(parts[0])\n\(body)\n\(parts[1])\n}\n"
  return findings(text).compactMap { finding in
    Int(finding.split(separator: ":")[1]).map { $0 - 2 }
  }
}

private let macro = "#expect(rows.filter { $0.isOld }.isEmpty)"
private let ordinary = "let new = rows.filter { $0.isNew }"

/// The compiler numbers the closures of a function's body, a getter's, a `defer`'s and a type's once each, and so those
/// of a closure that a macro's expansion holds whole. In every other closure each order of the two went wrong.
@Test(arguments: [
  ("run { … }", true), ("try await inRepository(files) { folder in … }", true),
  ("Task { … }", true), ("let f = { … }", true), ("run({ … })", true), ("({ … })()", true),
  ("run { run { … } }", true), ("run { if a { … } }", true), ("run { for b in c { … } }", true),
  ("run { do { … } catch {} }", true), ("run {\n#if DEBUG\n…\n#endif\n}", true),
  ("func b() { run { … } }", true), ("lazy var b = { … }()", true),
  ("#expect(throws: E.self) { run { … } }", true), ("defer { run { … } }", true),
  ("…", false), ("run { func b() { … } }", false), ("run { var b: Int { … } }", false),
  ("run { defer { … } }", false), ("run { struct B { func b() { … } } }", false),
  ("#expect(throws: E.self) { … }", false), ("try #require(rows.first { row in … })", false),
])
func aClosureBesideAMacrosIsFoundInTheBodyOfAClosure(around: String, refused: Bool) {
  let before = around.components(separatedBy: "…")[0].count { $0 == "\n" }
  #expect(lines("\(macro)\n\(ordinary)", in: around) == (refused ? [1 + before] : []))
  #expect(lines("\(ordinary)\n\(macro)", in: around) == (refused ? [2 + before] : []))
}

/// What the trials with Swift 6.4.3 showed of what stands in the macro and what beside it: the numbers of the two meet
/// or not by what else the body declares, so each pair that some number of declarations made go wrong is found.
@Test(arguments: [
  // no macro, no closure beside it, or macros alone, whose closures are numbered one after another
  ("let old = rows.filter { $0.isOld }", ordinary, false), (macro, "let count = 1", false),
  (macro, "#expect(rows.filter { $0.isNew }.isEmpty)", false),
  // the other macros
  ("_ = try #require(rows.first { $0.isOld })", ordinary, true),
  ("_ = #kept(rows.filter { $0.isOld })", ordinary, true),
  ("let p = #Predicate<Row> { $0.isOld }", ordinary, false),
  ("await #expect(processExitsWith: .failure) { stop() }", "run { stop() }", false),
  ("#expect(throws: E.self) { try open() }", "_ = result { try open() }", true),
  ("#expect(throws: E.self, performing: { try open() })", "_ = result { try open() }", true),
  ("#expect(throws: E.self, performing: open)", "_ = result { try open() }", false),
  // where in the macro: what stands right of a comparison and the message are hidden closures of the macro's own
  ("#expect(rows.filter { $0.isOld } == [])", ordinary, true),
  ("#expect(!(rows.filter { $0.isOld } == []))", ordinary, true),
  ("#expect([] == rows.filter { $0.isOld })", ordinary, false),
  ("#expect(1 + rows.count { $0.isOld } == 1)", ordinary, true),
  ("#expect(try [] == rows.filter { $0.isOld })", ordinary, true),
  ("#expect((try count()) == rows.count { $0.isOld })", ordinary, true),
  ("#expect(a == 1, \"\\(rows.filter { $0.isOld })\")", ordinary, false),
  ("#expect(a ? rows.contains { $0.isOld } : b)", ordinary, true),
  // and beside it: right of && or ||, or right after ??, it is a closure of a hidden one
  (macro, "let b = a && rows.contains { $0.isNew }", false),
  (macro, "let b = a ?? rows.contains { $0.isNew }", false),
  (macro, "let b = a ?? 1 < rows.count { $0.isNew }", true),
  (macro, "let b = a && c ? rows.contains { $0.isNew } : d", true),
  (macro, "async let b = rows.filter { $0.isNew }", false),
  (macro, "assert(rows.contains { $0.isNew })", false),
  (macro, "print(\"\\(rows.filter { $0.isNew })\")", true),
  // of two clauses of an #if one alone is built
  ("#if DEBUG\n#expect(rows.filter { $0.isOld } == [])\n#else", "\(ordinary)\n#endif", false),
  // both in one hidden closure
  ("let b = a && ok(try #require(rows.first { $0.isOld }), rows.first { $0.isNew })", "", true),
])
func whatStandsInTheMacroAndBesideItSaysWhetherItIsFound(
  one: String, other: String, refused: Bool
) {
  #expect(lines("\(one)\n\(other)") == (refused ? [1] : []))
}

/// The compiler's name of a closure holds its type, so two that the syntax shows to be of two types are let stand.
@Test(arguments: [
  // how many parameters it takes
  ("{ $0.isOld }", "{ $0 < $1 }", false), ("{ $0 < $1 }", "{ one, two in one > two }", true),
  ("{ $0.isOld }", "{ (row: Row) in row.isNew }", true), ("{ a() }", "{ _ in a() }", false),
  ("{ row in rows.map { $1 } }", "{ $0.isNew }", true),
  // whether it throws, where nothing may keep what is thrown
  ("{ a($0) }", "{ try b($0) }", false), ("{ try a($0) }", "{ try b($0) }", true),
  ("{ a($0) }", "{ try? b($0) }", true), ("{ a($0) }", "{ (b) throws in b.c }", false),
  ("{ a($0) }", "{ row in do { try b(row) } catch {} }", true),
  ("{ a($0) }", "{ _ in for try await b in c {} }", false),
  // one that awaits and one that does not are of one type where both are given to an async function
  ("{ a($0) }", "{ await b($0) }", true),
  // whether it returns a truth or nothing
  ("{ $0 == 1 }", "{ let b = $0; c(b) }", false), ("{ $0 == 1 }", "{ _ in }", false),
  ("{ !$0.a }", "{ row -> Void in b(row) }", false), ("{ $0 == 1 }", "{ b($0) }", true),
  ("{ a($0) }", "{ _ in }", true), ("{ $0 == 1 }", "{ let b = $0; return b == 2 }", true),
  // a body whose end is never reached fits any result
  ("{ try $0.a() == 1 }", "{ _ in b(); throw E() }", true),
  ("{ $0 == 1 }", "{ _ in b(); exit(0) }", true),
  // whether it may change what it is given
  (".contains { $0 == 1 }", ".withLock { $0 }", false),
])
func twoClosuresOfOtherTypesAreNotFound(one: String, other: String, refused: Bool) {
  #expect(lines("#expect(take\(one))\ntake\(other)") == (refused ? [1] : []))
}

/// A closure given to `contains` returns a truth, whatever it calls.
@Test func theStandardLibrarysPredicatesReturnATruth() {
  #expect(lines("#expect(rows.contains { old($0) })\nopen { _ in }") == [])
  #expect(lines("#expect(rows.each { old($0) })\nopen { _ in }") == [1])
}

/// `&&`, `||` and `??` give what stands right of them on as a closure.
@Test(arguments: [
  ("#expect(ok(a && b))", "let c = d && e", true), ("#expect(ok(a && b))", "if d || e {}", true),
  ("#expect((a ?? b) == 1)", "let c = d ?? e", true), ("#expect(a ?? b == 1)", "f(d ?? e)", true),
  ("#expect((a ?? b) == 1)", "let c = d && e", false), ("#expect(1 == a ?? b)", "f(d ?? e)", false),
  ("#expect(a ?? b)", "let c = d ?? e", false), ("#expect(a == 1)", "let c = d ?? e", false),
  ("#expect(ok(a && b))", "let c = rows.filter { $0.isNew }", false),
])
func whatStandsRightOfAnOperatorIsAClosure(one: String, other: String, refused: Bool) {
  #expect(lines("\(one)\n\(other)") == (refused ? [1] : []))
}

/// `#expect(row.isOld)` is expanded to a call that is given `{ $0.isOld }`, and `#expect(a == b)` to one that is given
/// `{ $0 == $1() }`. The standard library's functions call their closure otherwise, which the compiler refuses.
@Test(arguments: [
  ("#expect(row.isOld)", "until(row) { $0.isNew }", true),
  ("#expect(!row.isOld)", "until(row) { $0.isNew }", true),
  ("let b = try #require(row.a)", "until(row) { $0.b }", true),
  ("#expect(row.isOld)", "rows.filter { $0.isNew }", false),
  ("#expect(row.isOld)", "filter(row) { $0.isNew }", true),
  ("#expect(row.isOld)", "rows.first { _ in } then: { $0.isNew }", true),
  ("#expect(row.isOld)", "until(row, ({ $0.isNew }))", true),
  ("#expect(row.isOld)", "state.withLock { $0.isNew }", false),
  ("#expect(row.isOld)", "inRepository(files) { folder in\nlet a = 1\nopen(a)\n}", false),
  ("#expect(row.isOld)", "row.seen = { $0.isNew }", false),
  ("#expect(row.isOld)", "until(row) { try $0.isNew() }", false),
  ("#expect(row.isOld())", "until(row) { $0.isNew }", false),
  ("#expect(isOld)", "until(row) { $0.isNew }", false),
  ("#expect(try row.open().isOld)", "until(row) { $0.isNew }", false),
  ("#expect(a == 1)", "both(1, 2) { $0 == $1() }", true),
  ("#expect(a == 1)", "both(1, 2) { one, two in one == two() }", true),
  ("#expect(a == 1)", "rows.sorted { $0 < $1 }", false),
])
func aClosureThatAnExpectationMakesItselfIsFoundToo(one: String, other: String, refused: Bool) {
  #expect(lines("\(one)\n\(other)") == (refused ? [1] : []))
}

@Test func theFindingSaysWhatHappensThereAndTheTextToWrite() {
  let text = """
    func a() {
      run {
        \(macro)
        \(ordinary)
      }
    }
    """
  #expect(
    findings(text) == [
      "ATests/A.swift:3: the closure in #expect and the closure of line 4 stand in one closure's body: where their "
        + "types are the same, which the syntax does not tell, Swift 6.4 may compile both under one name, and one's "
        + "code is run in place of the other's with no warning [closure-beside-a-macro]\n  fix: write let found = "
        + "rows.filter { $0.isOld } on a line before the macro, under any name the body does not use yet, and in the macro that name: #expect(found.isEmpty)"
    ])
}

/// What each fix has one write is found no more.
@Test(arguments: [
  (
    "#expect(!rows.map { $0.a }.filter { b($0) }.isEmpty, \"c\")", "rows.map { $0.c }",
    "let found = rows.map { $0.a }.filter { b($0) }", "#expect(!found.isEmpty, \"c\")"
  ),
  (
    "#expect(try rows.filter { try a($0) } == [])", "try rows.filter { try b($0) }",
    "let found = try rows.filter { try a($0) }", "#expect(found == [])"
  ),
  ("#expect((a ?? b) == 1)", "f(d ?? e)", "let value = a ?? b", "#expect((value) == 1)"),
  (
    "#expect(!row.isOld, \"c\")", "until(row) { $0.isNew }", "let holds = !row.isOld",
    "#expect(holds, \"c\")"
  ),
])
func theFixIsWrittenOutAndHolds(one: String, other: String, before: String, inTheMacro: String) {
  let found = findings("run {\n\(one)\n\(other)\n}")
  #expect(
    found.map { $0.components(separatedBy: "\n  fix: ").last } == [
      "write \(before) on a line before the macro, under any name the body does not use yet, and in the macro that name: \(inTheMacro)"
    ])
  #expect(findings("run {\n\(before)\n\(inTheMacro)\n\(other)\n}") == [])
}

@Test(arguments: [
  ("#expect(throws: E.self) { try a() }", "func work() throws { … }", "performing: work"),
  ("#expect { try a() } throws: { b($0) }", "func work() throws { … }", "performing: work"),
  ("#kept { try a() }", "func work() throws { … }", "work"),
])
func aBodyThatTheMacroTakesIsWrittenAsAFunction(one: String, function: String, given: String) {
  let found = findings("run {\n\(one)\nresult { try b() }\n}")
  #expect(
    found.map { $0.components(separatedBy: "\n  fix: ").last } == [
      "write what it does as a function in the body, \(function), and give \(one.prefix { $0 != "(" && $0 != " " }) the "
        + "function's name in the closure's place, \(given); or write what the closure of line 3 does as a function in "
        + "the body"
    ])
}

/// Swift 6 does not let `#expect` take each function that awaits, and one that judges an error is of another type.
@Test func theFixOfABodyIsAFunctionThatTheMacroMayTake() throws {
  let awaits = findings(
    "run {\nawait #expect(throws: E.self) { try await a() }\nresult { try b() }\n}")
  #expect(
    try #require(awaits.first).hasSuffix(
      "fix: write what the closure of line 3 does as a function in the body, and give its name in that closure's place"
    ))
  let judges = findings("run {\n#expect { try a() } throws: { b($0) }\nuntil(c) { d($0) }\n}")
  #expect(
    try #require(judges.first).contains(
      "func isExpected(_ error: any Error) throws -> Bool { … }, and give #expect the function's name in the "
        + "closure's place, throws: isExpected; or "))
}
