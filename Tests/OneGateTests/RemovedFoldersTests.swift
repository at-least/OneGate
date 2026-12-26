import Foundation
import OneGate
import OneGateFixtures
import Testing

@testable import OneGateSteps

private func isThere(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }

private func rights(of path: String) throws -> Int? {
  try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
}

/// The copy of a package that SwiftPM resolves holds links to every folder beside its way, so to `/` too. A folder that a
/// link names keeps its rights as well: this one lacks one that the removed folder's own are given back.
@Test func whatALinkNamesIsThereAfterItsFolderIsRemoved() throws {
  try inFolder { folder in
    let (removed, other) = ("\(folder)/removed", "\(folder)/other")
    try write(["deep/in/a": "a", "locked/b": "b"], in: removed)
    try write(["kept": "kept"], in: other)
    for (name, named) in [
      "to-a-folder": other, "deep/to-a-file": "\(other)/kept", "locked/to-the-root": "/",
      "to-none": "nowhere",
    ] {
      try FileManager.default.createSymbolicLink(
        atPath: "\(removed)/\(name)", withDestinationPath: named)
    }
    for (path, its) in [(other, 0o500), ("\(removed)/locked", 0o500), ("\(removed)/deep", 0)] {
      try FileManager.default.setAttributes([.posixPermissions: its], ofItemAtPath: path)
    }
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: other)
    }
    try removeFolder(removed, givingRightsBack: true)
    #expect(!isThere(removed))
    #expect(try String(contentsOfFile: "\(other)/kept", encoding: .utf8) == "kept")
    #expect(try rights(of: other) == 0o500)
    #expect(isThere("/"))
  }
}

/// The folder itself may be a link, as one that took its place: the link goes, and what it names stays.
@Test func aLinkInThePlaceOfTheFolderIsRemovedAlone() throws {
  try inFolder { folder in
    try write(["other/kept": "kept"], in: folder)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/link", withDestinationPath: "\(folder)/other")
    try removeFolder("\(folder)/link", givingRightsBack: true)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder) == ["other"])
    #expect(isThere("\(folder)/other/kept"))
  }
}

/// The rights are given back where that is asked for alone, and the refusal names what is left and why.
@Test func aFolderWithNoRightsIsNamedWhereTheyAreNotGivenBack() throws {
  try inFolder { folder in
    let removed = "\(folder)/removed"
    try write(["locked/a": "a", "b": "b"], in: removed)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o500], ofItemAtPath: "\(removed)/locked")
    let refused = #expect(throws: Refused.self) { try removeFolder(removed) }
    #expect(refused?.description == "\(removed)/locked/a: Permission denied")
    #expect(!isThere("\(removed)/b"), "what may go is gone")
    try removeFolder(removed, givingRightsBack: true)
    #expect(!isThere(removed))
  }
}

/// Only what the system denied is told as another user's, with the command of root's that removes it.
@Test func anErrorOnAnotherUsersFolderIsToldByItsOwnReason() {
  let another = geteuid() + 1
  var left = LeftByARemoval()
  left.add("/a/b", because: Refused("another took its place as it was to be removed"), of: another)
  left.add("/a/c", because: DeniedByTheSystem(description: "Permission denied"), of: geteuid())
  #expect(
    left.said(of: "/a")
      == "/a/b: another took its place as it was to be removed; /a/c: Permission denied")
  left.add("/a/d", because: DeniedByTheSystem(description: "Permission denied"), of: another)
  #expect(
    left.said(of: "/a").hasSuffix(
      "; /a/d: Permission denied, as it is the user's of number \(another); sudo rm -rf \(quotedForTheShell("/a")) "
        + "removes it, once nothing is mounted in it"), "\(left.said(of: "/a"))")
}

/// The command that removes the rest at once would remove what is mounted there too.
@Test func theMountsThatAreLeftAreNamedBeforeAllElse() throws {
  var left = LeftByARemoval()
  for at in 1...12 {
    left.add("/a/\(at)", because: Refused("busy"), of: geteuid())
    if at > 10 { left.add(mount: "/a/mount\(at)") }
  }
  let said = left.said(of: "/a").components(separatedBy: "; ")
  try #require(said.count == LeftByARemoval.named + 1, "\(said)")
  #expect(said[0].hasPrefix("/a/mount11: a mount, "), "\(said)")
  #expect(said[1].hasPrefix("/a/mount12: a mount, "), "\(said)")
  #expect(said[2] == "/a/1: busy", "\(said)")
  #expect(said.last == "and 4 more", "\(said)")
}

