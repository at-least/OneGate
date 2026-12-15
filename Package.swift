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
  products: [.library(name: "OneGate", targets: ["OneGate"])],
  dependencies: [
    // reads the Swift its own rules check, in the toolchain's version
    .package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "604.0.0")
  ],
  targets: [
    .target(
      name: "OneGate",
      dependencies: [
        .product(name: "SwiftParser", package: "swift-syntax"),
        .product(name: "SwiftSyntax", package: "swift-syntax"),
      ], swiftSettings: strict + [.treatWarning("ExplicitSendable", as: .error)]),
    // OneGate's own check of the standard, as it has no Gate/
    .executableTarget(name: "onegate-standard", dependencies: ["OneGate"], swiftSettings: strict),
    // a gate a test interrupts: a signal to the test process would end every test under way
    .executableTarget(
      name: "interrupted-gate", dependencies: ["OneGate"], path: "Tests/InterruptedGate",
      swiftSettings: strict),
    .target(
      name: "OneGateFixtures", dependencies: ["OneGate"], path: "Tests/Fixtures",
      swiftSettings: strict),
    .testTarget(
      name: "OneGateAcceptance", dependencies: ["OneGate", "OneGateFixtures", "interrupted-gate"],
      swiftSettings: strict),
    .testTarget(
      name: "OneGateTests", dependencies: ["OneGate", "OneGateFixtures"], swiftSettings: strict),
  ]
)
