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
  name: "GateRun",
  platforms: [.macOS(.v26)],
  products: [.library(name: "GateRun", targets: ["GateRun"])],
  targets: [
    .target(name: "GateRun", swiftSettings: strict),
    // a gate a test interrupts: a signal to the test process would end every test under way
    .executableTarget(
      name: "interrupted-gate", dependencies: ["GateRun"], path: "Tests/InterruptedGate",
      swiftSettings: strict),
    .testTarget(
      name: "GateRunTests", dependencies: ["GateRun", "interrupted-gate"], swiftSettings: strict),
  ]
)