/// More names than are read at once, and one that is no UTF-8, which would be no file's name once it is made text.
@Test func aFolderOfManyEntriesAndOfANameThatIsNoTextIsRemoved() throws {
  try inFolder { folder in
    let removed = "\(folder)/removed"
    try FileManager.default.createDirectory(atPath: removed, withIntermediateDirectories: true)
    try run(
      [
        "sh", "-c",
        #"cd "$1" && i=0; while [ $i -lt 2500 ]; do : >kite.$i; i=$((i + 1)); done; [ "$(uname)" = Darwin ] || : >"$(printf 'a\377b')""#,
        "sh", removed,
      ], output: .ofThisProcess, errors: .ofThisProcess)
    try removeFolder(removed)
    #expect(!isThere(removed))
  }
}

/// More that stays than one reading takes, each of it by its mark and so of no refusal, stands among what may go and what
/// may not: all of the one goes, and all of the other is told of.
@Test func whatStaysInAFolderKeepsNothingBesideItFromBeingLookedAt() throws {
  try inFolder { folder in
    let removed = "\(folder)/removed"
    try FileManager.default.createDirectory(atPath: removed, withIntermediateDirectories: true)
    let script = """
      cd "$1" || exit 1
      seq 5500 | sed 's/.*/kite.&/' | xargs mkdir
      seq 5500 | sed 's/.*/kite.&\(markOfWhatStays)/' | xargs mkdir
      seq 3000 | sed 's/.*/goes.&/' | xargs touch
      for at in 1 2 3 4 5; do mkdir "$at.locked" && touch "$at.locked/a" && chmod 500 "$at.locked"; done
      """
    try run(
      ["sh", "-c", script, "sh", removed], output: .ofThisProcess, errors: .ofThisProcess)
    let refused = #expect(throws: Refused.self) {
      try removeFolder(removed, leavingWhatIsKept: true)
    }
    let said = refused?.description.components(separatedBy: "; ").sorted()
    #expect(said == (1...5).map { "\(removed)/\($0).locked/a: Permission denied" })
    let left = try FileManager.default.contentsOfDirectory(atPath: removed)
    #expect(left.count { $0.hasPrefix("kite.") } == 11_000)
    #expect(left.count == 11_005, "what may go is gone")
    // with the rights to it, and nothing kept, it goes whole
    try removeFolder(removed, givingRightsBack: true)
    #expect(!isThere(removed))
  }
}

/// However many there are and in whatever order they come, each is met once and few are held.
@Test func theNamesOfAFolderAreGoneThroughByTheirOrderWithFewInMemory() {
  let most = 100
  let all = (0..<5_000).map { Array("\($0 * 7_919 % 5_000)é".utf8CString) }
  var met: [[CChar]] = []
  var last: [CChar]? = [0]
  var readings = 0
  while let after = last {
    var first = FirstNames(most, after: after)
    for name in readings % 2 == 0 ? all : all.reversed() {
      first.add(name)
      #expect(first.held.count < 2 * most)
    }
    let (names, next) = first.taken()
    #expect(names.count == most)
    met += names
    (last, readings) = (next, readings + 1)
    if readings > 60 { break }
  }
  // the last of them is the last of a reading too, and no more than one reading finds that none comes after it
  #expect(readings == 50)
  #expect(met.count == all.count)
  #expect(Set(met) == Set(all))
}

/// Root's command would remove what is mounted where nobody looked.
@Test func aFolderNotAllOfWhichWasSeenIsSaidToBeThatWithNoCommandThatRemovesIt() throws {
  var left = LeftByARemoval()
  let denied = DeniedByTheSystem(description: "Permission denied")
  left.add("/a/b", because: denied, of: geteuid() + 1)
  #expect(left.said(of: "/a").contains("sudo rm -rf"))
  left.add(notAllSeen: "/a/c", because: denied, of: geteuid() + 1)
  let said = left.said(of: "/a")
  #expect(!said.contains("rm -rf"), "\(said)")
  #expect(
    said.contains(
      "; not all that stands in /a/c could be looked at, so something may be mounted there"))
}

