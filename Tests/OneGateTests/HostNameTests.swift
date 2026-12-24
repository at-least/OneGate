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
  #expect(one.contains("write [try shortHostName()] in") == read.hasSuffix("names"))
}

@Test(arguments: [
  "server.hostName", "request.processInfo.hostName", "Host.current().addresses",
  "Host.current().address",
  "Kite.Host.current().name", "Host(name: \"a\").name", "try shortHostName()", "url.host()",
])
func anotherHostNameIsPassedOver(read: String) {
  #expect(found(in: "let a = \(read)") == [])
}

/// What `hostname -s` prints, cut from the kernel's name as `uname -n` has it, which every machine has.
@Test func theNameIsTheKernelsUpToItsFirstDot() throws {
  let name = try answer(["uname", "-n"]).split(separator: ".").first.map(String.init)
  #expect(try shortHostName() == name)
  let fix = try #require(found(in: "print(ProcessInfo.processInfo.hostName)").first)
  let said = try #require(
    fix.firstMatch(
      of: /write (.*) in place of (.*), with import Foundation and once in the program (.*)$/)
  ).output
  try inFolder { folder in
    let program = "import Foundation\n\(said.3)\nprint(\(said.1))\n"
    try write(["main.swift": program], in: folder)
    try buildByTheStandard(in: folder)
    #expect(try answer(["\(folder)/main"], in: folder) == name)
  }
}
