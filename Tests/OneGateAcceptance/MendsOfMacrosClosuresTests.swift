import OneGate
import OneGateFixtures
import Testing

/// Statements that the rule closure-beside-a-macro finds, and what one who follows the mend it prints writes in their
/// place: `written` with its placeholders filled in, before `mended`.
private struct Mend {
  let macro: String
  let beside: String
  let printed: String
  let written: String
  let mended: String

  init(
    _ macro: String, beside: String, printed: String, filledIn: (String, String)? = nil,
    mended: String
  ) {
    self.macro = macro
    self.beside = beside
    self.printed = printed
    written = filledIn.map { printed.replacing($0.0, with: $0.1) } ?? printed
    self.mended = mended
  }
}

private let new = "log.say(\"\\(rows.filter { $0.isNew }.count) new\")"
private let ofTheResult = "<#the type of its result#>"

private let mends = [
  // with no rows, rows[0] ends the process
  Mend(
    "#expect(rows.isEmpty ? true : rows[0].tags.contains { $0.isOld })", beside: new,
    printed: "func found() -> Bool { rows[0].tags.contains { $0.isOld } }",
    mended: "#expect(rows.isEmpty ? true : found())\n\(new)"),
  // add makes the rows one more, so what is counted before it is another number
  Mend(
    "#expect(try add(&rows) == rows.filter { $0.isOld }.count)", beside: new,
    printed: "func found() -> \(ofTheResult) { rows.filter { $0.isOld } }",
    filledIn: (ofTheResult, "[Row]"), mended: "#expect(try add(&rows) == found().count)\n\(new)"),
  Mend(
    "#expect(holds(rows.isEmpty || rows[0].isOld))",
    beside: "log.say(\"\\(rows.count > 5 || log.isEmpty)\")",
    printed: "let value = rows.isEmpty || rows[0].isOld",
    mended: "#expect(holds(value))\nlog.say(\"\\(rows.count > 5 || log.isEmpty)\")"),
  Mend(
    "#expect(rows.isEmpty ? true : holds(rows[0].isOld && log.isEmpty))",
    beside: "log.say(\"\\(rows.isEmpty && log.isEmpty)\")",
    printed: "func value() -> Bool { rows[0].isOld && log.isEmpty }",
    mended:
      "#expect(rows.isEmpty ? true : holds(value()))\nlog.say(\"\\(rows.isEmpty && log.isEmpty)\")"),
  Mend(
    "#expect(!rows.filter { $0.isOld }.isEmpty)", beside: new,
    printed: "let found = rows.filter { $0.isOld }", mended: "#expect(!found.isEmpty)\n\(new)"),
  Mend(
    "try #expect(load(rows).filter { $0.isOld }.count == rows.count)", beside: new,
    printed: "let found = try load(rows).filter { $0.isOld }",
    mended: "#expect(found.count == rows.count)\n\(new)"),
  Mend(
    "#expect(rows.count > 1 ? true : rows.first?.tags.contains { $0.isOld } != false)", beside: new,
    printed: "func found() -> Bool? { rows.first?.tags.contains { $0.isOld } }",
    mended: "#expect(rows.count > 1 ? true : found() != false)\n\(new)"),
  Mend(
    "#expect(throws: Never.self) { try load(rows) }",
    beside: "log.say(\"\\(Result { try load(rows) })\")",
    printed: "func made() -> \(ofTheResult) { Result { try load(rows) } }",
    filledIn: (ofTheResult, "Result<[Row], any Error>"),
    mended: "#expect(throws: Never.self) { try load(rows) }\nlog.say(\"\\(made())\")"),
  Mend(
    "#expect(log.takes(\"b\"))",
    beside: "log.say(\"\\([\"ab\", \"c\"].max { $0.count < $1.count } ?? \"\")\")",
    printed: "func made() -> \(ofTheResult) { [\"ab\", \"c\"].max { $0.count < $1.count } }",
    filledIn: (ofTheResult, "String?"),
    mended: "#expect(log.takes(\"b\"))\nlog.say(\"\\(made() ?? \"\")\")"),
]

