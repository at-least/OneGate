import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// macOS dates an old report anew where it has no room for the one of a crash that comes later, so a file's date does not
/// tell a new one, and it writes a report some time after the crash, so the time of that does not either.
@Test func theReportsOfARunAreThoseThatWereNotThereAsItBegan() throws {
  try inFolder { folder in
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func date(_ name: String, _ seconds: Double) throws {
      try FileManager.default.setAttributes(
        [.modificationDate: start.addingTimeInterval(seconds)], ofItemAtPath: "\(folder)/\(name)")
    }
    try write(["old.ips": "{}", "renewed.ips": "{}", "old.spin": "{}"], in: folder)
    for name in ["old.ips", "renewed.ips"] { try date(name, -9) }
    let before = try CrashReportsHeld(in: folder)
    try write(["new.ips": "{}", "late.ips": "{}", "new.spin": "{}"], in: folder)
    try date("late.ips", -1)
    try date("renewed.ips", 1)
    let now = try CrashReportsHeld(in: folder)
    #expect(now.written(since: before) == ["\(folder)/late.ips", "\(folder)/new.ips"])
    #expect(now.renewed(since: before) == ["\(folder)/renewed.ips"])
    let none = try CrashReportsHeld(in: "\(folder)/none")
    #expect(none.written(since: before) == [])
    #expect(now.written(since: none).count == 4)
  }
}

/// A report writes them in small letters.
@Test func aProgramBuiltForTwoProcessorsHasTwoIdentifiers() {
  let printed = """
    UUID: 44BC71DD-0C9E-353E-A260-403979B6CCD2 (arm64) /a b/ProbeTests.xctest/Contents/MacOS/ProbeTests
    UUID: 0F0EE4B2-1B5E-3B1D-9C1A-0A53E1D6D0C5 (x86_64) /a b/ProbeTests.xctest/Contents/MacOS/ProbeTests
    """
  #expect(
    buildIdentifiers(printedByDwarfdump: printed) == [
      "44bc71dd-0c9e-353e-a260-403979b6ccd2", "0f0ee4b2-1b5e-3b1d-9c1a-0a53e1d6d0c5",
    ])
}
