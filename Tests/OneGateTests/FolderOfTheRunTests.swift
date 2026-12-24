import Foundation
import Testing

@testable import OneGateSteps

/// A test makes a socket in its temporary folder, and the system takes no longer path for one. macOS's temporary folder is
/// `/var/folders/<2>/<30>/T`, and a gate that a step starts has its folder in that of the gate it is in.
@Test func aSocketsPathHasRoomBelowTheFolderOfARunAndOfARunInsideIt() {
  let machines = FolderOfTheRun.nameOfAll == "og" ? String(repeating: "t", count: 48) : "/tmp"
  let run = FolderOfTheRun.path(in: machines)
  let inside = FolderOfTheRun.path(in: run)
  let left = [run, inside].map { FolderOfTheRun.bytesOfASocketsPath - $0.utf8.count - 1 }
  #if os(macOS)
    #expect(FolderOfTheRun.bytesOfASocketsPath == 103)
    #expect(left == [44, 34])
  #else
    #expect(FolderOfTheRun.bytesOfASocketsPath == 107)
    // of a user whose number has four digits, as the first of a machine
    #expect(left.allSatisfy { $0 >= 70 }, "\(left)")
  #endif
}