/// The rule prints each mend above, which then holds: put in, the body does in the same order what the statements do as
/// they were in the body of a function, where the compiler has no fault, and the rule finds nothing there.
@Test func whoFollowsAPrintedMendHasCodeThatDoesTheSame() throws {
  try inRepository([
    "one-gate.json": describedGate(describedStep("unit", "true")), "src/a": "1",
    "Tests/A.swift": bodies { "\($0.macro)\n\($0.beside)" },
  ]) { folder in
    let found = try oneGate("standard", "--coming", in: folder).text
    #expect(found.split(separator: "[closure-beside-a-macro]").count - 1 == mends.count, "\(found)")
    let missing = mends.map(\.printed).filter {
      !found.contains("write \($0) on a line before")
    }
    #expect(missing == [], "\(found)")
    try write(["Tests/A.swift": bodies { "\($0.written)\n\($0.mended)" }], in: folder)
    let after = try oneGate("standard", "--coming", in: folder).text
    #expect(!after.contains("[closure-beside-a-macro]"), "\(after)")
  }
  let said = try inFolder { package in
    try write(
      [
        "Package.swift": """
        // swift-tools-version: 6.2
        import PackageDescription

        let package = Package(name: "Kite", targets: [.testTarget(name: "KiteTests")])
        """,
        "Tests/KiteTests/KiteTests.swift": program,
      ], in: package)
    return try answer(["swift", "test"], in: package)
  }
  let lines = said.split(whereSeparator: \.isNewline)
  let answers = lines.filter { $0.hasPrefix("mend ") }
  // each with no rows and with two
  #expect(answers.count == 2 * mends.count, "\(said)")
  let other = answers.filter { !$0.hasSuffix(": the same") }
  #expect(other == [], "\(said)")
}

private func bodies(_ statements: (Mend) -> String) -> String {
  mends.enumerated().map { "func a\($0)() { run {\n\(statements($1))\n} }" }.joined(separator: "\n")
}

private var program: String {
  let asked = mends.enumerated().map { number, mend in
    """
    @Test(arguments: [0, 2]) func mend\(number)(count: Int) throws {
      func written(_ log: Log) throws {
        var rows = log.rows(count)
        _ = rows.popLast()
        \(mend.macro)
        \(mend.beside)
      }
      func mended(_ log: Log) throws {
        try run { () throws in
          var rows = log.rows(count)
          _ = rows.popLast()
          \(mend.written)
          \(mend.mended)
        }
      }
      let (one, other) = (Log(), Log())
      withKnownIssue(isIntermittent: true) { try written(one) }
      withKnownIssue(isIntermittent: true) { try mended(other) }
      print("mend \(number) of \\(count) rows:", one.said == other.said && !one.isEmpty ? "the same" : "\\(one.said) and \\(other.said)")
    }
    """
  }
  return """
    import Testing

    final class Log {
      private(set) var said: [String] = []
      var isEmpty: Bool { said.isEmpty }
      func say(_ what: String) { said.append(what) }
      func takes(_ what: String) -> Bool {
        say("takes \\(what)")
        return true
      }
      func rows(_ count: Int) -> [Row] { (0..<count).map { Row(number: $0, log: self) } }
    }
    struct Tag { let isOld: Bool }
    struct Row: CustomStringConvertible {
      let number: Int
      let log: Log
      var description: String { "row \\(number)" }
      var isOld: Bool {
        log.say("is \\(number) old")
        return number != 1
      }
      var isNew: Bool {
        log.say("is \\(number) new")
        return number == 1
      }
      var tags: [Tag] { [Tag(isOld: isOld)] }
    }
    func run(_ body: () throws -> Void) rethrows { try body() }
    func holds(_ truth: Bool) -> Bool { truth }
    func load(_ rows: [Row]) throws -> [Row] {
      rows.first?.log.say("load")
      return rows
    }
    func add(_ rows: inout [Row]) throws -> Int {
      let log = Log()
      rows.append(Row(number: 2, log: rows.first?.log ?? log))
      return rows.count
    }
    \(asked.joined(separator: "\n"))
    """
}
