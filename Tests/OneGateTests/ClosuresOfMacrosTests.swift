import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private func findings(_ text: String, of file: String = "ATests/A.swift") -> [String] {
  swiftFindings(in: text, of: file, builtOnMacOS: true, by: [.closureBesideAMacro])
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
  ("{ $0 == 1 }", "{ _ in b(); Foundation.exit(0) }", true),
  ("{ $0 == 1 }", "{ _ in b(); Glibc.exit(0) }", true),
  // what an init in it does is not what it does
  ("{ a($0) }", "{ _ in struct B { init() throws { try b() } } }", true),
  // the types that it names itself
  ("{ (row: Row) in row.a }", "{ (name: String) in name.b }", false),
  ("{ (row: Row) in row.a }", "{ (row: Row) in row.b }", true),
  ("{ (row: Row) in row.a }", "{ (row: [Row]) in row.b }", true),
  ("{ (row: Row) in row.a }", "{ row in row.b }", true),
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

/// `#expect(name.hasPrefix("a"))` is expanded to a call that is given `{ $0.hasPrefix($1) }`, by one that may throw, as
/// the standard library's functions call theirs.
@Test(arguments: [
  ("#expect(name.hasPrefix(\"a\"))", "names.sorted { $0.count < $1.count }", true),
  ("#expect(!name.hasPrefix(\"a\"))", "names.max { $0.count < $1.count }", true),
  ("try #require(rows.contains(row))", "f(rows, row) { $0.first == $1 }", true),
  ("#expect(row.isIn(a, b))", "f(row, a, b) { $0.a < $1 + $2 }", true),
  ("#expect(row.isIn(a, b))", "names.sorted { $0 < $1 }", false),
  // the macro takes these whole, or gives the first parameter ()
  ("#expect(rows.contains(row) { $0 })", "f(rows, row) { $0.first == $1 }", false),
  ("#expect(row.take(&a))", "f(row, a) { $0.a < $1 }", false),
  ("#expect(isIn(a))", "names.sorted { $0 < $1 }", false),
  ("#expect(try name.hasPrefix(\"a\"))", "names.sorted { $0 < $1 }", false),
  // no truth, or another first parameter
  ("#expect(name.hasPrefix(\"a\"))", "[1, 2].reduce(0) { $0 + $1 }", false),
  ("#expect(name.hasPrefix(\"a\"))", "[1, 2].reduce(into: a) { $0.insert($1) }", false),
  ("#expect(name.hasPrefix(\"a\"))", "a.merge(b) { $1 }", false),
  ("#expect(name.hasPrefix(\"a\"))", "a.merge(b) { old, _ in old }", false),
  ("#expect(name.hasPrefix(\"a\"))", "f(a, b) { $0.c += $1 }", false),
  ("#expect(name.hasPrefix(\"a\"))", "let isBefore = { $0 < $1 }", false),
  // a function given to the call is no value that a comparison is given
  ("#expect(rows.contains(where: isOld))", "names.sorted { $0 < $1 }", false),
  ("#expect(rows.allSatisfy(isOld))", "names.sorted { $0 < $1 }", false),
  ("#expect(rows.contains(where: isOld))", "f(rows, isOld) { $1($0[0]) }", true),
])
func theClosureThatAnExpectationMakesOfACallIsFound(one: String, other: String, refused: Bool) {
  #expect(lines("\(one)\n\(other)") == (refused ? [1] : []))
}

/// The statements at the top level of a program are numbered as those of a closure, and those of a type or of a
/// function there are not. A file with none is no program.
@Test(arguments: [
  ("\(macro)\n\(ordinary)\nprint(new)", [1]), ("\(ordinary)\n\(macro)\nprint(new)", [2]),
  ("if a {\n\(ordinary)\n\(macro)\n}", [3]), ("\(macro)\n\(ordinary)", []),
  ("print(1)\nfunc a() {\n\(macro)\n\(ordinary)\n}", []),
  ("print(1)\nstruct A {\nlet b = [#kept(c { $0 }), c { $0 }]\n}", []),
  ("print(1)\nlet b = [#kept(c { $0 }), c { $0 }]", [2]),
])
func theTopLevelOfAProgramIsABodyToo(text: String, found: [Int]) {
  let told = findings(text)
  #expect(told.compactMap { Int($0.split(separator: ":")[1]) } == found)
  #expect(told.allSatisfy { $0.contains("stand at the top level of one program: ") })
}

/// Declarations are statements in a main.swift, and in no other file.
@Test func aMainFileIsAProgramWithoutAStatement() {
  let text = "let old = #kept(rows.filter { $0.isOld })\nlet new = rows.filter { $0.isNew }\n"
  #expect(findings(text, of: "Sources/A/main.swift").count == 1)
  #expect(findings(text) == [])
}

/// One that is kept to be run later is of another type than one that is run before the function returns.
@Test(arguments: [
  ("#expect(rows.contains { $0.isOld })", "let isNew: (Row) -> Bool = { $0.isNew }", false),
  ("#expect(rows.contains { $0.isOld })", "kept.isNew = { $0.isNew }", false),
  ("#expect(rows.contains { $0.isOld })", "f(a ? { $0.isNew } : isOld)", false),
  ("#expect(until { $0.isOld })", "let isNew: (Row) -> Bool = { $0.isNew }", true),
  ("#expect(rows.contains { $0.isOld })", "until { $0.isNew }", true),
  ("#expect(throws: E.self) { try b() }", "Task { try await a() }", false),
  ("#expect(throws: E.self) { try b() }", "Task.detached { try a() }", false),
  ("#expect(throws: E.self) { try b() }", "group.addTask { try a() }", false),
  ("#kept(until { try b() })", "Task { try a() }", true),
  ("#kept { try b() }", "Task { try a() }", true),
])
func aClosureThatIsKeptIsOfAnotherType(one: String, other: String, refused: Bool) {
  #expect(lines("\(one)\n\(other)") == (refused ? [1] : []))
}

/// Each closure of a macro that has one beside it is told of, with its own mend; two of one chain are mended by one.
@Test func eachClosureOfAMacroIsToldOf() {
  let two = findings("run {\n#kept(rows.map { $0.a }, a && b)\nrows.map { $0.c }\nc && d\n}")
  #expect(two.count == 2)
  #expect(two.first?.contains("the closure of line 3 ") ?? false, "\(two)")
  #expect(two.last?.contains(" of line 4 ") ?? false, "\(two)")
  #expect(two.contains { $0.contains("let found = rows.map { $0.a } on") }, "\(two)")
  let chain = findings(
    "run {\n#expect(rows.map { $0.a }.filter { b($0) }.isEmpty)\nrows.map { $0.c }\n}")
  #expect(chain.count == 1)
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
  // the compiler refuses the two where the call has no argument, as it does those of more than four
  ("#expect(row.isOld())", "until(row) { $0.isNew }", false),
  ("#expect(row.isOld())", "rows.allSatisfy { $0.isNew }", false),
  ("#expect(row.has(1, 2, 3, 4, 5))", "f(row) { $0.a($1, $2, $3, $4, $5) }", false),
  // the macro takes the condition whole where a try or an await stands around it, but a try around #require
  ("await #expect(row.isOld)", "until(row) { $0.isNew }", false),
  ("try #expect(row.isOld)", "until(row) { $0.isNew }", false),
  ("unsafe #expect(row.isOld)", "until(row) { $0.isNew }", false),
  ("try #require(row.isOld)", "until(row) { $0.isNew }", true),
  ("try await #require(row.isOld)", "until(row) { $0.isNew }", false),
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
        + "types are the same, which the syntax does not tell, Swift before 6.5 may compile both under one name, and one's "
        + "code is run in place of the other's with no warning [closure-beside-a-macro]\n  fix: write let found = "
        + "rows.filter { $0.isOld } on a line before the statement the macro stands in, under any name the body does not use yet, and in the macro that name: #expect(found.isEmpty)"
    ])
}

