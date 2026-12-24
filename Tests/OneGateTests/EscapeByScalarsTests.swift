import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private struct Finding: Equatable {
  let line: String
  let what: String
  let fix: String
}

/// What the rule alone finds in the text.
private func found(in text: String) -> [Finding] {
  swiftFindings(in: text, of: "A.swift", builtOnMacOS: false, by: [.escapeByScalars]).map {
    let lines = $0.split(separator: "\n", maxSplits: 1)
    return Finding(
      line: String(lines[0].split(separator: ":")[1]), what: String(lines[0]),
      fix: lines.count > 1 ? String(lines[1]) : "")
  }
}

/// The calls that take a text's place, as the finding prints them.
private func mended(_ call: String) throws -> String {
  let one = try #require(found(in: "let a = text\(call)\n").first)
  return String(try #require(one.fix.firstMatch(of: /fix: write (.*) in its place/)).output.1)
}

private func split(_ quote: String, _ replacement: String) -> String {
  ".unicodeScalars.split(separator: \(quote), omittingEmptySubsequences: false).map(String.init)"
    + ".joined(\(replacement.isEmpty ? "" : "separator: \(replacement)"))"
}

@Test(arguments: [
  (#".replacing("'", with: "'\\''")"#, split(#""'""#, #""'\\''""#)),
  (#".replacing("'", with: other)"#, split(#""'""#, "other")),
  (#".replacing("'", with: "")"#, split(#""'""#, "")),
  (#".replacingOccurrences(of: "\"", with: "\"\"")"#, split(#""\"""#, #""\"\"""#)),
  (#".replacingOccurrences(of: "\"", with: "", options: [])"#, split(#""\"""#, "")),
  // each way a literal is written, and each quote
  (##".replacing(#"""#, with: x)"##, split(#""\"""#, "x")),
  (#".replacing("\u{27}", with: x)"#, split(#""'""#, "x")),
  (#".replacing("\\", with: x)"#, split(#""\\""#, "x")),
  (##".replacing(#"\"#, with: x)"##, split(#""\\""#, "x")),
  (".replacing(\"`\", with: x)", split("\"`\"", "x")),
  (".replacing(\"\"\"\n'\n\"\"\", with: x)", split(#""'""#, "x")),
  // in a row: all of it from the first quote to the last, in its order
  (
    #".replacing("\\", with: "\\\\").replacing("'", with: "\\'")"#,
    split(#""\\""#, #""\\\\""#) + split(#""'""#, #""\\'""#)
  ),
  (
    #".replacing("a", with: "b").replacing("\\", with: "\\\\").replacing("\n", with: "\\n").replacingOccurrences(of: "\"", with: "\\\"").replacing("\t", with: "\\t")"#,
    split(#""\\""#, #""\\\\""#) + #".replacing("\n", with: "\\n")"# + split(#""\"""#, #""\\\"""#)
  ),
])
func aQuoteReplacedByCharactersIsFoundWithItsMend(call: String, mend: String) throws {
  #expect(try mended(call) == mend)
}

@Test(arguments: [
  // of several characters, of another, and of a quote with its mark
  #"text.replacing("\"build\"", with: "x")"#, #"text.replacing("a", with: "'")"#,
  #"text.replacing("'\u{301}", with: "x")"#, #"text.replacing("", with: "'")"#,
  #"text.replacing("\(quote)", with: "x")"#, "text.replacing(quote, with: x)",
  #"text.unicodeScalars.replacing("'".unicodeScalars, with: "''".unicodeScalars)"#,
  // each of these finds the quote
  #"text.replacingOccurrences(of: "'", with: "''", options: .literal)"#,
  #"text.replacingOccurrences(of: "'", with: "''", options: [.regularExpression])"#,
  #"text.replacing(/'/.matchingSemantics(.unicodeScalar), with: "''")"#,
  // what README.md says is not seen
  #"text.replacingOccurrences(of: "'", with: "''", options: .backwards)"#,
  #"text.replacingOccurrences(of: "'", with: x, range: r)"#,
  #"text.replacing("'", with: x, maxReplacements: 2)"#,
  #"text.replacing("'", with: x, subrange: r)"#, #"text.replacing(/'/, with: x)"#,
  #"text.components(separatedBy: "'").joined(separator: "''")"#,
  #"text.split(separator: "'", omittingEmptySubsequences: false).joined(separator: "''")"#,
  #"text.map { $0 == "'" ? "'\\''" : String($0) }.joined()"#, #"text.contains("'")"#,
  #"text.replacing(["'"], with: ["'", "'"])"#,
])
func whatEscapesNoQuoteByCharactersIsPassedOver(expression: String) {
  #expect(found(in: "let a = \(expression)\n") == [])
}

@Test func theLineIsThatOfTheFirstCallOfTheRowAndEachIsToldOnce() {
  let found = found(
    in: """
      let a =
        text
        .replacing("a", with: "b")
        .replacing("\\\\", with: x)
        .replacing(
          "'",
          with: y)
      let b = "\\(text.replacing("'", with: text.replacing("\\"", with: "")))"
      """)
  #expect(found.map(\.line) == ["4", "8", "8"])
  #expect(
    found.first?.what.contains(
      #": .replacing("\\", with: x).replacing("'", with: y) looks for \ and ' by"#)
      == true, "\(found)")
}

private let aSubstringIsWanted = "Substring(…) around it where a Substring is wanted"

private func conditionBefore(on text: String) -> String {
  "; where a condition before it decides whether the text is quoted, that one is asked of \(text)unicodeScalars too, "
    + "where $0.isWhitespace is $0.properties.isWhitespace"
}

private let ofASubstring = "with Substring(…) around what is given to"

@Test(arguments: [
  (
    #"text.replace("'", with: "''")"#,
    "write text = text\(split(#""'""#, #""''""#)) in its place, \(ofASubstring) text where"
  ),
  (#"self.a[0].replace("'", with: "")"#, "write self.a[0] = self.a[0]\(split(#""'""#, "")) in its"),
  (#"replace("'", with: "")"#, "write self = \(split(#""'""#, "").dropFirst()) in its place"),
  (#"text?.replace("'", with: "")"#, "write text = text?\(split(#""'""#, "")) in its place"),
  (#"a?.b.replace("'", with: "")"#, "and the text unwrapped first, in an if let"),
  (#"_ = replacing("'", with: "")"#, "write \(split(#""'""#, "").dropFirst()) in its place"),
  (#"_ = text.replacing("'", with: x)"#, "in its place, with String(x) for x where that is a Sub"),
  (#"_ = text.replacing("'", with: "")"#, "in its place, with \(aSubstringIsWanted); where a cond"),
  // … is told of where something was cut, and not where the code has it
  (
    #"_ = text.replacing("'", with: "…")"#,
    #""…") in its place, with \#(aSubstringIsWanted); where"#
  ),
  (
    "text\n  .b.replace(\"'\", with: \"\")",
    "write … = ….unicodeScalars.split(separator: \"'\", omittingEmptySubsequences: false).map(String.init).joined() in "
      + "its place, with Substring(…) around what is given to … where that is a Substring, and what stands there now for "
      + "each …; where a condition before it decides whether the text is quoted, that one is asked of the text's "
      + "unicodeScalars too"
  ),
  // the condition that is asked before the call is not reached
  (#"_ = a.b.replacing("'", with: "")"#, conditionBefore(on: "a.b.")),
  (#"_ = replacing("'", with: "")"#, conditionBefore(on: "")),
  (
    "_ = text.replacing(\"'\", with: f {\n  1\n})",
    "separator: …) in its place, with String(…) for … where that is a Substring, and \(aSubstringIsWanted), and what stands there now for each …;"
  ),
])
func theMendIsWrittenForWhereTheCallStands(line: String, fix: String) throws {
  #expect(try #require(found(in: "\(line)\n").first).fix.contains(fix))
}

private func function(_ body: String, of type: String = "String") -> String {
  "func f(_ text: \(type)) -> String {\n  var out = \"\"\n\(body)\n  return out\n}\n"
}

/// A loop over what is seen to be a String, which writes an escape where its element is a quote.
@Test(arguments: [
  (#"for c in text { if c == "'" { out += "'\\''" } else { out.append(c) } }"#, "'"),
  (#"for c in text { if "'" == c { out += "'" + "\\'" + "'" } else { out.append(c) } }"#, "'"),
  (#"for c in text { if c == "\"" || c == "\\" { out += "\\" }; out.append(c) }"#, "\" and \\"),
  (
    #"for c in text { if c == "\"" { out += "\\" }; if c == "\\" { out += "\\" }; out.append(c) }"#,
    "\" and \\"
  ),
  (#"for c in text { if "\"\\".contains(c) { out.append("\\") }; out.append(c) }"#, "\" and \\"),
  (#"for c in text { if "\"\\".contains(c) { out += "\\\(c)" } }"#, "\" and \\"),
  (
    #"for c in text { switch c { case "\\": out += "\\\\"; case "\"": out += "\\\""; default: out.append(c) } }"#,
    "\\ and \""
  ),
])
func aLoopThatEscapesAQuoteByCharactersIsFound(body: String, quotes: String) throws {
  for type in ["String", "inout Substring", "some StringProtocol"] {
    let one = try #require(found(in: function(body, of: type)).first, "\(type)")
    #expect(one.line == "3")
    #expect(one.what.contains(" over text looks for \(quotes) by Characters"), "\(one)")
    #expect(one.fix.contains("fix: go over text.unicodeScalars in place of text, and"), "\(one)")
  }
  let own = body.replacing("text", with: "self")
  #expect(found(in: "extension String {\n  func f() { \(own) }\n}\n").count == 1)
  // of a type that is not written, and of a name declared twice, nothing is known
  for type in ["[Character]", "String.UnicodeScalarView", "T"] {
    #expect(found(in: function(body, of: type)) == [], "\(type)")
  }
  #expect(found(in: function("let text = text.unicodeScalars; \(body)")) == [])
  #expect(found(in: "struct A {\n  let text: String\n  func f() { \(body) }\n}\n") == [])
}

/// The whole of it, as an agent goes by its words: what of a loop over Characters is not so of one over scalars too.
@Test func theFindingOfALoopSaysAllThatIsToBeWritten() {
  let body = #"for c in text { if c == "'" { out += "'\\''" } else { out.append(c) } }"#
  #expect(
    found(in: function(body)) == [
      Finding(
        line: "3",
        what:
          "A.swift:3: the loop over text looks for ' by Characters, and one with a combining mark after it (U+0301) "
          + "is another Character: it is passed over, and what reads the text by bytes, a shell or a database, takes it "
          + "for a quote or a backslash of its own [escape-by-scalars]",
        fix:
          "  fix: go over text.unicodeScalars in place of text, and append c to a String named out by "
          + "out.unicodeScalars.append(c); String(c) stays as it is, a property of a Character is asked of Character(c) "
          + "or of c.properties, and what counts Characters is counted apart, over text"
          + conditionBefore(on: "text."))
    ])
}

/// Each reads quotes, or escapes them by scalars.
@Test(arguments: [
  #"for c in text.unicodeScalars { if c == "'" { out += "'\\''" } }"#,
  #"for c in text { if c == "'" { open.toggle() } }"#,
  #"for c in text { if c == "'" { throw Refused("a ' in \(text)") } }"#,
  #"for c in text { if c == "'" { tokens.append("'") } }"#,
  #"for c in text { if c == "\\" { out += "\\" } }"#,
  // a literal that is compared, looked for or printed
  #"for c in text { if c == "\"" { if previous != "\\" { open.toggle() } }; previous = c }"#,
  #"for c in text { switch c { case "'": if last == "\\" { n += 1 }; default: break } }"#,
  #"for c in text { if c == "'" { print("\\") } }"#,
  #"for c in text { if c == "'" { guard last != "\\" else { return "" }; n += 1 } }"#,
  #"for c in text { if c == "'" { isEscaped = last == "\\" } }"#,
  // what README.md says is not seen
  #"for c in text { if ["'"].contains(c) { out += "\\'" } }"#,
  #"for c in text { out += c == "'" ? "\\'" : String(c) }"#,
  #"for c in text { if c == "a" { out += "\\'" } }"#,
  #"for c in text { if other == "'" { out += "\\'" } }"#,
  #"for c in text { if c != "'" { out += "\\'" } }"#,
])
func aLoopThatEscapesNoQuoteByCharactersIsPassedOver(body: String) {
  #expect(found(in: function(body)) == [])
}

/// The texts a shell is to read back: a `'`, a `"` and a `\` with a mark after each, one at the end, two in a row.
private let texts = [
  "it's", "a'\u{301}; echo b; '", "'\u{301}'", "at the end'", "two''in a row",
  "a\"\u{301}b; echo c", "\\\u{301}\"\u{301}", "\\'\"", "\r\n'\"", "",
]

/// A way to quote a text for a shell, which breaks at `quote` where a mark stands after it.
private struct Quoting {
  let quote: String
  /// The body of a function of `text`.
  let before: String
  /// The same with what its finding says done.
  let mended: String

  /// `body` is given the call, or the statement, that its finding names, and then the one it says to write.
  init(_ quote: String, _ call: String, in body: (String) -> String) throws {
    self.quote = quote
    before = body(call)
    let finding = try #require(found(in: before + "\n").first)
    mended = body(
      String(try #require(finding.fix.firstMatch(of: /fix: write (.*?) in its place/)).output.1))
  }

  /// A loop over `text` that appends `c` to `out`, by the words of its finding.
  init(_ quote: String, loop: String) throws {
    self.quote = quote
    before = loop
    let finding = try #require(found(in: function(loop)).first)
    let said = try #require(
      finding.fix.firstMatch(
        of: /go over (\S+) in place of (\S+), and append (\S+) to a String named out by (\S+);/))
    let (source, text, element, append) = (
      String(said.output.1), String(said.output.2), String(said.output.3), String(said.output.4)
    )
    mended = loop.replacing("in \(text) ", with: "in \(source) ")
      .replacing("out.append(\(element))", with: append)
  }

  /// Whether a shell ends the quoted text at a quote of `text` that was not found.
  func breaks(_ text: String) -> Bool {
    text.unicodeScalars.split(separator: "\u{301}", omittingEmptySubsequences: false).dropLast()
      .contains { $0.last == quote.unicodeScalars.first }
  }
}

private func inSingleQuotes(_ text: String) -> String { "\"'\" + \(text) + \"'\"" }

private let single = #".replacing("'", with: "'\\''")"#
private let double = #".replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")"#

private func waysToQuote() throws -> [Quoting] {
  [
    try Quoting("'", single) { inSingleQuotes("text\($0)") },
    try Quoting("'", #".replacingOccurrences(of: "'", with: "'\\''")"#) {
      inSingleQuotes("text\($0)")
    },
    try Quoting("'", single) { inSingleQuotes("(Optional(text)?\($0) ?? \"\")") },
    try Quoting("'", single) { inSingleQuotes("text[...]\($0)") },
    try Quoting("'", #"own.replace("'", with: "'\\''")"#) {
      "var own = text; \($0); return \(inSingleQuotes("own"))"
    },
    try Quoting("\"", double) { "\"\\\"\" + text\($0) + \"\\\"\"" },
    // two places that a compiler may give up on for their time: a row in an interpolation in a ? : in a closure, and a
    // call after a ? : between two +
    try Quoting("\"", double) { call in
      #"[text].map { one in one.isEmpty ? "\"\"" : "\"\(one\#(call))\"" }.joined()"#
    },
    try Quoting("'", single) { inSingleQuotes("(text.isEmpty ? \"\" : \"\") + text\($0)") },
    try Quoting(
      "'",
      loop:
        #"var out = ""; for c in text { if c == "'" { out += "'\\''" } else { out.append(c) } }; return "'" + out + "'""#
    ),
    try Quoting(
      "\"",
      loop:
        #"var out = ""; for c in text { switch c { case "\"", "\\": out += "\\"; out.append(c); default: out.append(c) } }; return "\"" + out + "\"""#
    ),
  ]
}

/// A program that prints a command of a shell which prints a text of `texts`, quoted by a function: the two are given by
/// their numbers.
private func program(_ bodies: [String]) -> String {
  let list = texts.map { text in
    "\"" + text.unicodeScalars.map { "\\u{\(String($0.value, radix: 16))}" }.joined() + "\""
  }
  let functions = bodies.map { "{ (text: String) -> String in \($0) }" }
  return """
    let quoted: [(String) -> String] = [
      \(functions.joined(separator: ",\n  "))
    ]
    let texts = [\(list.joined(separator: ", "))]
    let numbers = CommandLine.arguments.dropFirst().compactMap { Int($0) }
    guard numbers.count == 2 else { fatalError("give the number of a function and that of a text") }
    print("printf '<%s>'", quoted[numbers[0]](texts[numbers[1]]))

    """
}

/// What a shell prints of each text by each function, each by itself, the program built with this repository's settings.
private func readBack(_ bodies: [String], after imported: String = "") throws -> [[String]] {
  try inFolder { folder in
    try write(["main.swift": imported + program(bodies)], in: folder)
    _ = try answer(
      [
        "swiftc", "-swift-version", "6", "-warnings-as-errors", "-strict-memory-safety",
        "-enable-upcoming-feature", "ExistentialAny", "-enable-upcoming-feature",
        "MemberImportVisibility", "-enable-upcoming-feature", "InternalImportsByDefault",
        "main.swift", "-o", "main",
      ], in: folder)
    return try atOnce(Array(bodies.indices)) { body in
      try texts.indices.map { text in
        let script = try answer(["\(folder)/main", "\(body)", "\(text)"], in: folder)
        return try attempt(["/bin/sh", "-c", script], in: folder).text
      }
    }
  }
}

/// Before the mend a text comes back changed where a mark stands after its quote, and as it was where none does. The
/// mend needs no Foundation, which `replacingOccurrences` does.
@Test func aShellReadsBackEachTextOnceItsQuotingIsMendedAsTheFindingSays() throws {
  let ways = try waysToQuote()
  let before = try readBack(ways.map(\.before), after: "import Foundation\n")
  let after = try readBack(ways.map(\.mended))
  for (number, way) in ways.enumerated() {
    for (at, text) in texts.enumerated() {
      let wanted = Array("<\(text)>".utf8)
      let isChanged = Array(before[number][at].utf8) != wanted
      #expect(isChanged == way.breaks(text), "\(way.before) of \(text.debugDescription)")
      #expect(Array(after[number][at].utf8) == wanted, "\(way.mended) of \(text.debugDescription)")
    }
  }
}
