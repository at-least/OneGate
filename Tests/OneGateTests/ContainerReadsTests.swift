import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// git names a folder by its real path, which a temporary folder on macOS is not (/var is a link to /private/var).
private func real(_ path: String) throws -> String { try answer(["realpath", path]) }

private func refusal(_ work: () throws -> Void) -> String {
  do {
    try work()
    return ""
  } catch { return "\(error)" }
}

@Test func aFileTheContainerIsToReadIsThereAndInNoCommit() throws {
  try inRepository([".gitignore": "/kept\n*.bin\n!rom.bin\n", "a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    func refused(_ path: String, onGitHub: Bool = false) -> String {
      refusal { _ = try placesOfReads([path], repository: repository, onGitHub: onGitHub) }
    }
    #expect(refused("kept").contains("/kept is not there: put it there"))
    #expect(refused("kept", onGitHub: true).contains("GitHub's machines have no file git ignores"))
    #expect(refused("a").contains("git does not ignore it"))
    // git check-ignore --verbose names the pattern that takes a path back too, and ends with 0
    try "1".write(toFile: "\(folder)/rom.bin", atomically: true, encoding: .utf8)
    #expect(refused("rom.bin").contains("git does not ignore it"))
    // a colon in the folder of the .gitignore that takes it back, and a mark after the !
    try write(["a:b/.gitignore": "*.bin\n!rom.bin\n", "a:b/rom.bin": "1"], in: folder)
    #expect(refused("a:b/rom.bin").contains("git does not ignore it"))
    try write(
      [".gitignore": "/kept\n*.bin\n!rom.bin\n*.dat\n!\u{301}rom.dat\n", "\u{301}rom.dat": "1"],
      in: folder)
    #expect(refused("\u{301}rom.dat").contains("git does not ignore it"))
    try "/own\n".write(
      toFile: "\(folder)/.git/info/exclude", atomically: true, encoding: .utf8)
    try "1".write(toFile: "\(folder)/own", atomically: true, encoding: .utf8)
    #expect(refused("own").contains(".git/info/exclude alone ignores it"))
    try "1".write(toFile: "\(folder)/kept", atomically: true, encoding: .utf8)
    #expect(
      try placesOfReads(["kept"], repository: repository, onGitHub: false) == [
        ReadPlace(path: "kept", from: try real(folder))
      ])
    // a pattern of a byte that is no UTF-8, which git -z writes as it is
    try (Data("/kept\n/[o".utf8) + Data([0xFF]) + Data("]wn\n".utf8)).write(
      to: URL(fileURLWithPath: "\(folder)/.gitignore"))
    #expect(
      try placesOfReads(["own"], repository: repository, onGitHub: false) == [
        ReadPlace(path: "own", from: try real(folder))
      ])
  }
}

/// `gate test-main` runs in a worktree git added, which holds none of the main checkout's ignored files.
@Test func aFileAWorktreeLacksIsReadFromTheClonesMainCheckout() throws {
  try inRepository([".gitignore": "/kept\n/data/\n", "a": "1"]) { folder in
    let main = try real(folder)
    try FileManager.default.createDirectory(
      atPath: "\(folder)/data/captures", withIntermediateDirectories: true)
    try "1".write(toFile: "\(folder)/data/captures/1.png", atomically: true, encoding: .utf8)
    let worktree = "\(folder)-worktree"
    try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
    defer { try? FileManager.default.removeItem(atPath: worktree) }
    let added = try Repository(holding: worktree)
    // a folder by its own pattern, /data/, which git takes for a path that is not there only as data/
    #expect(
      try placesOfReads(["data", "data/captures"], repository: added, onGitHub: false) == [
        ReadPlace(path: "data", from: main), ReadPlace(path: "data/captures", from: main),
      ])
    // its own is read where it has one
    try FileManager.default.createDirectory(
      atPath: "\(worktree)/data", withIntermediateDirectories: true)
    #expect(
      try placesOfReads(["data"], repository: added, onGitHub: false) == [
        ReadPlace(path: "data", from: try real(worktree))
      ])
    #expect(
      refusal { _ = try placesOfReads(["kept"], repository: added, onGitHub: false) }.contains(
        "is not there, nor in the clone's main checkout \(main): put it there"))
  }
}

