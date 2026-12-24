import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private let unit = Part("unit") { (steps) throws(PartStopped) in
  try steps.step("a", reads: ["a"]) {}
}
private let android = Part("android") { (steps) throws(PartStopped) in
  try steps.step("b", reads: ["a"]) {}
}

/// `work` in a repository every part of which passed in a run of all.
private func passed(_ parts: [Part], _ work: (String) throws -> Void) throws {
  try inRepository(["a": "a"]) { folder in
    try #require(runGate(parts, repository: folder, run: .all) { _ in } == 0)
    try work(folder)
  }
}

/// What a release asks: a pass of every part, and no pass of fewer.
@Test func aPassIsOfThePartsThatRanTogetherAndOfNoFewer() throws {
  try passed([unit, android]) { repository in
    let whole = try recordedPass(of: [unit.name, android.name], repository: repository)
    #expect(whole?.leftToTheOtherSystem == [])
    #expect(try recordedPass(of: [unit.name], repository: repository) == nil)
  }
}

/// On Linux a whole run is in a container, whose Swift is its image's and may be another than the machine's. A Mac's run
/// is of the machine's own, so a pass of another Swift there is an older one's.
@Test func aPassOfAnotherSwiftCountsWhereAWholeRunIsInAContainer() throws {
  try passed([unit]) { folder in
    let repository = try Repository(holding: folder)
    let record = try repository.recordFile(of: try repository.writeTree().id)
    let kept = try String(contentsOfFile: record, encoding: .utf8)
    let other = kept.replacing(#/Swift [^,]+/#, with: "Swift 0.1")
    try other.write(toFile: record, atomically: true, encoding: .utf8)
    let pass = try recordedPass(of: [unit.name], repository: folder)
    #expect((pass != nil) == (GateSystem.current == .linux), "\(other)")
    #expect(pass.map { $0.on.contains(", Swift 0.1, OneGate ") } != false, "\(other)")
    // and of another program none
    try other.replacing(#/\([0-9a-f]{12}\)/#, with: "(000000000000)")
      .write(toFile: record, atomically: true, encoding: .utf8)
    #expect(try recordedPass(of: [unit.name], repository: folder) == nil)
  }
}

/// Else a release asked on Linux would take the app, which only macOS runs, as passed.
@Test func aPassNamesThePartOrTheStepItLeftToTheOtherSystem() throws {
  let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux
  let app = Part("app", on: other) { _ in }
  let site = Part("site") { (steps) throws(PartStopped) in try steps.step("screens", on: other) {} }
  for (parts, left) in [([unit, app], ["app"]), ([unit, site, app], ["site/screens", "app"])] {
    try passed(parts) { repository in
      let pass = try recordedPass(of: parts.map(\.name), repository: repository)
      #expect(pass?.leftToTheOtherSystem == left)
    }
  }
}
