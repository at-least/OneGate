import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// What a whole run of the clone at `folder` outside a container says that it stopped at, refused before its first part,
/// with `listed` as the private repositories GitHub gives. In a process of its own, as it sets a variable of the whole
/// process.
private func stopped(
  in folder: String, listed: [PrivateRepository] = [], refusal: String
) throws -> WhereAGateStopped {
  let file = "\(folder)/../stopped"
  unsafe setenv(whereItStoppedVariable, file, 1)
  var said: [Line] = []
  let status = gateRun(
    ["test", "--all"], on: [.linux, .macOS], repository: folder, inAContainer: false,
    say: { said.append($0) }, privateRepositories: { listed },
    parts: { [Part("src") { (_) throws(PartStopped) in }] })
  try #require(status == 1, "\(said)")
  try #require("\(said)".contains(refusal), "\(said)")
  return try WhereAGateStopped.read(from: file)
}

/// A clone whose origin, by its address, is on GitHub and holds its first commit, `files`.
private func withCloneOfGitHubs(
  _ files: [String: String], _ work: (String) throws -> Void
) throws {
  try inRepository(files) { folder in
    try git(["remote", "add", "origin", "git@github.com:owner/app.git"], in: folder)
    // no test asks GitHub
    try git(["config", "core.sshCommand", "false"], in: folder)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try work(folder)
  }
}

private let workflow = [gateWorkflow: gateWorkflowToWrite]

// Each look is told by its own name: a note says which refused, and nobody reads it on the machine that ran the gate.

@Test func aRefusalForGitHubsWorkflowIsToldAsThatLook() async {
  await #expect(processExitsWith: .success) {
    try withCloneOfGitHubs(["src/a": "1"]) { folder in
      let at = try stopped(in: folder, refusal: "it has no \(gateWorkflow)")
      try #require(at == .look(.workflow))
    }
  }
}

@Test func aRefusalForAPrivateRepositorysNameIsToldAsThatLook() async {
  await #expect(processExitsWith: .success) {
    try withCloneOfGitHubs(workflow) { folder in
      try write(["notes.md": "as kite says\n"], in: folder)
      let at = try stopped(
        in: folder, listed: ["owner/kite"], refusal: "notes.md:1, not committed: kite")
      try #require(at == .look(.keysAndPrivateNames))
    }
  }
}

@Test func aRefusalForAPlansReviewIsToldAsThatLook() async {
  await #expect(processExitsWith: .success) {
    try withCloneOfGitHubs(workflow) { folder in
      try write(["plans/20261218-a.md": "# A\n", "src/a.swift": "let a = 1\n"], in: folder)
      let at = try stopped(in: folder, refusal: "plans/20261218-a.md is not committed")
      try #require(at == .look(.planReviews))
    }
  }
}

@Test func aRefusalForACommitsTrailersIsToldAsThatLook() async {
  await #expect(processExitsWith: .success) {
    try withCloneOfGitHubs(workflow) { folder in
      try git(["commit", "--quiet", "--allow-empty", "--message", "No trailer"], in: folder)
      let at = try stopped(in: folder, refusal: "git reads no Gate: and Untested: trailer")
      try #require(at == .look(.trailers))
    }
  }
}

/// Held in the container alone it would come after the image's build and the fetch of the packages read with a key, whose
/// failure is told as the machine's. This repository has no Dockerfile, which is refused as the container is begun.
@Test func aRefusalForPinsOfAnotherManifestIsToldBeforeTheContainerIsBegun() async {
  await #expect(processExitsWith: .success) {
    let stale = #"{"originHash": "00", "pins": [], "version": 3}"#
    let files = ["Package.swift": "// swift-tools-version: 6.2\n", "Package.resolved": stale]
    try withCloneOfGitHubs(files.merging(workflow) { $1 }) { folder in
      let at = try stopped(in: folder, refusal: "Package.resolved: its originHash is 00…")
      try #require(at == .look(.standard))
    }
  }
}

/// A step of a container's may delete the home folder's files, that of the gate's end among them: the step is told all the
/// same, and where nothing can be written the run ends as it would, and says so.
@Test func theStepThatFailedIsToldThoughTheFolderOfItsFileIsGone() async {
  await #expect(processExitsWith: .success) {
    try inRepository(["a": "1"]) { folder in
      let part = Part("p") { (steps) throws(PartStopped) in
        try steps.step("unit") { throw Refused("no") }
      }
      func ran(sayingItIn file: String) throws -> [Line] {
        unsafe setenv(whereItStoppedVariable, file, 1)
        var said: [Line] = []
        let status = runGate([part], repository: folder, run: .all) { said.append($0) }
        try #require(status == 1, "\(said)")
        try #require(said.last == .failed("gate: failed at p/unit"), "\(said)")
        return said
      }
      let gone = "\(folder)/../gone/stopped"
      _ = try ran(sayingItIn: gone)
      let read = try WhereAGateStopped.read(from: gone)
      try #require(read == .parts(["failed at p/unit"]))
      // no folder can be made in a file
      let said = "\(try ran(sayingItIn: "\(folder)/a/stopped"))"
      try #require(
        said.contains("gate: where it stopped cannot be written for the program"), "\(said)")
    }
  }
}

@Test func aFileThatDoesNotSayWhereAGateStoppedIsRefusedWithWhatToLookFor() throws {
  try inFolder { folder in
    try write(["stopped": "a step's own words"], in: folder)
    let refused = #expect(throws: Refused.self) {
      try WhereAGateStopped.read(from: "\(folder)/stopped")
    }
    let said = "\(try #require(refused))"
    #expect(said.contains("look for a step that writes over it"), "\(said)")
    #expect(said.hasSuffix("It holds: a step's own words"), "\(said)")
  }
}
