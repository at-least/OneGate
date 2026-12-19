// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [
  .treatAllWarnings(as: .error),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .strictMemorySafety(),
]

let package = Package(
  name: "OneGate",
  platforms: [.macOS(.v26)],
  products: [
    .library(name: "OneGate", targets: ["OneGate"]),
    .executable(name: "gate-launcher", targets: ["gate-launcher"]),
    .executable(name: "onegate-private-names", targets: ["onegate-private-names"]),
    .executable(name: "onegate", targets: ["onegate-command"]),
  ],
  dependencies: [
    // reads the Swift its own rules check, in the toolchain's version
    .package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "604.0.0"),
    // reads YAML (a project.yml, a gate.yml) by libyaml, the parser xcodegen reads a project.yml by; exact, as what it
    // reads is what the standard refuses
    .package(url: "https://github.com/jpsim/Yams.git", exact: "6.4.1"),
  ],
  targets: [
    // starts and ends programs, and knows nothing of a gate: it becomes a package of its own
    .target(
      name: "ProcessRunner", swiftSettings: strict + [.treatWarning("ExplicitSendable", as: .error)]
    ),
    .target(
      name: "OneGate",
      dependencies: [
        "ProcessRunner",
        .product(name: "SwiftParser", package: "swift-syntax"),
        .product(name: "SwiftSyntax", package: "swift-syntax"),
        .product(name: "Yams", package: "Yams"),
      ], swiftSettings: strict + [.treatWarning("ExplicitSendable", as: .error)]),
    // the gate launcher that builds and runs each repository's Gate/, and handles `gate test-main`; target name is
    // not "gate", as every repository's own Gate/Package.swift declares an executable target named "gate"
    .target(
      name: "GateLauncher", dependencies: ["OneGate", "OneGateBackground"], swiftSettings: strict),
    .executableTarget(name: "gate-launcher", dependencies: ["GateLauncher"], swiftSettings: strict),
    // the program onegate, which runs a repository's onegate.json; the target is not named onegate, as beside the
    // library's OneGate that differs by case alone, and macOS's default build system then does not find the library
    .executableTarget(
      name: "onegate-command", dependencies: ["GateLauncher", "OneGate"], swiftSettings: strict),
    // OneGate's own check of the standard, as it has no Gate/
    .executableTarget(name: "onegate-standard", dependencies: ["OneGate"], swiftSettings: strict),
    // what runs gate test --all for every repository of a machine, started by `gate test-main`
    .target(name: "OneGateBackground", dependencies: ["OneGate"], swiftSettings: strict),
    // one commit's message read for private repositories' names, for a hook right after the commit
    .executableTarget(
      name: "onegate-private-names", dependencies: ["OneGate"], swiftSettings: strict),
    // a gate a test interrupts: a signal to the test process would end every test under way
    .executableTarget(
      name: "interrupted-gate", dependencies: ["OneGate"], path: "Tests/InterruptedGate",
      swiftSettings: strict),
    .target(
      name: "OneGateFixtures", dependencies: ["OneGate"], path: "Tests/Fixtures",
      swiftSettings: strict),
    .testTarget(
      name: "GateLauncherTests",
      dependencies: ["GateLauncher", "OneGate", "OneGateFixtures"], swiftSettings: strict),
    .testTarget(
      name: "OneGateAcceptance",
      dependencies: [
        "OneGate", "OneGateFixtures", "gate-launcher", "interrupted-gate", "onegate-command",
      ],
      swiftSettings: strict),
    .testTarget(
      name: "OneGateBackgroundTests",
      dependencies: ["OneGate", "OneGateBackground", "OneGateFixtures"], swiftSettings: strict),
    .testTarget(
      name: "ProcessRunnerTests", dependencies: ["ProcessRunner"], swiftSettings: strict),
    .testTarget(
      name: "OneGateTests",
      dependencies: [
        "GateLauncher", "OneGate", "OneGateFixtures", .product(name: "Yams", package: "Yams"),
      ],
      swiftSettings: strict),
  ]
)
