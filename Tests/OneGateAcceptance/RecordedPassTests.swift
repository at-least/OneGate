import Foundation
import OneGate
import Testing

private let unit = Part("unit") { (steps) throws(PartStopped) in
  try steps.step("a", reads: ["a"]) {}
}
private let android = Part("android") { (steps) throws(PartStopped) in
  try steps.step("b", reads: ["a"]) {}
}

/// What a gate's release check reads: a pass of every part its release names, and no pass of fewer.
@Test func aPassRecordedForATestIsReadAsAGatesRunOfAllRecordsIt() throws {
  try withRecordedPass(of: [unit, android]) { (repository: String) throws in
    let whole = try recordedPass(of: [unit.name, android.name], repository: repository)
    #expect(whole?.leftToTheOtherSystem == [])
    #expect(try recordedPass(of: [unit.name], repository: repository) == nil)
  }
}

@Test func aCommitsPassIsReadForItsTreeWhateverTheFilesAreNow() throws {
  try withRecordedPass(of: [unit], files: ["a": "1\n"]) { repository in
    try Data("2\n".utf8).write(to: URL(fileURLWithPath: "\(repository)/a"))
    #expect(try recordedPass(of: ["unit"], repository: repository) == nil)
    #expect(try recordedPass(of: ["unit"], repository: repository, commit: "HEAD") != nil)
    #expect {
      try recordedPass(of: ["unit"], repository: repository, commit: "nonesuch")
    } throws: {
      // the repository's root as git resolves it, a link of the temporary folder followed on macOS
      "\($0)".hasPrefix("nonesuch names no commit of ")
        && "\($0)".hasSuffix(": give a commit's name or hash")
    }
  }
}

/// Else a release asked on Linux would take the app, which only macOS runs, as passed.
@Test func aPassNamesThePartOrTheStepItLeftToTheOtherSystem() throws {
  let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux
  let app = Part("app", on: other) { _ in }
  let site = Part("site") { (steps) throws(PartStopped) in try steps.step("screens", on: other) {} }
  for (parts, left) in [([unit, app], ["app"]), ([unit, site, app], ["site/screens", "app"])] {
    try withRecordedPass(of: parts) { repository in
      let pass = try recordedPass(of: parts.map(\.name), repository: repository)
      #expect(pass?.leftToTheOtherSystem == left)
    }
  }
}

@Test func partsThatFailRecordNoPassForATest() {
  let failing = Part("unit") { (steps) throws(PartStopped) in
    try steps.step("a", reads: ["a"]) { throw Refused("planted") }
  }
  #expect {
    try withRecordedPass(of: [failing]) { _ in }
  } throws: {
    "\($0)".hasSuffix("the parts given failed, so no pass is recorded: give parts that pass")
      && "\($0)".contains("planted")
  }
}