private func fixes(_ body: String) -> [String] {
  findings("func a() { run {\n\(body)\n} }").map {
    $0.components(separatedBy: "\n  fix: ").last ?? $0
  }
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
  ("#expect(a ?? b == 1)", "f(d ?? e)", "let value = a ?? b", "#expect(value == 1)"),
  (
    "#expect(await store.rows.filter { $0.a }.count == 1)", "rows.filter { $0.b }",
    "let found = await store.rows.filter { $0.a }", "#expect(found.count == 1)"
  ),
  (
    "try #require(rows.first { try a($0) })", "try rows.filter { try b($0) }",
    "let found = try rows.first { try a($0) }", "#require(found)"
  ),
  (
    "#expect(unsafe store.rows.filter { $0.a }.isEmpty)", "rows.filter { $0.b }",
    "let found = unsafe store.rows.filter { $0.a }", "#expect(found.isEmpty)"
  ),
  (
    "#expect((try? rows.filter { try a($0) }) == nil)", "try rows.filter { try b($0) }",
    "let found = try? rows.filter { try a($0) }", "#expect((found) == nil)"
  ),
])
func theFixIsWrittenOutAndHolds(one: String, other: String, before: String, inTheMacro: String) {
  #expect(
    fixes("\(one)\n\(other)") == [
      "write \(before) on a line before the statement the macro stands in, under any name the body does not use yet, and in the macro that name: \(inTheMacro)"
    ])
  #expect(fixes("\(before)\n\(inTheMacro)\n\(other)") == [])
}