/// A bare clone has no checkout to read from, and a worktree of it reads its own alone.
@Test func aWorktreeOfABareCloneReadsItsOwnAlone() throws {
  try inRepository([".gitignore": "/kept\n*.bin\n!rom.bin\n", "a": "1"]) { folder in
    let bare = "\(folder)-bare"
    try git(["clone", "--quiet", "--bare", folder, bare], in: folder)
    defer { try? FileManager.default.removeItem(atPath: bare) }
    let worktree = "\(folder)-of-bare"
    try git(["worktree", "add", "--quiet", "--detach", worktree], in: bare)
    defer { try? FileManager.default.removeItem(atPath: worktree) }
    let said = refusal {
      _ = try placesOfReads(
        ["kept"], repository: try Repository(holding: worktree), onGitHub: false)
    }
    #expect(said.hasSuffix("/kept is not there: put it there"), "\(said)")
  }
}

@Test func aLinkTheContainerIsToReadIsRefusedAsAPathOfTheMachine() throws {
  try inRepository([".gitignore": "/kept\n/tools/\n", "a": "1"]) { folder in
    let repository = try Repository(holding: folder)
    let machine = "\(folder)-machine"
    try FileManager.default.createDirectory(
      atPath: "\(machine)/emulator", withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: machine) }
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/kept", withDestinationPath: machine)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/tools", withDestinationPath: machine)
    let root = try real(folder)
    for (path, link) in [("kept", "kept"), ("tools/emulator", "tools")] {
      let said = refusal { _ = try placesOfReads([path], repository: repository, onGitHub: false) }
      #expect(
        said.contains(
          "\(root)/\(link) is a link to \(machine), which would give the container a path"),
        "\(said)")
    }
    // one that leads nowhere is a link all the same
    try FileManager.default.removeItem(atPath: machine)
    let dangling = refusal {
      _ = try placesOfReads(["kept"], repository: repository, onGitHub: false)
    }
    #expect(dangling.contains("\(root)/kept is a link to \(machine)"), "\(dangling)")
  }
}

@Test func theLabelIsReadFromItsOwnLineOfTheDockerfile() throws {
  try inRepository([
    "Gate/Dockerfile":
      "FROM swift:6.4.3-trixie\n  LABEL onegate.reads=\"data rom.bin\"\nLABEL onegate.boots=systemd\n"
  ]) { folder in
    #expect(try readsNamed(repository: folder) == ["data", "rom.bin"])
    try FileManager.default.removeItem(atPath: "\(folder)/Gate/Dockerfile")
    #expect(try readsNamed(repository: folder) == [])
  }
}

/// A run on the machine runs the steps in the checkout, so a worktree git added is given the main checkout's files.
@Test func aRunOnTheMachineLinksWhatTheWorktreeLacksToTheMainCheckout() throws {
  try inRepository([
    ".gitignore": "/data\n/rom.bin\n", "a": "1",
    "Gate/Dockerfile": "FROM swift:6.4.3-trixie\nLABEL onegate.reads=\"data rom.bin\"\n",
  ]) { folder in
    let main = try real(folder)
    try FileManager.default.createDirectory(
      atPath: "\(folder)/data", withIntermediateDirectories: true)
    try "1".write(toFile: "\(folder)/data/1.png", atomically: true, encoding: .utf8)
    let worktree = "\(folder)-worktree"
    try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
    defer { try? FileManager.default.removeItem(atPath: worktree) }
    let added = try Repository(holding: worktree)
    let here = try real(worktree)
    var said: [Line] = []
    // rom.bin the main checkout has not either
    try linkReadsTheWorktreeLacks(repository: worktree) { said.append($0) }
    #expect(
      try FileManager.default.destinationOfSymbolicLink(atPath: "\(here)/data") == "\(main)/data")
    // no file of the tree the run records
    #expect(try gitAnswer(["status", "--porcelain"], in: worktree) == "")
    // the full run reads a link the run made as the main checkout's
    #expect(
      try placesOfReads(["data"], repository: added, onGitHub: false) == [
        ReadPlace(path: "data", from: main)
      ])
    // a link that is there, of this run or another, is left as it is, and said no more
    try linkReadsTheWorktreeLacks(repository: worktree) { said.append($0) }
    #expect(said.count == 1)
    #expect(
      try FileManager.default.destinationOfSymbolicLink(atPath: "\(here)/data") == "\(main)/data")
    // the main checkout is given nothing
    try linkReadsTheWorktreeLacks(repository: folder) { said.append($0) }
    #expect(said.count == 1)
  }
}

