import Foundation
import OneGate
import OneGateFixtures
import Testing

/// This checkout, whose bin/gate and OneGate a repository's gate uses here as it would from a tag.
private let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().path
/// SwiftPM names a package given by its path after its folder, which a copy of the checkout names its own way.
private let package = URL(fileURLWithPath: checkout).lastPathComponent

@Test func gateBuildsTheRepositorysGateAndRunsItFromItsRootWithTheWordsGiven() throws {
  try inRepository([
    ".gitignore": ".build/\n",
    "src/a": "1",
    "Gate/Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(
      name: "Gate", platforms: [.macOS(.v26)],
      dependencies: [.package(path: "\(checkout)")],
      targets: [
        .executableTarget(
          name: "gate", dependencies: [.product(name: "OneGate", package: "\(package)")]),
        .testTarget(name: "GateTests"),
      ])
    """,
    "Gate/Sources/gate/main.swift": """
    import OneGate

    let unit = Part("src") { (steps) throws(PartStopped) in try steps.step("unit", reads: ["src"]) {} }
    gateMain(
      test: TestCommand { _ in [unit] },
      commands: [
        Command("smoke", flags: ["--in-debian"]) { _, flags in say(.passed("smoke \\(flags["--in-debian"])")) }
      ])
    """,
    "Gate/Tests/GateTests/GateTests.swift": "import Testing\n\n@Test func checks() {}\n",
  ]) { folder in
    let gate = "\(checkout)/bin/gate"
    // from a folder below the root, and from a git hook, whose GIT_DIR names the repository another way
    let smoke = try attempt(
      [gate, "smoke", "--in-debian"], in: "\(folder)/src",
      environment: ["GIT_DIR": "\(folder)/.git"])
    #expect(smoke.end == .exited(0))
    #expect(smoke.text.hasSuffix("smoke true"))
    let usage = try attempt([gate, "smok"], in: folder)
    #expect(usage.end == .exited(1))
    #expect(
      usage.text.hasSuffix(
        "gate: the gate has no command smok: the gate's commands are gate test [--all], gate smoke [--in-debian]"
      ))
    let all = try attempt([gate, "test", "--all"], in: folder)
    #expect(all.end == .exited(0), "\(all.text)")
    #expect(all.text.contains("gate: its own tests passed"))
    #expect(all.text.contains("src: unit passed"))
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
