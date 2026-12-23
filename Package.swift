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
  products: [.executable(name: "onegate", targets: ["onegate-command"])],
  dependencies: [
    // starts each program a gate runs, and ends it with every process it started; a library of the owner's, which
    // knows nothing of a gate
    .package(url: "https://github.com/at-least/process-runner.git", exact: "0.7.0"),
    // reads the Swift its own rules check, in the toolchain's version
    .package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "604.0.0"),
    // reads YAML (a project.yml, a gate.yml) by libyaml, the parser xcodegen reads a project.yml by; exact, as what it
    // reads is what the standard refuses
    .package(url: "https://github.com/jpsim/Yams.git", exact: "6.4.1"),
  ],
  targets: [
    .target(
      name: "OneGate",
      dependencies: [
        .product(name: "ProcessRunner", package: "process-runner"),
        .product(name: "SwiftParser", package: "swift-syntax"),
        .product(name: "SwiftSyntax", package: "swift-syntax"),
        .product(name: "Yams", package: "Yams"),
      ], swiftSettings: strict),
    // what runs onegate test --all for every repository of a machine, by `onegate test-main`
    .target(name: "OneGateBackground", dependencies: ["OneGate"], swiftSettings: strict),
    // the program onegate, which runs a repository's onegate.json; the target is not named onegate, as beside the
    // library's OneGate that differs by case alone, and macOS's default build system then does not find the library
    .executableTarget(
      name: "onegate-command", dependencies: ["OneGate", "OneGateBackground"], swiftSettings: strict
    ),
    // a gate a test interrupts: a signal to the test process would end every test under way
    .executableTarget(
      name: "interrupted-gate", dependencies: ["OneGate"], path: "Tests/InterruptedGate",
      swiftSettings: strict),
    .target(
      name: "OneGateFixtures", dependencies: ["OneGate"], path: "Tests/Fixtures",
      swiftSettings: strict),
    .testTarget(
      name: "OneGateAcceptance",
      dependencies: ["OneGate", "OneGateFixtures", "interrupted-gate", "onegate-command"],
      swiftSettings: strict),
    .testTarget(
      name: "OneGateBackgroundTests",
      dependencies: ["OneGate", "OneGateBackground", "OneGateFixtures"], swiftSettings: strict),
    .testTarget(
      name: "OneGateTests",
      dependencies: [
        "OneGate", "OneGateFixtures", "onegate-command",
        .product(name: "ProcessRunner", package: "process-runner"),
        .product(name: "Yams", package: "Yams"),
      ],
      swiftSettings: strict),
  ]
)