/// A folder's own pattern ignores no link, which would go into the tree a run records: refused, with its pattern.
@Test func aLinkGitWouldNotIgnoreIsRefusedWithThePatternThatDoes() throws {
  try inRepository([
    ".gitignore": "/data/\n", "a": "1",
    "Gate/Dockerfile": "FROM swift:6.4.3-trixie\nLABEL onegate.reads=\"data\"\n",
  ]) { folder in
    try FileManager.default.createDirectory(
      atPath: "\(folder)/data", withIntermediateDirectories: true)
    let worktree = "\(folder)-worktree"
    try git(["worktree", "add", "--quiet", "--detach", worktree], in: folder)
    defer { try? FileManager.default.removeItem(atPath: worktree) }
    let said = refusal {
      try linkReadsTheWorktreeLacks(repository: worktree) { _ in }
    }
    #expect(said.contains("write /data in .gitignore, without the last slash"), "\(said)")
    #expect(!FileManager.default.fileExists(atPath: "\(worktree)/data"))
    #expect(try !isLink("\(worktree)/data"))
  }
}

/// A path the label names is one from the root as git has it: none outside the repository, and none with a slash at an
/// end, which would ask for a link with a slash after its name and read a link to a folder as the folder.
@Test(arguments: [
  "../x", "/kept", "data/", "data//x", "./data", "data/./x", "data//\u{301}", "./\u{301}",
])
func aPathThatIsNotGitsFromTheRootIsRefusedWhereverTheLabelIsRead(path: String) throws {
  try inRepository([
    "Gate/Dockerfile": "FROM swift:6.4.3-trixie\nLABEL onegate.reads=\"data \(path)\"\n"
  ]) { folder in
    #expect(
      refusal { _ = try readsNamed(repository: folder) }.contains(
        "\(path) in LABEL onegate.reads, which is no path"))
  }
}

@Test func aWorkflowThatRunsOnLinuxIsRefusedBesideTheLabel() throws {
  try inRepository([
    "Gate/Dockerfile": "FROM swift:6.4.3-trixie\nLABEL onegate.reads=\"data\"\n",
    ".github/workflows/gate.yml": """
    name: gate
    on:
      push:
        branches: [main]
    permissions:
      contents: write
    jobs:
      gate:
        uses: at-least/OneGate/.github/workflows/gate-on-github.yml@v\(oneGateVersion)
        with:
          systems: '["Linux"]'

    """,
  ]) { folder in
    let said = refusal {
      try refuseAGateWorkflowOffTheStandard(repository: folder, systems: [.linux])
    }
    #expect(
      said.contains("has LABEL onegate.reads, whose files a full run needs: drop the workflow"),
      "\(said)")
    try "FROM swift:6.4.3-trixie\n".write(
      toFile: "\(folder)/Gate/Dockerfile", atomically: true, encoding: .utf8)
    try refuseAGateWorkflowOffTheStandard(repository: folder, systems: [.linux])
  }
}