/// What covers the call has it covered before its `let` or in its function too, from around the macro as from within it.
/// Where another call may be what needs it, the fix says so, and of a `try #require(…)`, which is the macro's.
@Test(arguments: [
  (
    "try #expect(load().filter { $0.a }.isEmpty)", "let found = try load().filter { $0.a } on ",
    "#expect(found.isEmpty), without the try, await or unsafe there that then covers nothing"
  ),
  (
    "await #expect(store.rows.filter { $0.a }.isEmpty)",
    "let found = await store.rows.filter { $0.a } on ",
    "#expect(found.isEmpty), without the try, await or unsafe there that then covers nothing"
  ),
  (
    "try #expect(a ? true : load().contains { $0.a })",
    "func found() throws -> Bool { try load().contains { $0.a } } on ", "statement does not"
  ),
  (
    "#expect(try add(load().filter { $0.a }) == 1)", "let found = try load().filter { $0.a } on ",
    "#expect(try add(found) == 1), without the try, await or unsafe there that then covers nothing. "
      + "Without its try where the compiler says that nothing in it needs one"
  ),
  (
    "_ = try #require(load().first { $0.a })", "let found = load().first { $0.a } on ",
    "#require(found). With try before its value where the compiler says that it throws"
  ),
  (
    "_ = try? #require(rows.first { try a($0) })",
    "func found() -> <#the type of its result#> { rows.first { try a($0) } } on ",
    "statement does not"
  ),
])
func whatCoversTheCallCoversItWhereItIsWritten(one: String, written: String, end: String) {
  let other = one.contains("{ try ") ? "try rows.filter { try b($0) }" : "rows.filter { $0.b }"
  let told = fixes("\(one)\n\(other)")
  #expect(told.count == 1)
  #expect(told.allSatisfy { $0.hasPrefix("write \(written)") && $0.hasSuffix(end) }, "\(told)")
}

/// A closure that throws or awaits is no word on the call it is given to, which none covers.
@Test(arguments: [
  ("#expect(throws: E.self) { try b() }", "let c = Result { try a() }", "Result { try a() }"),
  ("#kept { await b() }", "group.addTask { await a() }", "group.addTask { await a() }"),
])
func aCallThatNothingCoversIsWrittenWithoutAny(one: String, other: String, call: String) {
  let told = fixes("\(one)\n\(other)")
  #expect(told.count == 1)
  let made = "func made() -> <#the type of its result#> { \(call) } on "
  #expect(told.allSatisfy { $0.contains("write \(made)") }, "\(told)")
}

