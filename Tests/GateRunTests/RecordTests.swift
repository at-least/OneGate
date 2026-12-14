import Foundation
import Testing

@testable import GateRun

private let unit = Part("clean", holds: "its tests") { try $0.step("unit") {} }
private let unitRan = Line.passed("clean: unit passed (0s)")

private func gateIn(_ parts: [Part], in folder: String, _ run: Run) -> (status: Int32, said: [Line])
{
  var said: [Line] = []
  let status = runGate(parts, repository: folder, run: run) { said.append($0) }
  return (status, said)
}

/// Whether a whole run of `unit` in `folder` ran its step.
private func ranUnit(in folder: String) -> Bool {
  gateIn([unit], in: folder, .whole).said.contains(unitRan)
}

@Test func aTreeThatPassedIsNotGatedAgainUntilAFileChanges() throws {
  try inRepository(["a/x": "1"]) { folder in
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
    let first = gateIn([unit], in: folder, .whole)
    #expect(first.status == 0)
    #expect(first.said.contains(unitRan))
    #expect(first.said.last == .passed("gate: recorded for the tree \(tree)"))
    let again = gateIn([unit], in: folder, .whole)
    #expect(again.status == 0)
    #expect(!again.said.contains(unitRan))
    #expect(again.said.last.map { "\($0)".contains("already passed on") } == true)

    // an uncommitted file is part of the tree, and its commit has the tree that passed
    try write(["b/y": "2"], in: folder)
    #expect(ranUnit(in: folder))
    // the repository's own index is left as it was
    #expect(try gitAnswer(["status", "--porcelain"], in: folder) == "?? b/")
    try commit("second", in: folder)
    #expect(!ranUnit(in: folder))

    // a deleted file makes another tree
    try FileManager.default.removeItem(atPath: "\(folder)/a/x")
    #expect(ranUnit(in: folder))

    // a gate of other parts did not pass on this tree
    let more = Part("more", holds: "more") { try $0.step("unit") {} }
    #expect(
      gateIn([unit, more], in: folder, .whole).said.contains(.passed("more: unit passed (0s)")))
  }
}

@Test func anIgnoredFileIsNoPartOfTheTree() throws {
  try inRepository([".gitignore": "*.log\n"]) { folder in
    #expect(ranUnit(in: folder))
    try write(["run.log": "noise"], in: folder)
    #expect(!ranUnit(in: folder))
  }
}

@Test func aWorktreeOrASubfolderOfTheCloneReadsTheSameRecord() throws {
  try inRepository(["a/x": "1"]) { folder in
    #expect(ranUnit(in: folder))
    #expect(!ranUnit(in: "\(folder)/a"))
    let worktree = "\(folder)/../worktree"
    try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
    #expect(!ranUnit(in: worktree))
  }
}

@Test func aTreeThatMayNotHoldTheFilesAsTheyAreIsNeitherReadNorRecorded() throws {
  try inRepository(["a/x": "1"]) { folder in
    try git(["update-index", "--assume-unchanged", "a/x"], in: folder)
    #expect(ranUnit(in: folder))
    let again = gateIn([unit], in: folder, .whole)
    #expect(again.said.contains(unitRan))
    #expect(
      again.said.first
        == .passed(
          "gate: no record is read or written, as git is told to take a/x as unchanged (assume-unchanged or "
            + "skip-worktree)"))
  }
  try inRepository(["a/x": "1"]) { folder in
    let commit = try gitAnswer(["rev-parse", "HEAD"], in: folder)
    try git(["update-index", "--add", "--cacheinfo", "160000,\(commit),module"], in: folder)
    #expect(ranUnit(in: folder))
    #expect(ranUnit(in: folder))
  }
}

@Test func aGateThatFailedRecordsNothing() throws {
  try inRepository(["a/x": "1"]) { folder in
    let broken = Part("broken", holds: "") { try $0.step("unit") { throw Refused("broke") } }
    let first = gateIn([broken], in: folder, .whole)
    #expect(first.status == 1)
    #expect(first.said.last == .failed("gate: failed at broken/unit"))
    #expect(
      gateIn([broken], in: folder, .whole).said.contains(.failed("gate: failed at broken/unit")))
  }
}

@Test func aPassWhileFilesChangedIsRecordedForNoTree() throws {
  try inRepository(["a/x": "1"]) { folder in
    let writes = Part("writes", holds: "") { steps in
      try steps.step("unit") { try write(["a/x": UUID().uuidString], in: folder) }
    }
    let first = gateIn([writes], in: folder, .whole)
    #expect(first.status == 0)
    #expect(
      first.said.last
        == .passed("gate: the pass is recorded for no tree, as files changed while it ran: a/x"))
    #expect(ranUnit(in: folder))
  }
}

