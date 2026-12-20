import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

// This repository's Makefile run in a folder of the test's own, by make itself; `mac` is refused or printed (-n), so
// nothing reaches a Mac.

private let makefile = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .appending(path: "../../Makefile")

/// make, run by make test, gives the make it starts its level and flags, which then says each folder it enters
/// before the recipe's lines and shares its parent's jobs: a run of its own takes none.
private let outsideAnyMake = ["MAKELEVEL": "", "MAKEFLAGS": "", "MFLAGS": ""]
private let withAMac = outsideAnyMake.merging(["ONEGATE_MAC": "a-mac"]) { $1 }

private func withMakefile(in name: String, _ work: (String) throws -> Void) throws {
  try inFolder { scratch in
    let folder = "\(scratch)/\(name)"
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try FileManager.default.copyItem(atPath: makefile.path, toPath: "\(folder)/Makefile")
    try work(folder)
  }
}

/// A worktree's .git is a file naming a folder of this machine, and with no .git the Mac's copy is no repository:
/// either is refused before anything is copied.
@Test(arguments: [".git file", "no .git"])
func makeMacRefusesACheckoutWhoseGitIsNoFolder(kind: String) throws {
  try withMakefile(in: "checkout") { folder in
    if kind == ".git file" {
      try "gitdir: /elsewhere/.git/worktrees/w\n".write(
        toFile: "\(folder)/.git", atomically: true, encoding: .utf8)
    }
    // an ssh and an rsync that reach no machine, should the refusal not come first
    try FileManager.default.createDirectory(
      atPath: "\(folder)/stand-ins", withIntermediateDirectories: true)
    for program in ["ssh", "rsync"] {
      _ = FileManager.default.createFile(
        atPath: "\(folder)/stand-ins/\(program)",
        contents: Data("#!/bin/sh\necho \"$0 $*\"\nexit 9\n".utf8),
        attributes: [.posixPermissions: 0o755])
    }
    let (end, text) = try attempt(
      ["/usr/bin/make", "mac"], in: folder,
      environment: withAMac.merging(["PATH": "\(folder)/stand-ins:/usr/bin:/bin"]) { $1 })
    #expect(end == .exited(2))
    #expect(text.hasPrefix("make mac: .git here is no folder, "), "\(text)")
    #expect(!text.contains("ssh"), "\(text)")
  }
}

/// This repository is public, so the Mac's name is in none of its files: the caller's environment has it.
@Test func makeMacAsksForTheNameOfTheMac() throws {
  try withMakefile(in: "checkout") { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/.git", withIntermediateDirectories: true)
    let (end, text) = try attempt(
      ["/usr/bin/make", "mac"], in: folder,
      environment: outsideAnyMake.merging(["ONEGATE_MAC": ""]) { $1 })
    #expect(end == .exited(2))
    #expect(
      text.hasPrefix(
        "make mac: ONEGATE_MAC is not set, which names the Mac as ssh takes it: run ONEGATE_MAC=<the Mac's ssh name> "
          + "make mac\n"), "\(text)")
  }
}

/// A space in the checkout's path is a hyphen in the copy's, as a slash is, so ssh and rsync take it as one word.
@Test func makeMacsCopyIsOneWordWhereThePathHasASpace() throws {
  try withMakefile(in: "a checkout") { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/.git", withIntermediateDirectories: true)
    let text = try answer(["/usr/bin/make", "-n", "mac"], in: folder, environment: withAMac)
    let host = try answer(["hostname", "-s"])
    let real = try answer(["pwd", "-P"], in: folder)
    let copy =
      ".cache/onegate-gate/\(host)" + real.replacing("/", with: "-").replacing(" ", with: "-")
    #expect(text.contains("rsync -a --delete --exclude .build ./ a-mac:\(copy)/\n"), "\(text)")
  }
}

/// swiftly's folder goes first on the PATH only where no swift is found, as swiftly's proxy refuses to start inside a
/// toolchain swiftly started.
@Test(arguments: [true, false])
func theMakefileAddsSwiftlysFolderOnlyWhereNoSwiftIs(swiftFound: Bool) throws {
  try withMakefile(in: "checkout") { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/bin", withIntermediateDirectories: true)
    if swiftFound {
      _ = FileManager.default.createFile(
        atPath: "\(folder)/bin/swift", contents: Data("#!/bin/sh\n".utf8),
        attributes: [.posixPermissions: 0o755])
    }
    let path = "\(folder)/bin"
    let text = try answer(
      ["/usr/bin/make", "-p", "-n", "format"], in: folder,
      environment: outsideAnyMake.merging(["PATH": path]) { $1 })
    let line = text.split(separator: "\n").first { $0.hasPrefix("PATH := ") }
    #expect(
      line.map(String.init)
        == "PATH := \(swiftFound ? "" : "\(NSHomeDirectory())/.local/share/swiftly/bin:")\(path)")
  }
}

/// `onegate`, run by a gate's user, and this repository's Makefile look for swiftly's toolchain in one folder.
@Test func onegateAndTheMakefileNameOneFolderOfSwiftly() throws {
  let make = try String(contentsOf: makefile, encoding: .utf8)
  let ofMake = make.components(separatedBy: "$(HOME)/").dropFirst().compactMap {
    $0.components(separatedBy: ":$(PATH)").first.flatMap { $0.contains("swiftly") ? $0 : nil }
  }
  #expect(ofMake == [swiftlyBinInHome], "onegate: \(swiftlyBinInHome), Makefile: \(ofMake)")
}