/// A name that the statement gives before what stands in it is known to nothing before the statement.
@Test func whatNeedsANameOfItsStatementIsNotWrittenBeforeIt() {
  #expect(
    fixes("let b = 1, c = try #require(rows.first { $0.a == b })\nuntil(row) { $0.isNew }") == [
      made
    ])
  let both = fixes("#expect(row.isOld)\nlet b = 1, c = until(row) { $0.a == b }")
  #expect(both.count == 1)
  #expect(
    both.allSatisfy { $0.hasPrefix("write the statement of line 3 apart first, ") }, "\(both)")
}

/// A closure takes over the global actor of the body around it, and a function in it does not.
@Test(arguments: [
  ("@MainActor func a() { run {", "} }", "@MainActor "),
  ("func a() { run { @MainActor in", "} }", "@MainActor "),
  ("@MainActor final class A { func a() { run {", "} } }", "@MainActor "),
  ("@StoreActor struct A { func a() { run {", "} } }", "@StoreActor "),
  ("@MainActor struct A { nonisolated func a() { run {", "} } }", ""),
  ("@MainActor struct A { struct B { func a() { run {", "} } } }", ""),
  ("@MainActor func a() { Task.detached {", "} }", ""), ("actor A { func a() { run {", "} } }", ""),
  ("print(1); run {", "}", "@MainActor "), ("print(1); func a() { run {", "} }", ""),
  ("let a = {", "}()", ""),
])
func theFunctionIsOnTheActorOfTheBody(before: String, after: String, actor: String) throws {
  let told = findings(
    "\(before)\n#kept(b ? true : rows.contains { $0.a })\nrows.filter { $0.c }\n\(after)")
  let fix = try #require(told.first?.components(separatedBy: "\n  fix: ").last)
  #expect(told.count == 1)
  #expect(fix.hasPrefix("write \(actor)func found() -> Bool {"), "\(fix)")
  let isAProgram = before.hasPrefix("print(1); run")
  #expect(fix.hasSuffix("in the language mode of Swift 5") == isAProgram, "\(fix)")
}

/// The `let` is written whole where the macro is on several lines, and the macro is not.
@Test func theFixOfAMacroOnSeveralLinesHasItsLet() {
  #expect(
    fixes("#expect(\n  try rows.filter { try a($0) }\n    .isEmpty)\ntry rows.filter { try b($0) }")
      == [
        "write let found = try rows.filter { try a($0) } on a line before the statement the macro stands in, under any name the body does not "
          + "use yet, and found in the macro in its place, without its try"
      ])
  #expect(
    fixes("#expect(\n  a ?? b == 1)\nf(d ?? e)") == [
      "write let value = a ?? b on a line before the statement the macro stands in, under any name the body does not use yet, and value in the "
        + "macro in its place"
    ])
}

/// A `let` before the macro runs always and first, so what is guarded, or stands right of a call, a `try` or an `await`,
/// becomes a function that is called where it stood.
@Test(arguments: [
  ("#expect(a ? true : rows.contains { $0.b })", "Bool"),
  ("#expect(ok(a && rows.contains { $0.b }))", nil),
  ("#expect(add(1) == rows.count { $0.b } + 1)", nil),
  ("#expect((a ? rows.contains { $0.b } : c) == d)", "Bool"),
  ("#kept(add(1), rows.contains { $0.b })", "Bool"),
  ("#kept(a[1], rows.contains { $0.b })", "Bool"),
  ("#kept(a?.b(rows.contains { $0.b }))", "Bool"),
  ("let c = a ? #kept(rows.contains { $0.b }) : d", "Bool"),

  ("if a, #kept(rows.contains { $0.b }) {}", "Bool"),
  ("while #kept(rows.contains { $0.b }) {}", "Bool"),
])
func whatDoesNotRunFirstAndAlwaysBecomesAFunction(one: String, result: String?) {
  let told = fixes("\(one)\nrows.contains { $0.c }")
  guard let result else {
    // right of && it is in a closure of the operator's, and right of a comparison in the macro's
    #expect(told == [])
    return
  }
  #expect(
    told == [
      "write func found() -> \(result) { rows.contains { $0.b } } on a line before the statement the macro stands in, "
        + "under any name the body does not use yet, and found() in the macro in place of rows.contains { $0.b }: it "
        + "runs when it did, which a let before that statement does not"
    ])
}

