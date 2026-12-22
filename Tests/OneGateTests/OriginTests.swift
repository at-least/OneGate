import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// A repository whose origin is on GitHub, and whose git connects to a folder of this machine in its place.
private func mirrored(_ work: (_ folder: String) throws -> Void) throws {
  try inRepository([gateWorkflowPath: "a: 1\n"]) { folder in
    try git(["remote", "add", "origin", "https://github.com/owner/app.git"], in: folder)
    try git(["config", "url./srv/mirror/.insteadOf", "https://github.com/"], in: folder)
    try work(folder)
  }
}

private let gateWorkflowPath = ".github/workflows/gate.yml"

/// An origin that git's config sends to a mirror is still the repository on GitHub its address names, so that a public
/// one is not taken for one off GitHub, whose private names pass.
@Test func anOriginSentToAMirrorIsNamedByItsConfiguredAddress() throws {
  try mirrored { folder in
    let connected = try gitAnswer(["remote", "get-url", "origin"], in: folder)
    #expect(connected == "/srv/mirror/owner/app.git")
    #expect(try configuredOrigin(of: folder) == "https://github.com/owner/app.git")
    #expect(try originOnGitHub(of: folder) == "owner/app")
    #expect(try reviewedName(of: folder) == "app")
  }
}

/// Both checks that ask GitHub which repositories are private ask it for a repository sent to a mirror.
@Test func theChecksOfPrivateRepositoriesHoldThroughAMirror() throws {
  try mirrored { folder in
    let workflow = #expect(throws: Refused.self) {
      try refuseAWorkflowOfAPrivateRepository(
        repository: folder, say: { _ in }, privateRepositories: { ["owner/app"] })
    }
    #expect(workflow?.description.contains("is of owner/app, a private repository") == true)
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["remote", "set-head", "origin", "main"], in: folder)
    try write(["notes.md": "as kite does\n"], in: folder)
    let names = #expect(throws: Refused.self) {
      try refuseNamesOfPrivateRepositories(
        repository: folder, say: { _ in }, privateRepositories: { ["owner/kite"] })
    }
    #expect(names?.description.contains("kite") == true)
  }
}

/// An address that git's config shortens is read as the one git makes of it; one elsewhere, or none, is off GitHub.
@Test func anOriginByAShortenedAddressIsOnGitHub() throws {
  try inRepository(["a": "a\n"]) { folder in
    #expect(try configuredOrigin(of: folder) == nil)
    #expect(try originOnGitHub(of: folder) == nil)
    let refused = #expect(throws: Refused.self) { try reviewedName(of: folder) }
    #expect(refused?.description.contains("has no origin") == true)
    try git(["remote", "add", "origin", "gh:owner/app"], in: folder)
    #expect(try originOnGitHub(of: folder) == nil)
    try git(["config", "url.https://github.com/.insteadOf", "gh:"], in: folder)
    #expect(try originOnGitHub(of: folder) == "owner/app")
  }
}

/// A program a test wrote starts though the file it wrote is still open for writing, as it is for a moment in a child
/// that another test forks.
@Test func aProgramATestWroteStartsWhileItsFileIsOpenForWriting() throws {
  try inFolder { folder in
    try write(["tool": "#!/bin/sh\necho started\n"], in: folder)
    let open = try #require(FileHandle(forWritingAtPath: "\(folder)/tool"))
    defer { try? open.close() }
    try makeExecutable("\(folder)/tool")
    #expect(try answer(["\(folder)/tool"]) == "started")
  }
}
