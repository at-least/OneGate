import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func found(in text: String, of file: String = "Sources/A/A.swift") -> [String] {
  swiftFindings(in: "\(text)\n", of: file, builtOnMacOS: false, by: [.hostNameIsTheKernels])
}

@Test(arguments: [
  "ProcessInfo.processInfo.hostName", "ProcessInfo().hostName",
  "Foundation.ProcessInfo.processInfo.hostName", "Host.current().name", "Host.current().names",
  "Foundation.Host.current().name",
  "ProcessInfo\n  .processInfo\n  .hostName",
])
func theMachinesNameAskedOfFoundationIsFound(read: String) throws {
  let one = try #require(found(in: "let a = \(read)").first)
  #expect(one.contains(":\(read.contains("\n") ? 3 : 1): "))
  #expect(one.contains(": \(read.filter { !$0.isWhitespace }) asks the network"))
  #expect(one.contains("write [shortHostName()] in") == read.hasSuffix("names"))
}

@Test(arguments: [
  "server.hostName", "request.processInfo.hostName", "Host.current().addresses",
  "Host.current().address", "Host.current().localizedName",
  "Host.current().localizedName?.lowercased() ?? \"mac\"",
  "Kite.Host.current().name", "Host(name: \"a\").name", "shortHostName()", "url.host()",
])
func anotherHostNameIsPassedOver(read: String) {
  #expect(found(in: "let a = \(read)") == [])
}

private struct Mended {
  let text: String
  /// The function to copy.
  let function: String
}

/// The text with what its finding says done to it.
private func mended(
  _ text: String, of file: String, heldBy holder: (String) -> String = { $0 }
) throws -> Mended {
  let fix = try #require(found(in: holder(text), of: file).first)
  let said = try #require(
    fix.firstMatch(
      of:
        /write (.*?) in place of (.*?), (?:and (let .*?) before .*?)?with import .* once in the \w+ (.*? })(?:, which is .*)?$/
    )
  ).output
  let before = said.3.map { "\($0); " } ?? ""
  return Mended(text: before + text.replacing(said.2, with: said.1), function: String(said.4))
}

private let placesOfTheName = [
  "print(ProcessInfo.processInfo.hostName)", "print(\"\" + ProcessInfo.processInfo.hostName)",
  "print(Host.current().name ?? \"mac\")", "print(Host.current().name!)",
  "let first: String? = Host.current().name?.description; print(first ?? \"\")",
  "if let host = Host.current().name { print(host) }",
  "guard let host = Host.current().name, !host.isEmpty else { exit(1) }; print(host)",
  "let all: String? = Host.current().name; print(all ?? \"\")",
  "print(Host.current().names[0])", "print(Host.current().name?.lowercased() ?? \"mac\")",
  "let a: String? = nil; print(Host.current().name ?? a ?? \"x\")",
  "let a: String? = nil; let b = Host.current().name ?? a; if let b { print(b) }",
  "if let h = Host.current().name?.lowercased() { print(h) }",
  "[1].forEach { _ in print(ProcessInfo.processInfo.hostName) }",
]

/// What each shape prints, in a function of its own, once what its finding says is done, built by the standard's settings.
private func whatEachPrints(_ shapes: [String], in file: String) throws -> [String] {
  let mended = try shapes.map {
    try mended($0, of: file) { "func f() throws { \($0) }" }
  }
  let functions = mended.enumerated().map { "func f\($0)() throws { \($1.text) }\n" }.joined()
  let calls = mended.indices.map { "try f\($0)()" }.joined(separator: "; ")
  let program =
    "import Foundation\n\(try #require(mended.first).function)\n\(functions)"
    + "do { \(calls) } catch { print(error) }\n"
  try #require(
    swiftFindings(in: program, of: file, builtOnMacOS: true).filter {
      !$0.contains("[swift-testing]")
    } == [])
  return try inFolder { folder in
    try write(["main.swift": program], in: folder)
    try buildByTheStandard(in: folder)
    return try answer(["\(folder)/main"], in: folder).split(separator: "\n").map(String.init)
  }
}

/// The kernel's name cut here at its first dot, as `uname -n` has it, which every machine has.
private func kernelsName() throws -> String {
  try #require(try answer(["uname", "-n"]).split(separator: ".").first.map(String.init))
}

