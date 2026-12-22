import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private func fixes(_ line: String, of file: String = "Sources/A/A.swift") -> [String] {
  swiftFindings(in: "\(line)\n", of: file, builtOnMacOS: true)
    .filter { $0.contains("[stop-says-why]") }
    .compactMap { $0.components(separatedBy: "\n  fix: ").last }
}

/// Swift 6.4.3 with -O prints a fatalError's message, and neither precondition's nor preconditionFailure's.
@Test(arguments: [
  ("preconditionFailure(\"x\")", "write fatalError(\"x\"), which onegate format writes too"),
  (
    "precondition(a > 1, \"x\")",
    "write guard a > 1 else { fatalError(\"x\") }, which onegate format writes too"
  ),
  (
    "Swift.precondition(a, \"x\")",
    "write guard a else { Swift.fatalError(\"x\") }, which onegate format writes too"
  ),
  (
    "let b = a ?? { preconditionFailure(\"x\") }()",
    "write fatalError(\"x\"), which onegate format writes too"
  ),
  ("let b = c ? 1 : preconditionFailure(\"x\")", "write fatalError(\"x\")"),
  (
    "let b: Void = precondition(a, \"x\")",
    "write guard a else { fatalError(\"x\") }, a statement of its own"
  ),
  (
    "fatalError()",
    "write fatalError(\"…\") with why the program stops there in place of …, which nothing here says"
  ),
  (
    "fatalError(\"\")",
    "write fatalError(\"…\") with why the program stops there in place of …, which nothing here says"
  ),
  (
    "preconditionFailure()",
    "write fatalError(\"…\") with why the program stops there in place of …, which nothing here says"
  ),
  (
    "precondition(a, file: f, line: l)",
    "write guard a else { fatalError(\"…\", file: f, line: l) } with why the program stops there in place of …, which "
      + "nothing here says"
  ),
])
func aStopIsRefusedWithTheTextThatSaysWhy(line: String, fix: String) {
  #expect(fixes(line) == [fix])
}

@Test(arguments: [
  "fatalError(\"x\")", "fatalError(reason)", "Swift.fatalError(\"x\", file: f, line: l)",
  "assert(a)", "assertionFailure(\"x\")", "queue.precondition(a)",
  "dispatchPrecondition(condition: .onQueue(q))",
])
func whatSaysWhyOrIsNoStopOfAReleaseBuildStands(line: String) {
  #expect(fixes(line) == [])
}

/// In a test `no-crash-in-tests` refuses each, whatever it says.
@Test(arguments: ["fatalError()", "precondition(a)", "preconditionFailure(\"x\")"])
func noStopIsRefusedByTwoRules(line: String) {
  let inATest = swiftFindings(
    in: "import Testing\n\(line)\n", of: "Tests/ATests/A.swift", builtOnMacOS: true)
  #expect(inATest.count == 1)
  #expect(inATest.first?.contains("[no-crash-in-tests]") == true, "\(inATest)")
  // the body of an exit test is to stop
  #expect(
    swiftFindings(
      in: "import Testing\nawait #expect(processExitsWith: .failure) { \(line) }\n",
      of: "Tests/ATests/A.swift", builtOnMacOS: true) == [])
}

