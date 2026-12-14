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
    .testTarget(
      name: "OneGateTests", dependencies: ["OneGate", "interrupted-gate"], swiftSettings: strict),
  ]
)