private let made =
  "write func made() -> <#the type of its result#> { until(row) { $0.isNew } } on a line before the statement of line 3, "
  + "under any name the body does not use yet, and made() there in place of until(row) { $0.isNew }"

/// The macro prints the values of a condition it takes apart, so the condition stays and the other closure moves; as it
/// does where a function before the statement would not know a name that the statement gives.
@Test(arguments: [
  ("#expect(row.isOld)", ". The macro stays as it is, as it prints the values of its condition"),
  ("if let row = a, #kept(row.b { $0.c }) {}", ""),
  ("for row in rows where #kept(row.b { $0.c }) {}", ""),
  ("await #expect(throws: E.self) { _ in await a() }", ""),
])
func theOtherClosureMovesWhereTheMacrosIsToStay(one: String, after: String) {
  #expect(fixes("\(one)\nuntil(row) { $0.isNew }") == [made + after])
}

@Test(arguments: [
  ("#expect(throws: E.self) { a($0) }", "#expect", "func work() throws { … }", "performing: work"),
  (
    "#expect { a($0) } throws: { b($0) }", "#expect", "func work() throws { … }", "performing: work"
  ),
  (
    "#kept { a($0) }", "#kept",
    "func work(_ first: <#the type of first#>) -> <#the type of its result#> { … } with its parameters' names for $0 and those after it",
    "work"
  ),
  (
    "#kept(by: { (row: Row) in !row.a })", "#kept", "func work(_ row: Row) -> Bool { … }",
    "by: work"
  ),
])
func aBodyThatTheMacroTakesIsWrittenAsAFunction(
  one: String, macro: String, function: String, given: String
) {
  #expect(
    fixes("\(one)\nuntil(row) { $0.isNew }").first
      == "write what it does as a function in the body, \(function), under any name the body does not use yet, and give "
      + "\(macro) the function's name in the closure's place, \(given); or \(made)")
}

/// The closure that judges an error is of another type than a body.
@Test func theFixOfWhatJudgesAnErrorIsAFunctionOfAnError() throws {
  let judges = fixes("#expect { a() } throws: { b($0) }\nuntil(c) { d($0) }")
  #expect(
    try #require(judges.last).contains(
      "func isExpected(_ error: any Error) throws -> Bool { … }, under any name the body does not use yet, and give "
        + "#expect the function's name in the closure's place, throws: isExpected; or "))
}

/// `swift test` whose --filter matches no test runs none and passes, so a test renamed would leave the gate's step green
/// with the compiler not looked at.
@Test func theStepThatLooksAtTheCompilerNamesATest() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../..")
  let gate = try description(
    reading: Data(contentsOf: root.appending(path: descriptionFile)),
    files: Repository(holding: root.path).files())
  let step = try #require(
    gate.parts.flatMap(\.steps).first { $0.name == "closure-beside-a-macro" },
    "one-gate.json has no step closure-beside-a-macro: put it back, or delete this test with the rule"
  )
  let filter = try #require(
    step.run.drop { $0 != "--filter" }.dropFirst().first,
    "one-gate.json's step closure-beside-a-macro runs \(step.run): add \"--filter\" and the name of the test that looks at the compiler"
  )
  let file = "Tests/OneGateAcceptance/ClosuresOfMacrosTests.swift"
  let tests = try String(contentsOf: root.appending(path: file), encoding: .utf8)
    .matches(of: /@Test func (\w+)\(/).map { String($0.output.1) }
  let named =
    "one-gate.json's step closure-beside-a-macro filters by \(filter), and the tests of \(file) are \(tests)"
  #expect(tests.contains(filter), "\(named): write the name of the one that looks at the compiler")
}
