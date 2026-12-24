import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

@Test func theSwiftVersionIsReadFromBothSystemsTextOfSwiftVersion() throws {
  // Linux, swift 6.4.3: its line alone
  #expect(
    try swiftVersion(
      in: "Swift version 6.4.3 (swift-6.4.3-RELEASE)\nTarget: x86_64-unknown-linux-gnu\n")
      == "6.4.3")
  // macOS, swift 6.4.4: its driver's version in the errors, with no newline before what the version prints
  #expect(
    try swiftVersion(
      in:
        "swift-driver version: 1.168.6Swift version 6.4.4 (swift-6.4.4-RELEASE)\nTarget: arm64-apple-macosx26.0\n"
    ) == "6.4.4")
  #expect(try swiftVersion(in: "swift-driver version: 1.168.6") == nil)
  #expect(try swiftVersion(in: "Swift version ") == nil)
}

/// Each snapshot of a branch says one version, by which a pass of yesterday's would stand for today's.
@Test func aSnapshotOfSwiftIsNamedByItsCommitAndRefusedWhereItSaysNone() throws {
  // the snapshots of two days
  for commit in ["8e1c2b4d6f0a1b2", "0d9f3a7c5e2b468"] {
    let printed =
      "Swift version 6.5-dev (LLVM 2a9d3f1c7b5e480, Swift \(commit))\nTarget: x86_64-unknown-linux-gnu\n"
    #expect(try swiftVersion(in: printed) == "6.5-dev-\(commit)")
  }
  let printed = "Swift version 6.5-dev\nTarget: x86_64-unknown-linux-gnu\n"
  let refused = #expect(throws: Refused.self) { try swiftVersion(in: printed) }
  let text = refused?.description ?? ""
  #expect(
    text.hasPrefix("swift --version names a snapshot, 6.5-dev, and no commit of Swift"), "\(text)")
  #expect(
    text.contains("use a release, or a snapshot whose first line ends as swift.org's do"), "\(text)"
  )
  #expect(text.hasSuffix("It printed: \(printed)"), "\(text)")
}

@Test func whyATreeMayNotBeTheFilesIsSaidOfItsAddItsStagedAndItsTaggedFiles() {
  #expect(
    untrustedBecause(added: (.exited(1), "a/x: fatal"), staged: [], tagged: [])?.description
      == "git cannot add every file to the tree: a/x: fatal")
  #expect(
    untrustedBecause(
      added: (.exited(0), ""),
      staged: ["160000 0123456789abcdef0123456789abcdef01234567\tsub/clone"], tagged: []
    )?.description
      == "sub/clone is a repository inside the files, whose files no tree holds (where a tool left it, remove it: "
      + "rm -rf sub/clone; where it is to stay, ignore it in .gitignore)")
  #expect(
    untrustedBecause(added: (.exited(0), ""), staged: [], tagged: ["h a/x"])?.description
      == "git is told to take a/x as unchanged (assume-unchanged or skip-worktree; undone by git update-index "
      + "--no-assume-unchanged --no-skip-worktree a/x)")
  #expect(
    untrustedBecause(added: (.exited(0), ""), staged: [], tagged: ["S a/x"])?.description
      == "git is told to take a/x as unchanged (assume-unchanged or skip-worktree; undone by git update-index "
      + "--no-assume-unchanged --no-skip-worktree a/x)")
  #expect(
    untrustedBecause(
      added: (.exited(0), ""), staged: ["100644 0123456789abcdef0123456789abcdef01234567\ta/x"],
      tagged: ["H a/x"]
    ) == nil)
}

/// What the kernel or a signal did to git's look is nothing a step did to the files, and the tree of such a look is not
/// theirs.
@Test func filesHaveChangedWhereGitLookedAtThemAndTheyAreOthers() {
  let killed = untrustedBecause(added: (.signaled(SIGKILL), ""), staged: [], tagged: [])
  let isBusy = untrustedBecause(added: (.exited(128), "index.lock"), staged: [], tagged: [])
  let isUnreadable = untrustedBecause(added: (.exited(1), "a: denied"), staged: [], tagged: [])
  let inner = untrustedBecause(added: (.exited(0), ""), staged: ["160000 1\ta"], tagged: [])
  let unread = untrustedBecause(added: (.exited(0), ""), staged: [], tagged: ["h a"])
  for (untrusted, now, haveChanged) in [
    (nil, "t", false), (nil, "u", true), (killed, "t", false), (killed, "u", false),
    (isBusy, "u", false), (isUnreadable, "t", true), (inner, "t", true), (unread, "t", false),
    (unread, "u", true),
  ] as [(UntrustedTree?, String, Bool)] {
    #expect(
      haveFilesChanged(since: "t", now: now, untrustedBecause: untrusted) == haveChanged,
      "\(now) \(String(describing: untrusted))")
  }
}

@Test func aGitCallThatFailsIsNamedByItsCommand() throws {
  try inRepository(["a/x": "1"]) { folder in
    let repository = try Repository(holding: folder)
    #expect {
      try repository.changed(from: "nothing", to: "HEAD")
    } throws: {
      "\($0)".hasPrefix("git diff-tree -r --name-only -z --no-renames nothing HEAD failed in ")
    }
  }
}

/// What is not there is given to no test's runner: a file deleted and not yet committed, and one a sparse checkout leaves
/// out. A link that leads nowhere is a file git holds.
@Test func aFileThatIsNotInTheCheckoutIsNoneOfItsFiles() throws {
  try inRepository(["a": "a", "b": "b", "c": "c"]) { folder in
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/d", withDestinationPath: "nowhere")
    try commit("link", in: folder)
    try git(["update-index", "--skip-worktree", "b"], in: folder)
    for name in ["b", "c"] { try FileManager.default.removeItem(atPath: "\(folder)/\(name)") }
    #expect(try Repository(holding: folder).files() == ["a", "d"])
  }
}

@Test func aFileWhoseNameBeginsWithACombiningMarkIsInsideItsFolder() {
  #expect(isInside("a/\u{301}x", folder: "a"))
  #expect(!isInside("ab/x", folder: "a"))
  #expect(isInside("a", folder: "a/"))
}

/// Git reads such a file again by the index's time alone, as the file has the size, the time and the place the index knows
/// of it. Here both are given one past second, and git does not look at the time of a change that only the system sets.
@Test func aFileRewrittenInTheSecondTheIndexWasWrittenMakesAnotherTree() throws {
  try inRepository(["a/x": "1"]) { folder in
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
    try git(["config", "core.trustctime", "false"], in: folder)
    let second = Date(timeIntervalSince1970: 1_790_000_000)
    func setTime(of file: String) throws {
      try FileManager.default.setAttributes(
        [.modificationDate: second], ofItemAtPath: "\(folder)/\(file)")
    }
    try setTime(of: "a/x")
    // the index takes the file's time
    try git(["update-index", "--refresh"], in: folder)
    // the same size, in place
    try write(["a/x": "2"], in: folder)
    try setTime(of: "a/x")
    try setTime(of: ".git/index")
    #expect(try Repository(holding: folder).writeTree().id != tree)
  }
}