/// Each case stops when the program is given its number.
private let program = #"""
  func why(_ n: Int) -> String { "by a function, \(n)" }
  let reason = "by name"
  let n = Int(CommandLine.arguments[1]) ?? 0
  let list = [n]

  func value(_ n: Int) -> Int {
    switch n {
    case 0: 0
    default: preconditionFailure("in a switch that is a value, \(n)")
    }
  }

  func stop(file: StaticString = #file, line: UInt = #line) {
    precondition(n != 2, "with a place", file: file, line: line)
  }

  precondition(n != 1, "interpolated \(n)")  // of one
  stop()
  precondition(!list.contains { $0 == 3 }, reason)
  precondition(
    // the caller counts
    n != 4,  // never four
    // said to the caller
    "with comments"  // the end
  )
  precondition(
    n != 5,
    """
    of two lines,
      \(n)
    """)
  if n == 6 { preconditionFailure(why(n)) }
  #if os(Linux) || os(macOS)
    precondition(list.allSatisfy { $0 != 7 } && n != 70, "under an #if")
  #else
    preconditionFailure("elsewhere")
  #endif
  precondition(list.filter { $0 == 8 }.isEmpty, "of a chain")
  if n == 9 {
    precondition(false, "whatever")
  }
  [n].map { m in precondition({ m != 10 }(), "in a closure") }.forEach { _ in }
  _ = value(n == 11 ? 11 : 0)
  if n == 12 { Swift.preconditionFailure("of the library") }
  if n == 13 { fatalError("as before") }
  print("ran on")

  """#

@Test func theFormatWritesEachStopAsTheOneThatSaysWhy() throws {
  try inRepository(["Sources/main.swift": program]) { folder in
    let first = try rewriteToTheStandard(repository: folder)
    #expect(first == ["Sources/main.swift"])
    let written = try String(contentsOfFile: "\(folder)/Sources/main.swift", encoding: .utf8)
    #expect(written == programWritten)
    let second = try rewriteToTheStandard(repository: folder)
    #expect(second == [])
    #expect(
      swiftFindings(in: written, of: "Sources/main.swift", builtOnMacOS: true)
        .filter { $0.contains("[stop-says-why]") } == [])
  }
}

private let programWritten = #"""
  func why(_ n: Int) -> String { "by a function, \(n)" }
  let reason = "by name"
  let n = Int(CommandLine.arguments[1]) ?? 0
  let list = [n]

  func value(_ n: Int) -> Int {
    switch n {
    case 0: 0
    default: fatalError("in a switch that is a value, \(n)")
    }
  }

  func stop(file: StaticString = #file, line: UInt = #line) {
    guard n != 2 else { fatalError("with a place", file: file, line: line) }
  }

  guard n != 1 else { fatalError("interpolated \(n)") }  // of one
  stop()
  guard !(list.contains { $0 == 3 }) else { fatalError(reason) }
  guard
    // the caller counts
    n != 4  // never four
  else {
    fatalError(
      // said to the caller
      "with comments"  // the end
    )
  }
  guard n != 5 else {
    fatalError(
      """
      of two lines,
        \(n)
      """)
  }
  if n == 6 { fatalError(why(n)) }
  #if os(Linux) || os(macOS)
    guard (list.allSatisfy { $0 != 7 }) && n != 70 else { fatalError("under an #if") }
  #else
    fatalError("elsewhere")
  #endif
  guard (list.filter { $0 == 8 }).isEmpty else { fatalError("of a chain") }
  if n == 9 {
    fatalError("whatever")
  }
  [n].map { m in guard ({ m != 10 }()) else { fatalError("in a closure") } }.forEach { _ in }
  _ = value(n == 11 ? 11 : 0)
  if n == 12 { Swift.fatalError("of the library") }
  if n == 13 { fatalError("as before") }
  print("ran on")

  """#

@Test(arguments: [
  (
    "precondition(a, \"x\"); precondition(b, \"y\")",
    "guard a else { fatalError(\"x\") }; guard b else { fatalError(\"y\") }"
  ),
  (
    "precondition(list.allSatisfy { precondition($0 > 0, \"x\"); return true }, \"y\")",
    "guard (list.allSatisfy { guard $0 > 0 else { fatalError(\"x\") }; return true }) else { fatalError(\"y\") }"
  ),
  // braces in parentheses or brackets are no block's to a guard
  (
    "precondition(all([1].map { $0 }) && a[{ 1 }()] == 1, \"x\")",
    "guard all([1].map { $0 }) && a[{ 1 }()] == 1 else { fatalError(\"x\") }"
  ),
  ("precondition(a /* b */, \"x\")", "guard a /* b */  else { fatalError(\"x\") }"),
  ("precondition(é, \"字\")", "guard é else { fatalError(\"字\") }"),
  // what does not parse is the compiler's to refuse
  ("precondition(a, \"x\"", "precondition(a, \"x\""),
])
func eachStopOfALineIsWritten(line: String, written: String) {
  #expect(withStopsThatSayWhy("\(line)\n") == "\(written)\n")
}

/// One with no message has no reason to carry over, and one in an expression no place for a `guard`.
@Test func theFormatLeavesToTheRefusalWhatItCannotWrite() throws {
  let source = """
    func a(_ b: Bool) -> Int {
      precondition(b)
      let c = b ? 1 : preconditionFailure("x")
      if c == 2 { fatalError() }
      preconditionFailure()
    }

    """
  let test = "import Testing\n\n@Test func a() {\n  preconditionFailure(\"x\")\n}\n"
  try inRepository(["Sources/a.swift": source, "Tests/b.swift": test]) { folder in
    let changed = try rewriteToTheStandard(repository: folder)
    #expect(changed == [])
  }
  #expect(fixes(source).count == 4)
}

/// Built as a release is, each stops with the status it had, and now prints why.
@Test func aProgramWrittenByTheFormatStopsAsBeforeAndSaysWhy() throws {
  try inRepository(["main.swift": program]) { folder in
    func built(as name: String) throws -> [(end: End, text: String)] {
      _ = try answer(["swiftc", "-O", "main.swift", "-o", name], in: folder)
      return try atOnce(Array(0...13)) { n in
        try attempt(["env", "SWIFT_BACKTRACE=enable=no", "\(folder)/\(name)", "\(n)"], in: folder)
      }
    }
    let before = try built(as: "before")
    #expect(try rewriteToTheStandard(repository: folder) == ["main.swift"])
    let after = try built(as: "after")
    #expect(before.map(\.end) == after.map(\.end))
    #expect(after[0].text == "ran on")
    let why = [
      "interpolated 1", "with a place", "by name", "with comments", "of two lines,\n  5",
      "by a function, 6", "under an #if", "of a chain", "whatever", "in a closure",
      "in a switch that is a value, 11", "of the library", "as before",
    ]
    for (n, why) in zip(1..., why) {
      #expect(after[n].text.contains("Fatal error: \(why)"), "\(n): \(after[n])")
      #expect(before[n].text.contains(why) == (n == 13), "\(n): \(before[n])")
    }
  }
}

/// The compiler wants a value after a `precondition(false, …)` and warns of any statement after a `fatalError`, so one
/// written by the format would not build in the standard's settings.
@Test(arguments: [
  "func f() -> Int {\n  precondition(false, \"x\")\n  return 0\n}\n",
  "func f() -> Int {\n  #if DEBUG\n    precondition(false, \"x\")\n  #endif\n  return 0\n}\n",
  "func f() -> Int {\n  do {\n    precondition(false, \"x\")\n  }\n  return 0\n}\n",
])
func aStopWithStatementsAfterItIsLeftToItsWriter(text: String) {
  #expect(withStopsThatSayWhy(text) == text)
  #expect(
    swiftFindings(in: text, of: "Sources/a.swift", builtOnMacOS: true).contains {
      $0.contains("write fatalError(\"x\"), and delete the statements after it")
        && !$0.contains("onegate format")
    })
}

@Test func theFormatSaysWhichFilesStopsItWrote() throws {
  try inRepository(["a.swift": "precondition(a, \"x\")\n", "b.swift": "let  b = 1\n"]) { folder in
    var said: [String] = []
    let changed = try rewriteToTheStandard(repository: folder) { said.append("\($0)") }
    #expect(changed == ["a.swift", "b.swift"])
    #expect(said.count == 1)
    #expect(said.first?.contains("written as a fatalError") == true, "\(said)")
    #expect(said.first?.contains("a.swift") == true)
    #expect(said.first?.contains("b.swift") == false)
  }
}
