import OneGateFixtures
import Testing

@testable import OneGate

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
