import OneGate
import OneGateFixtures
import Testing

/// The fault of the compiler for which there is the rule closure-beside-a-macro, by the Swift of this machine: the second
/// closure of `take`'s is given the name of the copy that `#expect` makes of the first, whose code is run for it.
@Test func aClosureInAMacrosArgumentIsStillCompiledUnderAnothersName() throws {
  let said = try inFolder { package in
    try write(
      [
        "Package.swift": """
        // swift-tools-version: 6.2
        import PackageDescription

        let package = Package(name: "Kite", targets: [.testTarget(name: "KiteTests")])
        """,
        "Tests/KiteTests/KiteTests.swift": """
        import Testing

        @Test func twos() {
          func take(_ body: (Int) -> Void) { body(0) }
          take { one in
            #expect([1].filter { $0 == 1 } == [1])
            print("of 1 and 2 the twos are", [1, 2].filter { $0 == 2 })
          }
        }
        """,
      ], in: package)
    return try answer(["swift", "test"], in: package)
  }
  // either answer is the program's own: another output is no word on the fault
  let answers = ["of 1 and 2 the twos are [1]", "of 1 and 2 the twos are [2]"]
  let answered = try #require(answers.first { said.contains($0) }, "\(said)")
  #expect(
    answered == answers[0],
    """
    this machine's Swift compiles both closures, as swiftlang/swift#93626 is mended in it: take the rule closure-beside-a-macro away once each Swift that builds \
    a repository of OneGate's does, with Sources/OneGate/ClosuresOfMacros.swift, its case in SwiftRules.swift, its place \
    in README.md, its tests and this one
    """)
}
