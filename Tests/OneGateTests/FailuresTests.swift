import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

@Test func allAFailedProgramPrintedIsKeptInAFileItsRefusalNamesForFourteenDays() throws {
  try inFolder { folder in
    let first = kept("a\nb", in: folder)
    let path = String(try #require(first.components(separatedBy: "all it printed: ").last))
    #expect(path.hasPrefix("\(folder)/"))
    #expect(try String(contentsOfFile: path, encoding: .utf8) == "a\nb")
    let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
    #expect(mode == 0o600)

    let day = 24.0 * 3600
    _ = kept("c", in: folder, now: Date(timeIntervalSinceNow: 13 * day))
    #expect(FileManager.default.fileExists(atPath: path))
    _ = kept("d", in: folder, now: Date(timeIntervalSinceNow: 15 * day))
    #expect(!FileManager.default.fileExists(atPath: path))
  }
}

@Test func aFailureThatCannotBeKeptIsSaidAndIsStillARefusal() {
  #expect(
    kept("a", in: "/dev/null/no")
      == "all it printed is kept nowhere: /dev/null/no cannot be made: Not a directory")
  #expect(kept("", in: "/dev/null/no").isEmpty)
}

/// The names of the folder are read, and none of its files may be looked at: no file is made there either, for the same cause.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a file whatever its rights, so none is refused: run this test as another user")
)
func whyAFailureIsKeptNowhereIsSaidWhereAnOldOneIsNotLookedAt() throws {
  try inFolder { folder in
    try write(["kept/old": ""], in: folder)
    let closed = "\(folder)/kept"
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: closed)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed)
    }
    let said = kept("a", in: closed)
    #expect(
      said.hasPrefix(
        "all it printed is kept nowhere: \(closed)/old was not read, as the system answered Permission denied"
      ), "\(said)")
  }
}

/// A record that is lost was not said to be, as if the run had written none.
@Test func theRecordOfARefusedRunIsNamedWhereItIsKeptOrSaidToBeKeptNowhere() throws {
  try inFolder { folder in
    let (bundle, failures) = ("\(folder)/run.xcresult", "\(folder)/failures")
    #expect(keptRecord(bundle, as: "a.xcresult", in: failures).isEmpty)
    try write(["run.xcresult/Info.plist": "the record"], in: folder)
    #expect(
      keptRecord(bundle, as: "a.xcresult", in: "/dev/null/no")
        == " (the run's whole record is kept nowhere, as it cannot be moved to /dev/null/no/a.xcresult: Not a directory)"
    )
    #expect(
      keptRecord(bundle, as: "a.xcresult", in: failures)
        == " (the run's whole record: \(failures)/a.xcresult)")
    #expect(
      try String(contentsOfFile: "\(failures)/a.xcresult/Info.plist", encoding: .utf8)
        == "the record")
  }
}
