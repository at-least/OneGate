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
  "Foundation.Host.current().name", "Host.current().localizedName",
  "ProcessInfo\n  .processInfo\n  .hostName",
])
func theMachinesNameAskedOfFoundationIsFound(read: String) throws {
  let one = try #require(found(in: "let a = \(read)").first)
  #expect(one.contains(":\(read.contains("\n") ? 3 : 1): "))
  #expect(one.contains("nil on Linux") == read.hasSuffix("localizedName"))
  #expect(one.contains("write [shortHostName()] in") == read.hasSuffix("names"))
}

@Test(arguments: [
  "server.hostName", "request.processInfo.hostName", "Host.current().addresses",
  "Host.current().address",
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

@Test(arguments: [
  "struct A { static let host = ProcessInfo.processInfo.hostName }",
  "func f(_ host: String = Host.current().name ?? \"mac\") {}",
  "@Test(arguments: [ProcessInfo.processInfo.hostName]) func f(_ host: String) {}",
])
func theNameInATestIsTakenOutOfWhatNoErrorLeaves(text: String) {
  let told =
    "fix: take it out of here, where no error can leave, and give this the name as a value from the function that uses it, "
    + "one that throws: let shortName = try shortHostName() there, with import Foundation and once in the target func "
    + "shortHostName() throws -> String {"
  #expect(found(in: text, of: "Tests/ATests/A.swift").first?.contains(told) == true)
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