@Test func theNameIsTheKernelsUpToItsFirstDot() throws {
  let name = try kernelsName()
  #expect(shortHostName() == name)
  let shapes =
    placesOfTheName + [
      "struct A { static let host = ProcessInfo.processInfo.hostName }; print(A.host)",
      "func f(_ host: String = ProcessInfo().hostName) { print(host) }; f()",
    ]
  let printed = try whatEachPrints(shapes, in: "Sources/A/A.swift")
  #expect(printed.map { $0.lowercased() } == shapes.map { _ in name.lowercased() })
}

/// No stop is to be in a test, so the function to copy throws there, and the name is read by a statement of its own.
@Test func theNameInATestIsReadByAFunctionThatThrows() throws {
  let name = try kernelsName()
  let printed = try whatEachPrints(placesOfTheName, in: "Tests/ATests/A.swift")
  #expect(printed.map { $0.lowercased() } == placesOfTheName.map { _ in name.lowercased() })
}

/// Each as it stands once the name is read by `LET` before the statement that `RETURN` begins, in what now throws, and with
/// what the finding says of that statement. Without the marks it is what stood before.
private let placesInWhatGivesAValue: [(text: String, told: String)] = [
  ("func a() THROWS-> String { LET RETURN HOST }", "it, outside each closure, in the function"),
  ("var b: String { GET LET RETURN HOST END }", "it, outside"),
  ("var c: String { get THROWS{ LET RETURN \"a\" + HOST } }", "it, outside"),
  (
    "func d(_ n: Int) THROWS-> [String] { LET RETURN [n].map { _ in \"a\" + HOST } }",
    "it, outside"
  ),
  (
    "func e(_ n: Int) THROWS-> String { LET RETURN if n == 1 { HOST } else { \"b\" } }",
    "the whole if, outside"
  ),
  (
    "func f(_ n: Int) THROWS-> String { LET RETURN if n == 1 { \"b\" } else if n == 2 { switch n { case 2: HOST; "
      + "default: \"c\" } } else { \"d\" } }", "the whole if, outside"
  ),
  (
    "func g(_ n: Int) THROWS-> String { LET let a = switch n { case 1: HOST; default: \"b\" }; return a }",
    "the whole switch, outside"
  ),
  (
    "func h(_ n: Int) THROWS-> String { if n == 1 { LET return HOST } else { return \"b\" } }",
    "it, outside"
  ),
  (
    "func i(_ n: Int) THROWS-> [String] { LET RETURN [n].map { if $0 == 1 { HOST } else { \"b\" } } }",
    "it, outside"
  ),
  (
    "func n() THROWS-> String { LET RETURN if HOST == \"a\" { \"b\" } else { \"c\" } }",
    "it, outside"
  ),
  (
    "func o() THROWS-> String { LET if HOST == \"a\" { return \"b\" } else { return \"c\" } }",
    "it, outside"
  ),
  ("func j() THROWS { LET print(HOST) }", "it, outside"),
  ("func k(_ n: Int) THROWS { if n == 1 { LET print(HOST) } }", "it, outside"),
  ("func l() THROWS-> Void { LET print(HOST) }", "it, outside"),
  (
    "func m() THROWS-> String {\n#if DEBUG\n\"a\"\n#else\nLET RETURN HOST\n#endif\n}",
    "it, outside"
  ),
]

/// What gives a value by its only statement gives none once another stands before that, so the mend has a `return` too.
@Test func theNameThatIsTheValueOfABodyIsStillGivenBack() throws {
  func written(_ text: String, _ marks: [(String, String)]) -> String {
    marks.reduce(text) { $0.replacing($1.0, with: $1.1) }
  }
  let read = "ProcessInfo.processInfo.hostName"
  let file = "Tests/ATests/A.swift"
  for (text, told) in placesInWhatGivesAValue {
    let before = written(
      text,
      [("LET ", ""), ("RETURN ", ""), ("THROWS", ""), ("GET ", ""), (" END", ""), ("HOST", read)])
    let fix = try #require(found(in: before, of: file).first)
    #expect(fix.contains("before the statement that holds \(told)"), "\(fix)")
    let returns = fix.contains(", and return before that statement")
    #expect(returns == text.contains("RETURN"), "\(fix)")
    let throwsByAGetter = fix.contains("in the getter, which is written get throws { … }")
    #expect(throwsByAGetter == text.contains("var "), "\(fix)")
  }
  let bodies = placesInWhatGivesAValue.map { text, _ in
    written(
      text,
      [
        ("LET", "let shortName = try shortHostName();"), ("RETURN", "return"),
        ("HOST", "shortName"), ("THROWS", "throws "), ("GET", "get throws {"), ("END", "}"),
      ])
  }
  let function = try mended("print(\(read))", of: file) { "func f() { \($0) }" }.function
  try inFolder { folder in
    let text = "import Foundation\n\(function)\n\(bodies.joined(separator: "\n"))\n"
    try write(["a.swift": text], in: folder)
    try buildByTheStandard(
      ["a.swift"], options: ["-parse-as-library", "-emit-library"], in: folder)
  }
}

