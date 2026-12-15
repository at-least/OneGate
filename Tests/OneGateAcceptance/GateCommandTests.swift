import Foundation
import OneGate
import OneGateFixtures
import Testing

/// This checkout, whose bin/gate and OneGate a repository's gate uses here as it would from a tag.
private let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().path
/// The fixture names the checkout by a link beside its gate, ignored, as the checkout's own path (a Mac's copy is deep)
/// would make the manifest's line longer than the standard's layout takes.
private let link = "onegate"

@Test func gateBuildsTheRepositorysGateAndRunsItFromItsRootWithTheWordsGiven() throws {
  try inRepository([
    ".gitignore": ".build/\n/\(link)\n",
    "src/a": "1",
    "Gate/Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let strict: [SwiftSetting] = [
      .treatAllWarnings(as: .error), .enableUpcomingFeature("ExistentialAny"),
      .enableUpcomingFeature("MemberImportVisibility"),
      .enableUpcomingFeature("InternalImportsByDefault"), .strictMemorySafety(),
    ]

    let package = Package(
      name: "Gate", platforms: [.macOS(.v26)],
      dependencies: [.package(path: "../\(link)")],
      targets: [
        .executableTarget(
          name: "gate", dependencies: [.product(name: "OneGate", package: "\(link)")],
          swiftSettings: strict),
        .testTarget(name: "GateTests", swiftSettings: strict),
      ])

    """,
    "Gate/Sources/gate/main.swift": """
    import OneGate

    let unit = Part("src") { (steps) throws(PartStopped) in try steps.step("unit", reads: ["src"]) {} }
    gateMain(
      on: [.linux, .macOS],
      test: TestCommand { _ in [unit] },
      commands: [
        Command("smoke", flags: ["--in-debian"]) { _, flags in
          say(.passed("smoke \\(flags["--in-debian"])"))
        }
      ])

    """,
    "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
  ]) { folder in
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/\(link)", withDestinationPath: checkout)
    let gate = "\(checkout)/bin/gate"
    // from a folder below the root, and from a git hook, whose GIT_DIR names the repository another way
    let smoke = try attempt(
      [gate, "smoke", "--in-debian"], in: "\(folder)/src",
      environment: ["GIT_DIR": "\(folder)/.git"])
    #expect(smoke.end == .exited(0))
    #expect(smoke.text.hasSuffix("smoke true"))
    let usage = try attempt([gate, "smok"], in: folder)
    #expect(usage.end == .exited(1))
    // its version is told in RunTests
    #expect(usage.text.contains("gate: the gate has no command smok with the OneGate it pins, "))
    #expect(
      usage.text.hasSuffix(
        "that version in Gate/Package.swift: the gate's commands are gate test [--all [--give-way] [--note]], gate format, "
          + "gate passed [<commit>], gate reads [--give-way], gate simulator <device> <newest|version> -- <program> <words, one holding {udid}>, gate systems, gate smoke "
          + "[--in-debian]"
      ))
    let all = try attempt([gate, "test", "--all"], in: folder)
    #expect(all.end == .exited(0), "\(all.text)")
    #expect(all.text.contains("gate: the files meet the standard"))
    #expect(all.text.contains("gate: its own tests passed"))
    #expect(all.text.contains("src: unit passed"))
  }
}

@Test func aBuildThatFailsAndSaysNothingIsSaid() throws {
  try inRepository(["Gate/Package.swift": "", "bin/swift": "#!/bin/sh\nexit 137\n"]) { folder in
    try run(["chmod", "+x", "\(folder)/bin/swift"])
    let path = "\(folder)/bin:/usr/bin:/bin"
    let (end, text) = try attempt(
      ["\(checkout)/bin/gate", "test"], in: folder, environment: ["PATH": path])
    #expect(end == .exited(137))
    #expect(text.contains("gate: swift build ended with 137 and said nothing"))
  }
}

@Test func gateOutsideARepositoryWithAGateIsRefusedWithWhatAGateIs() throws {
  let gate = "\(checkout)/bin/gate"
  try inRepository(["a": "a"]) { folder in
    let refused = try attempt([gate, "test"], in: folder)
    #expect(refused.end == .exited(1))
    #expect(
      refused.text
        == "gate: \(try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)) holds no Gate/Package.swift: a "
        + "repository's gate is a Swift package on OneGate at Gate/")
  }
}
