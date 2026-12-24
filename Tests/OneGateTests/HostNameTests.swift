import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func found(in text: String) -> [String] {
  swiftFindings(
    in: "\(text)\n", of: "Sources/A/A.swift", builtOnMacOS: false, by: [.hostNameIsTheKernels])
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

/// Each place a name was read in, with what its finding says done to it, is built by the standard's settings and gives what
/// `hostname -s` prints, cut here from the kernel's name as `uname -n` has it, which every machine has.
@Test func theNameIsTheKernelsUpToItsFirstDot() throws {
  let name = try answer(["uname", "-n"]).split(separator: ".").first.map(String.init)
  #expect(shortHostName() == name)
  let shapes = [
    "print(ProcessInfo.processInfo.hostName)", "print(\"\" + ProcessInfo.processInfo.hostName)",
    "struct A { static let host = ProcessInfo.processInfo.hostName }; print(A.host)",
    "func f(_ host: String = ProcessInfo().hostName) { print(host) }; f()",
    "print(Host.current().localizedName ?? \"Mac\")", "print(Host.current().name!)",
    "let first: String? = Host.current().name?.description; print(first ?? \"\")",
    "if let host = Host.current().name { print(host) }",
    "guard let host = Host.current().localizedName, !host.isEmpty else { exit(1) }; print(host)",
    "let all: String? = Host.current().name; print(all ?? \"\")", "print(Host.current().names[0])",
  ]
  var function = ""
  let mended = try shapes.map { shape in
    let fix = try #require(found(in: shape).first)
    let said = try #require(
      fix.firstMatch(
        of: /write (.*) in place of (.*), with import Foundation and once in the program (.*)$/)
    ).output
    function = String(said.3)
    let mended = shape.replacing(said.2, with: said.1)
    #expect(found(in: mended) == [])
    return "do { \(mended) }"
  }
  try inFolder { folder in
    let program = "import Foundation\n\(function)\n\(mended.joined(separator: "\n"))\n"
    try write(["main.swift": program], in: folder)
    try buildByTheStandard(in: folder)
    let said = try answer(["\(folder)/main"], in: folder).split(separator: "\n").map(String.init)
    #expect(said == shapes.map { _ in name })
  }
}