@Test(arguments: [
  "struct A { static let host = ProcessInfo.processInfo.hostName }",
  "func f(_ host: String = Host.current().name ?? \"mac\") {}",
  "@Test(arguments: [ProcessInfo.processInfo.hostName]) func f(_ host: String) {}",
  "struct A { var host: String { get { ProcessInfo.processInfo.hostName } set {} } }",
])
func theNameInATestIsTakenOutOfWhatNoErrorLeaves(text: String) {
  let told =
    "fix: take it out of here, where no error can leave, and give this the name as a value from the function that uses it, "
    + "one that throws: let shortName = try shortHostName() there, with import Foundation and once in the target func "
    + "shortHostName() throws -> String {"
  #expect(found(in: text, of: "Tests/ATests/A.swift").first?.contains(told) == true)
}

/// It has no function that uses it, and may end itself.
@Test func theNameInAProgramAmongTestsIsReadByTheFunctionThatStopsIt() throws {
  let shape = "print(ProcessInfo.processInfo.hostName)"
  for file in ["Tests/ServerForTests/main.swift", "Tests/kite.swift"] {
    let mended = try mended(shape, of: file)
    #expect(mended.text == "print(shortHostName())")
    #expect(mended.function.hasPrefix("func shortHostName() -> String {"))
    let program = "import Foundation\n\(mended.function)\n\(mended.text)\n"
    #expect(swiftFindings(in: program, of: file, builtOnMacOS: true) == [])
    let printed = try inFolder { folder in
      try write(["main.swift": program], in: folder)
      try buildByTheStandard(in: folder)
      return try answer(["\(folder)/main"], in: folder)
    }
    #expect(printed == (try kernelsName()))
  }
}

/// A `main()` that throws is what `entry-catches` names, so none is asked for.
@Test func theNameInAProgramWithATypeThatIsMainAmongTestsIsReadByTheFunctionThatStopsIt() throws {
  let shape =
    "@main struct Server { static func main() { print(ProcessInfo.processInfo.hostName) } }"
  let file = "Tests/ServerForTests/Server.swift"
  let mended = try mended(shape, of: file)
  #expect(mended.text == "@main struct Server { static func main() { print(shortHostName()) } }")
  let program = "import Foundation\n\(mended.function)\n\(mended.text)\n"
  #expect(swiftFindings(in: program, of: file, builtOnMacOS: true) == [])
  let printed = try inFolder { folder in
    try write(["Server.swift": program], in: folder)
    try buildByTheStandard(["Server.swift"], options: ["-parse-as-library"], in: folder)
    return try answer(["\(folder)/main"], in: folder)
  }
  #expect(printed == (try kernelsName()))
}

/// What a default names has to be as open as the function is.
@Test func aNameThatIsAnOpenDefaultIsReadByAFunctionAsOpen() throws {
  let shapes = [
    ("public func f(_ a: String = ProcessInfo.processInfo.hostName) {}", "public "),
    ("package func f(_ a: String = ProcessInfo.processInfo.hostName) {}", "package "),
    ("func f(_ a: String = ProcessInfo.processInfo.hostName) {}", ""),
    ("public func f() -> String { ProcessInfo.processInfo.hostName }", ""),
    ("open class A { open func f(_ a: String = ProcessInfo().hostName) {} }", "public "),
    ("public struct A { public init(_ a: String = ProcessInfo().hostName) {} }", "public "),
    ("public struct A { init(_ a: String = ProcessInfo().hostName) {} }", ""),
    (
      "public struct A {}; public extension A { init(_ a: String = ProcessInfo().hostName) {} }",
      "public "
    ),
    ("package enum A { case a(String = ProcessInfo().hostName) }", "package "),
  ]
  try inFolder { folder in
    for (shape, access) in shapes {
      let mended = try mended(shape, of: "Sources/A/A.swift")
      #expect(mended.function.hasPrefix("\(access)func shortHostName() -> String {"), "\(shape)")
      try write(["a.swift": "import Foundation\n\(mended.function)\n\(mended.text)\n"], in: folder)
      try buildByTheStandard(
        ["a.swift"], options: ["-parse-as-library", "-emit-library", "-package-name", "kites"],
        in: folder)
    }
  }
}
