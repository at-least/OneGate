import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private let attribution = "Co-Authored-By: Claude <noreply@anthropic.com>"

/// A repository whose origin holds its first commit, then a commit of its own for each message, not pushed.
private func withUnpushed(_ messages: [String], _ work: (String) throws -> Void) throws {
  try inRepository(["README.md": "a\n"]) { folder in
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    for (number, message) in messages.enumerated() {
      try write(["file": "\(number)\n"], in: folder)
      try commit(message, in: folder)
    }
    try work(folder)
  }
}

private func refusal(_ folder: String) -> String? {
  do {
    try refuseMessagesWithoutTheirTrailers(repository: folder) { _ in }
    return nil
  } catch {
    return "\(error)"
  }
}

/// The trailers are read as git reads them: one last paragraph of trailers alone, a line that goes on starting with a
/// space.
@Test(arguments: [
  "Title\n\nBody.\n\nGate: swift test: 3 passed\nUntested: none\n\(attribution)",
  "Title\n\nGate: swift test: 3 passed, and the full gate\n  is left to make test\nUntested: none\n\(attribution)",
  "Title\n\nGate: swift test\nUntested: none",
  // a --- line ends no commit message, though git interpret-trailers --parse without --no-divider stops there
  "Title\n\nBody.\n---\nMore body.\n\nGate: a\nUntested: none\n\(attribution)",
])
func aMessageThatEndsWithItsTrailersPasses(message: String) throws {
  try withUnpushed([message]) { folder in
    #expect(refusal(folder) == nil)
  }
}

/// The shapes of messages whose Gate: and Untested: lines git reads as no trailers: a blank line before the attribution,
/// a paragraph of prose run into them, a trailer wrapped onto a line that starts with no space, and none at all.
@Test(arguments: [
  "Title\n\nBody.\n\nGate: a\nUntested: none\n\n\(attribution)",
  "Title\n\nBody that goes on.\nGate: a\nUntested: none\n\(attribution)",
  "Title\n\nGate: a long line\nwrapped\nUntested: none\n\(attribution)",
  "Title\n\nBody.",
  "Title\n\nBody.\n\nGate: a\nUntested: none\n---\n\(attribution)",
])
func aMessageWhoseTrailersGitDoesNotReadIsRefused(message: String) throws {
  try withUnpushed(["Good\n\nGate: a\nUntested: none", message]) { folder in
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    let said = try #require(refusal(folder))
    #expect(
      said.hasPrefix(
        "commit \(short) Title: git reads no Gate: and Untested: trailer in its message\n"),
      "\(said)")
    // the good one is not named
    #expect(!said.contains("Good"), "\(said)")
    #expect(said.contains("one last paragraph after a blank line"), "\(said)")
    #expect(
      said.contains("git interpret-trailers --parse --no-divider shows what git reads"), "\(said)")
  }
}

/// git writes a merge's message and a revert's with no trailers: the refusal says how to give each its own.
@Test func aMergeGitWritesIsRefusedWithHowToGiveItsMessage() throws {
  try withUnpushed(["Good\n\nGate: a\nUntested: none"]) { folder in
    try git(["checkout", "--quiet", "-b", "side", "HEAD~1"], in: folder)
    try write(["side": "1\n"], in: folder)
    try commit("Side\n\nGate: a\nUntested: none", in: folder)
    try git(["checkout", "--quiet", "-"], in: folder)
    try git(["merge", "--quiet", "--no-edit", "side"], in: folder)
    let short = try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder)
    let said = try #require(refusal(folder))
    #expect(said.hasPrefix("commit \(short) Merge branch 'side'"), "\(said)")
    #expect(
      said.hasSuffix(
        "a merge or a revert git writes has no trailers, so give it its message: git merge -m or -F, or git "
          + "revert --no-commit, then git commit -F"), "\(said)")
  }
}

/// One commit is said as one.
@Test func oneCommitIsSaidAsOne() throws {
  try withUnpushed(["Title\n\nGate: a\nUntested: none"]) { folder in
    var said: [Line] = []
    try refuseMessagesWithoutTheirTrailers(repository: folder) { said.append($0) }
    let line = try #require(said.first)
    guard case .passed(let text) = line else {
      Issue.record("\(line) is no pass")
      return
    }
    #expect(
      text.hasPrefix(
        "gate: the message of the 1 commit a push would publish ends with Gate: and Untested: trailers"
      ),
      "\(text)")
  }
}

/// One trailer of the two missing is named alone.
/// A branch of origin that holds a commit hides it from the gate, so the hook before the push asks of the commit alone.
@Test func oneCommitIsReadForItsTrailersWhateverOriginHolds() throws {
  try withUnpushed(["Of prose", "Title\n\nGate: a\nUntested: none"]) { folder in
    try git(["push", "--quiet", "origin", "HEAD:refs/heads/aside"], in: folder)
    #expect(refusal(folder) == nil)
    var passed: [String] = []
    func refused(_ words: String...) -> String? {
      do {
        try refuseACommitWithoutItsTrailers(words, in: folder) { passed.append("\($0)") }
        return nil
      } catch { return "\(error)" }
    }
    let found = refused("HEAD~1")
    #expect(
      found?.contains("Of prose: git reads no Gate: and Untested: trailer") == true,
      "\(found ?? "")")
    #expect(refused("HEAD") == nil)
    #expect(passed.count == 1)
    #expect(passed.first?.contains("ends with Gate: and Untested: trailers (") == true, "\(passed)")
    #expect(refused("nowhere")?.contains("nowhere names none of") == true)
    #expect(
      refused() == "onegate trailers takes one commit, and was given []: onegate trailers <commit>")
  }
}

@Test func theMissingTrailerIsNamed() throws {
  try withUnpushed(["Title\n\nGate: a\n\(attribution)"]) { folder in
    #expect(refusal(folder)?.contains("git reads no Untested: trailer") == true)
  }
}

/// A pushed commit is origin's, and a repository whose origin's branch is not fetched has nothing known to publish.
@Test func whatOriginHoldsOrWhereNoBranchIsFetchedIsNotRead() throws {
  try withUnpushed(["Title\n\nBody."]) { folder in
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    #expect(refusal(folder) == nil)
  }
  try inRepository(["README.md": "a\n"]) { folder in
    var said: [Line] = []
    try refuseMessagesWithoutTheirTrailers(repository: folder) { said.append($0) }
    #expect(
      said == [
        .passed(
          "gate: no commit's message was read for its trailers, as origin's branch is not fetched, so what a push "
            + "would publish is not known")
      ])
  }
}

/// What `onegate test-main` fetched of origin's main is origin's, though the clone's origin/main lags it: the
/// background's run of origin's tip publishes nothing.
@Test func whatTheBackgroundFetchedOfOriginIsNotRead() throws {
  try withUnpushed([]) { folder in
    try write(["file": "pushed\n"], in: folder)
    try commit("Pushed elsewhere\n\nBody.", in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    // origin/main as the clone's own last fetch left it, before the push
    try git(["update-ref", "refs/remotes/origin/main", "HEAD~1"], in: folder)
    #expect(refusal(folder) != nil)
    try git(
      ["fetch", "--quiet", "--refmap=", "origin", "+refs/heads/main:\(backgroundsMain)"], in: folder
    )
    #expect(refusal(folder) == nil)
  }
}