/// An emulator opens /dev/kvm, which docker gives no container unless asked: the label asks, and the group that may open
/// it is the user's too; one the machine does not have, and a path that is no device, are refused before a step runs.
@Test func aDeviceTheLabelNamesIsGivenWithItsGroupAndOneTheMachineLacksIsRefused() throws {
  let machine: [String: UInt32] = ["/dev/kvm": 993, "/dev/fuse": 0]
  #expect(
    try devicesGiven("/dev/kvm /dev/fuse") { machine[$0] }
      == [GivenDevice(path: "/dev/kvm", group: 993), GivenDevice(path: "/dev/fuse", group: 0)])
  #expect(try devicesGiven("") { machine[$0] }.isEmpty)
  #expect(
    refusal { _ = try devicesGiven("/dev/kvm") { _ in nil } }.hasPrefix(
      "Gate/Dockerfile has LABEL onegate.devices with /dev/kvm, which this machine does not have, so no step ran: run "
        + "it on a machine that has it, KVM's: its processor's virtualization turned on in the firmware"
    ))
  for path in ["kvm", "/home/a", "/dev/../etc/shadow"] {
    #expect(
      refusal { _ = try devicesGiven(path) { machine[$0] } }.hasSuffix(
        "which is no device: write a path under /dev, as LABEL onegate.devices=\"/dev/kvm\""))
  }
}

/// A full run on Linux copies the host's installed launcher resolved past any link, and refuses one that is absent,
/// a directory, a broken link, or not executable.
@Test func hostGateLauncherResolvesLinksAndRefusesAMissingLauncher() throws {
  try inFolder { home in
    let refused = refusal { _ = try hostGateLauncher(home: home) }
    #expect(refused.contains("\(home)/.local/bin/gate is no program that runs"), "\(refused)")
    #expect(!refused.contains("(resolved to"), "\(refused)")

    let bin = "\(home)/.local/bin"
    try FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
    let installed = "\(bin)/gate"

    // directory
    try FileManager.default.createDirectory(atPath: installed, withIntermediateDirectories: false)
    #expect(refusal { _ = try hostGateLauncher(home: home) }.contains("is no program that runs"))
    try FileManager.default.removeItem(atPath: installed)

    // non-executable file
    try #require(
      FileManager.default.createFile(
        atPath: installed, contents: Data("#!/bin/sh\n".utf8),
        attributes: [.posixPermissions: 0o644]))
    #expect(refusal { _ = try hostGateLauncher(home: home) }.contains("is no program that runs"))
    try FileManager.default.removeItem(atPath: installed)

    // broken symlink
    try FileManager.default.createSymbolicLink(
      atPath: installed, withDestinationPath: "\(home)/missing-gate")
    let broken = refusal { _ = try hostGateLauncher(home: home) }
    #expect(broken.contains("is no program that runs"), "\(broken)")
    #expect(broken.contains("(link to \(home)/missing-gate)"), "\(broken)")
    try FileManager.default.removeItem(atPath: installed)

    // symlink to executable
    let real = "\(home)/gate-real"
    try #require(
      FileManager.default.createFile(
        atPath: real, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755]))
    try FileManager.default.createSymbolicLink(atPath: installed, withDestinationPath: real)
    let expected = URL(fileURLWithPath: real).resolvingSymlinksInPath().path
    #expect(try hostGateLauncher(home: home) == expected)
  }
}

/// Started in the container, such a program ends with the system's line of a library not found, which says no fix.
@Test func aProgramThatReadsSwiftsLibrariesFromThisMachineIsRefusedAFullRunOnLinux() throws {
  let own = "55d0-55e0 r-xp 00000000 08:01 42                         /home/me/onegate\n"
  let libc =
    "7f10-7f20 r-xp 00000000 08:01 43                         /usr/lib/x86_64-linux-gnu/libc.so.6\n"
  #expect(refusalOfSwiftsLibraries(mapped: own + libc, by: "/home/me/onegate") == nil)
  let swift =
    "7f30-7f40 r-xp 00000000 08:01 44                         /opt/swift/usr/lib/swift/linux/libswiftCore.so\n"
  let refusal = try #require(
    refusalOfSwiftsLibraries(mapped: own + libc + swift, by: "/home/me/onegate"))
  #expect(refusal.contains("/opt/swift/usr/lib/swift/linux/libswiftCore.so"))
  #expect(refusal.hasSuffix("--build-system native --static-swift-stdlib and run that one"))
}