@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a folder whatever its rights, so none is refused: run this test as another user")
)
func aFolderThatCannotBeReadIsSaidToBeNotAllSeen() throws {
  try inFolder { folder in
    let removed = "\(folder)/removed"
    try write(["closed/a": "a"], in: removed)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0], ofItemAtPath: "\(removed)/closed")
    let refused = #expect(throws: Refused.self) { try removeFolder(removed) }
    #expect(
      refused?.description.hasPrefix(
        "\(removed)/closed: Permission denied; not all that stands in \(removed)/closed could be looked at, "
      )
        == true, "\(String(describing: refused))")
    try removeFolder(removed, givingRightsBack: true)
  }
}

@Test func aFolderThatIsGoneIsRemoved() throws {
  try inFolder { folder in
    try removeFolder("\(folder)/none")
    try removeFolder("\(folder)/none/in/it")
  }
}

/// One that a line told its reader to look into, however deep it stands, as in the folder of a run inside a run; it goes
/// with the rest once its reader has deleted it.
@Test func aFolderKeptStaysAndAllBesideItGoes() throws {
  try inFolder { folder in
    let run = "\(folder)/run"
    try write(["a/b": "b", "inner/told/output": "said", "inner/c": "c"], in: run)
    #expect(keep("\(run)/inner/told") == "")
    try removeFolder(run, leavingWhatIsKept: true)
    #expect(isThere("\(run)/inner/told/output"))
    for gone in ["a", "inner/c"] { #expect(!isThere("\(run)/\(gone)")) }
    try FileManager.default.removeItem(atPath: "\(run)/inner/told")
    try removeFolder(run, leavingWhatIsKept: true)
    #expect(!isThere(run))
  }
}

/// A test that has a folder kept, in a folder of its own, would leave both in the folder of every run of its gate.
@Test func whatIsKeptInTheFolderOfACallGoesWithIt() throws {
  try inFolder { folder in
    try write(["told/output": "said"], in: "\(folder)/call")
    #expect(keep("\(folder)/call/told") == "")
    try removeFolder("\(folder)/call")
    #expect(!isThere("\(folder)/call"))
  }
}

@Test func aFolderThatCannotBeMarkedIsSaidToGoWithTheRun() throws {
  try inFolder { folder in
    #expect(
      keep("\(folder)/none/told")
        == "; it goes as the run ends, as it cannot be marked as one that stays: No such file or directory"
    )
  }
}

#if os(macOS)
  /// A disk image is mounted there by a user who is no administrator. On Linux a mount needs rights of its own, and the
  /// tests of MachineTests and of a review's folder hold it.
  @Test func aMountInTheFolderIsLeftWithAllItHoldsAndNamed() throws {
    try inFolder { folder in
      let (removed, image) = ("\(folder)/removed", "\(folder)/kite.dmg")
      let mounted = "\(removed)/deep/mounted"
      func hdiutil(_ words: String...) throws {
        try run(["hdiutil"] + words, output: .ofThisProcess, errors: .ofThisProcess)
      }
      try write(["deep/mounted/under": "", "beside/a": "a"], in: removed)
      try hdiutil("create", "-size", "4m", "-fs", "HFS+", "-volname", "kite", image)
      try hdiutil("attach", "-nobrowse", "-mountpoint", mounted, image)
      do {
        // else the test's own folder could not be deleted
        defer { try? hdiutil("detach", "-force", mounted) }
        try write(["kept/a": "kept"], in: mounted)
        let refused = #expect(throws: Refused.self) {
          try removeFolder(removed, givingRightsBack: true)
        }
        #expect(
          refused?.description
            == "\(mounted): a mount, of which nothing is removed: umount \(quotedForTheShell(mounted))"
        )
        #expect(try String(contentsOfFile: "\(mounted)/kept/a", encoding: .utf8) == "kept")
        #expect(!isThere("\(removed)/beside"), "what may go is gone")
      }
      try removeFolder(removed, givingRightsBack: true)
      #expect(!isThere(removed))
    }
  }
#endif
