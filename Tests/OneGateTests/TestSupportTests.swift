import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let stops =
  "public func fly(_ kite: Int?) -> Int {\n  guard let kite else { fatalError(\"no kite\") }\n  return kite\n}\n"

private func manifest(_ products: String, _ targets: String) -> String {
  """
  // swift-tools-version: 6.2
  import PackageDescription

  let package = Package(
    name: "Kites", products: [\(products)],
    targets: [\(targets)])

  """
}

private func found(in files: [String: String]) throws -> [String] {
  try inRepository(files) { folder in
    try whatTheSwiftRulesFind(
      [.noCrashInTestSupport], in: files.keys.filter { $0.hasSuffix(".swift") }.sorted(),
      repository: folder, builtOnMacOS: false
    ).findings
  }
}

@Test func aStopInATargetThatTestsAloneAreBuiltOfIsFound() throws {
  let found = try found(in: [
    "app/Package.swift": manifest(
      ".library(name: \"KitesForTests\", targets: [\"Published\"])",
      """
      .target(name: "Kites"), .target(name: "Support", dependencies: ["Deeper", "Kites"]), .target(name: "Deeper"),
      .target(name: "Published"), .target(name: "Alone"), .target(name: "OfAProgram"),
      .executableTarget(name: "kite", dependencies: ["Kites", "OfAProgram"], path: "Tests/Program"),
      .testTarget(
        name: "KitesTests", dependencies: ["Kites", "Support", "Published", "OfAProgram", "kite"]),
      """),
    "app/Sources/Kites/a.swift": stops, "app/Sources/Support/a.swift": stops,
    "app/Sources/Support/b.swift": "import Testing\n\(stops)",
    "app/Sources/Support/c.swift": "// a fatalError would end the test\npublic let one = 1\n",
    "app/Sources/Deeper/in/a.swift": stops, "app/Sources/Published/a.swift": stops,
    "app/Sources/Alone/a.swift": stops, "app/Sources/OfAProgram/a.swift": stops,
    "app/Tests/Program/main.swift": "fatalError(\"it is to end\")\n",
    "app/Tests/KitesTests/a.swift": stops, "outside.swift": stops,
  ])
  #expect(
    found
      == ["Deeper/in", "Support"].map { place in
        "app/Sources/\(place)/a.swift:2: fatalError(…) ends the test process, and with it every other test's result, as tests "
          + "alone depend on this file's target, \(place.prefix { $0 != "/" }) [no-crash-in-test-support]\n  fix: write "
          + "throw WrongInATest(description: \"no kite\") in place of it, in a function that throws, which the test calls by "
          + "try, and once in the target struct WrongInATest: Error, CustomStringConvertible { let description: String }"
      })
}

/// What is tested there has tests alone depend on it as well.
@Test func aPackageThatGivesNothingIsPassedOver() throws {
  let found = try found(in: [
    "Package.swift": manifest(
      "", ".target(name: \"Kites\"), .testTarget(name: \"KitesTests\", dependencies: [\"Kites\"])"),
    "Sources/Kites/a.swift": stops, "Tests/KitesTests/a.swift": "import Testing\n",
  ])
  #expect(found == [])
}

/// A package whose code names none is not asked of SwiftPM, which here would refuse its manifest.
@Test func aPackageWithNoStopIsNotDescribed() throws {
  #expect(try found(in: ["Package.swift": "torn", "Sources/A/a.swift": "let a = 1\n"]) == [])
}

/// What a protocol wants not to throw has no way to.
@Test(arguments: [
  ("struct A: Flies { var height: Int { fatalError(\"a\") } }", false),
  ("extension A { func fly() { fatalError(\"a\") } }", false),
  ("struct A: Flies { func fly() throws { fatalError(\"a\") } }", true),
  ("struct A { func fly() { fatalError(\"a\") } }", true),
  ("func fly() { fatalError(\"a\") }", true),
])
func aStopThatMayHaveToStandIsPassedOver(text: String, isFound: Bool) {
  let found = swiftFindings(
    in: "\(text)\n", of: "Sources/Support/a.swift", builtOnMacOS: false,
    by: [.noCrashInTestSupport], onlyTestsDependOn: "Support")
  #expect(found.count == (isFound ? 1 : 0))
}

/// One rule's mend is no finding of the other.
@Test func anAssertInTestSupportThrows() {
  let found = swiftFindings(
    in: "func f(_ n: Int) throws { assert(n > 0, \"no kite\") }\n", of: "Sources/Support/a.swift",
    builtOnMacOS: false, by: [.noAssert], onlyTestsDependOn: "Support")
  #expect(
    found.first?.contains(
      "write guard n > 0 else { throw WrongInATest(description: \"no kite\") }, in a function that throws"
    ) == true,
    "\(found)")
}

@Test func theErrorThatTheMendThrowsIsSaidWhole() throws {
  let finding = try #require(
    swiftFindings(
      in: stops, of: "Sources/Support/a.swift", builtOnMacOS: false, by: [.noCrashInTestSupport],
      onlyTestsDependOn: "Support"
    ).first)
  let said = try #require(
    finding.firstMatch(of: /fix: write (.*) in place of it, .* once in the target (.*)$/)
  ).output
  let mended = stops.replacing("-> Int", with: "throws -> Int")
    .replacing("fatalError(\"no kite\")", with: said.1)
  try inFolder { folder in
    let program = "\(said.2)\n\(mended)do { print(try fly(nil)) } catch { print(error) }\n"
    try write(["main.swift": program], in: folder)
    try buildByTheStandard(in: folder)
    #expect(try answer(["\(folder)/main"], in: folder) == "no kite")
  }
}