@Test func aPartNameOfTwoWordsIsRefused() throws {
  try inRepository(["a/x": "1"]) { folder in
    let spaced = Part("a b", holds: "") { _ in }
    let (status, said) = gateIn([spaced], in: folder, .whole)
    #expect(status == 1)
    #expect(
      said.last
        == .failed(
          "gate: the part name \"a b\" holds a space or a slash: name each part with one word, as the record and "
            + "the gate's last line list them"))
  }
}

/// A part whose steps read a/, b/ and nothing declared.
private let declared = Part("p", holds: "") { steps in
  try steps.step("a", reads: ["a"]) {}
  try steps.step("b", reads: ["b/"]) {}
  try steps.step("any") {}
}

private func ran(_ said: [Line]) -> [String] {
  said.compactMap {
    guard case .passed(let text) = $0, text.hasSuffix("passed (0s)") else { return nil }
    return String(text.dropFirst("p: ".count).prefix { $0 != " " })
  }
}

@Test func aQuickRunSkipsOnlyTheStepsThatReadNothingChanged() throws {
  try inRepository(["a/x": "1", "ab/x": "1", "b/x": "1", "Gate/x": "1"]) { folder in
    // nothing changed: the step that declares nothing still runs
    #expect(ran(gateIn([declared], in: folder, .quick(gate: "Gate")).said) == ["any"])

    // ab/ is not inside a/
    try write(["ab/x": "2", "b/new": "1"], in: folder)
    let quick = gateIn([declared], in: folder, .quick(gate: "Gate"))
    #expect(quick.status == 0)
    #expect(ran(quick.said) == ["b", "any"])
    #expect(quick.said.contains(.passed("p: a skipped: nothing it reads changed since main")))
    #expect(
      quick.said.last
        == .passed(
          "gate: a quick run passed, which is no gate and records nothing: skipped p/a, as nothing they read "
            + "changed since main"))

    // a quick pass records nothing, and the whole gate runs every step whatever it reads
    #expect(ran(gateIn([declared], in: folder, .whole).said) == ["a", "b", "any"])

    // from a subfolder, the paths are still from the root
    #expect(ran(gateIn([declared], in: "\(folder)/a", .quick(gate: "Gate")).said) == ["b", "any"])
  }
}

@Test func aChangeOfTheGatesOwnFolderOrAMoveRunsTheStepsThatReadIt() throws {
  try inRepository(["a/x": "1", "a/y": "1", "b/x": "1", "Gate/x": "1"]) { folder in
    try write(["Gate/x": "2"], in: folder)
    #expect(ran(gateIn([declared], in: folder, .quick(gate: "Gate")).said) == ["a", "b", "any"])
    try commit("gate", in: folder)

    // committed on a branch: a/x moved away still changed a/
    try git(["switch", "--quiet", "--create", "work"], in: folder)
    try git(["mv", "a/x", "c"], in: folder)
    try commit("move", in: folder)
    #expect(ran(gateIn([declared], in: folder, .quick(gate: "Gate")).said) == ["a", "any"])
  }
}

@Test func aStepThatDeclaresItReadsNoPathIsRefused() throws {
  try inRepository(["a/x": "1"]) { folder in
    let none = Part("p", holds: "") { try $0.step("unit", reads: []) {} }
    let (status, said) = gateIn([none], in: folder, .whole)
    #expect(status == 1)
    #expect(
      said.contains(
        .failed(
          "p: the step unit declares that it reads no path: name the paths it reads, or leave reads out so that "
            + "it always runs")))
  }
}

@Test func aPathThatNamesNoFileIsRefusedInEveryRun() throws {
  try inRepository(["a/x": "1", "Gate/x": "1"]) { folder in
    for path in ["./a", "/a", "nothing"] {
      let part = Part("p", holds: "") { try $0.step("unit", reads: [path]) {} }
      #expect(
        gateIn([part], in: folder, .whole).said.contains(
          .failed(
            "p: the step unit reads \(path), which names no file of the repository: name a file or folder from "
              + "its root, as git ls-files prints them")))
    }
    let (status, said) = gateIn([declared], in: folder, .quick(gate: "Gates"))
    #expect(status == 1)
    #expect(
      said.last
        == .failed(
          "gate: the gate's own folder reads Gates, which names no file of the repository: name a file or folder "
            + "from its root, as git ls-files prints them"))
  }
}

@Test func aPassWhoseRecordCannotBeWrittenStillPasses() throws {
  try inRepository(["a/x": "1"]) { folder in
    // a file where the record's folder goes
    try write([".git/gate-records": ""], in: folder)
    let (status, said) = gateIn([unit], in: folder, .whole)
    #expect(status == 0)
    #expect(
      said.last.map { "\($0)".contains("the pass is recorded for no tree, as recording it failed") }
        == true)
  }
}
