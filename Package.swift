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
  targets: [
    .target(name: "OneGate", swiftSettings: strict),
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
