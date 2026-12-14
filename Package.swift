// swift-tools-version: 6.2
// What a repository's gate is made of: its parts, whose checks end the gate and whose test steps all run, the
// programs they start, and the checks every project's gate shares.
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
    // a gate a test interrupts: a signal to the test process would end every test under way
    .executableTarget(
      name: "interrupted-gate", dependencies: ["OneGate"], path: "Tests/InterruptedGate",
      swiftSettings: strict),
    // the repositories the tests gate, made through git and OneGate's own programs
    .target(
      name: "OneGateFixtures", dependencies: ["OneGate"], path: "Tests/Fixtures",
      swiftSettings: strict),
    // what a gate sees: OneGate's public names alone, which make test holds it to
    .testTarget(
      name: "OneGateAcceptance", dependencies: ["OneGate", "OneGateFixtures", "interrupted-gate"],
      swiftSettings: strict),
    .testTarget(
      name: "OneGateTests", dependencies: ["OneGate", "OneGateFixtures"], swiftSettings: strict),
  ]
)
