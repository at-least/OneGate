import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Told that its program is gone, a run would begin nothing more and leave the rest to a new version that nobody installed.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user")
)
func aProgramThatCannotBeLookedAtIsNotToldAsGone() throws {
  try inFolder { folder in
    let bin = "\(folder)/bin"
    let named = "\(bin)/one-gate"
    try FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: false)
    try FileManager.default.createSymbolicLink(
      atPath: named, withDestinationPath: try ownProgram())
    var program = try ProgramOfARun(startedAs: named)
    #expect(program.path == named)
    #expect(try program.whyReplaced() == nil)
    func give(_ rights: Int) throws {
      try FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: bin)
    }
    try give(0)
    let refused = Result { try program.whyReplaced() }
    try give(0o700)
    #expect {
      try refused.get()
    } throws: {
      ($0 as? NotRead)?.path == named && ($0 as? NotRead)?.why == "Permission denied"
    }
    try FileManager.default.removeItem(atPath: named)
    #expect(
      try program.whyReplaced()
        == "there is no \(named) any more, the program this run was started by")
  }
}
