import Foundation
import Testing

@testable import OneGateSteps

/// A test makes a socket in its temporary folder, and the system takes no longer path for one. macOS's temporary folder is
/// `/var/folders/<2>/<30>/T`.
@Test func aSocketsPathHasRoomBelowTheFolderOfARun() {
  #if os(macOS)
    let (machines, bytes, left) = (String(repeating: "t", count: 48), 103, 44)
  #else
    let (machines, bytes, left) = ("/tmp", 107, 92)
  #endif
  #expect(FolderOfTheRun.bytesOfASocketsPath == bytes)
  #expect(bytes - "\(machines)/\(FolderOfTheRun.newName())/".utf8.count == left)
}

@Test func aRunsNameIsToldFromEveryOther() {
  let name = FolderOfTheRun.newName()
  #expect(FolderOfTheRun.isAName(name))
  for other in ["", "og", "og+", "og+abcde", "og+abcdefg", "og+abc.ef", "og-abcdef", "x\(name)"] {
    #expect(!FolderOfTheRun.isAName(other), "\(other)")
  }
}

@Test func theMachinesFolderIsToldFromTheFolderOfTheRunAround() {
  let run = "/tmp/\(FolderOfTheRun.newName())"
  for (own, machines) in [
    ("/tmp", "/tmp"), (run, "/tmp"), ("\(run)/own", "\(run)/own"), ("/tmp/og", "/tmp/og"),
  ] {
    #expect(FolderOfTheRun.machinesFolder(whereItsOwnIs: own) == machines, "\(own)")
  }
}
