import Foundation
import OneGate
import Testing

/// A deploy's own test runs the real gate shipped: withRecordedPass's run keeps what its parts ship, and giveShipped
/// gives it, or refuses with the gate's own words.
@Test func aDeploysTestRunsGateShippedOnARecordedPass() throws {
  let parts = [
    Part("server") { (steps) throws(PartStopped) in
      let out = "\(steps.repository)/out"
      try steps.step("build", ships: Shipped(["out/server"], testedBy: "release-tests")) {
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try "the server".write(toFile: "\(out)/server", atomically: true, encoding: .utf8)
      }
      try steps.step("release-tests") {
        _ = try String(contentsOfFile: "\(out)/server", encoding: .utf8)
      }
    }
  ]
  let given = try withRecordedPass(of: parts, files: [".gitignore": "/out/\n", "a": "a\n"]) {
    folder in
    // inside the repository withRecordedPass makes, so gone with it
    let target = "\(folder)/deploy"
    return try giveShipped(into: target, repository: folder) { _ in }.map {
      try String(contentsOfFile: $0, encoding: .utf8)
    }
  }
  #expect(given == ["the server"])
  // the refusal a deploy relays, in the gate's own words
  let none = try withRecordedPass(of: [Part("unit") { _ in }]) { folder in
    do {
      try giveShipped(into: "\(folder)/deploy", repository: folder) { _ in }
      return ""
    } catch {
      return "\(error)"
    }
  }
  #expect(none.contains("no shipped file is kept for it"), "\(none)")
}
