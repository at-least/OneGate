import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// macOS dates an old report anew where it has no room for the one of a crash that comes later, so the file's date alone
/// does not tell a new one. One that does not say when its process crashed may be new.
@Test func theReportsOfARunAreThoseOfCrashesSinceItBegan() throws {
  try inFolder { folder in
    let start = Date(timeIntervalSince1970: 1_800_000_000)  // 2027-01-15 16:00 in Taipei
    func body(_ time: String) -> String { "{}\n{\"captureTime\": \"\(time)\"}" }
    for (name, seconds, text) in [
      ("before.ips", -1.0, body("2027-01-15 16:00:01.0000 +0800")),
      ("new.ips", 1, body("2027-01-15 16:00:00.5000 +0800")),
      ("new-elsewhere.ips", 1, body("2027-01-15 08:00:00.5000 +0000")),
      ("renewed.ips", 1, body("2027-01-15 15:59:59.9000 +0800")),
      ("timeless.ips", 1, "{}"), ("of-no-time.ips", 1, body("today")), ("after.spin", 1, "{}"),
    ] {
      try write([name: text], in: folder)
      try FileManager.default.setAttributes(
        [.modificationDate: start.addingTimeInterval(seconds)], ofItemAtPath: "\(folder)/\(name)")
    }
    let found = try crashReports(in: folder, since: start)
    #expect(
      found.written
        == ["new-elsewhere.ips", "new.ips", "of-no-time.ips", "timeless.ips"].map {
          "\(folder)/\($0)"
        })
    #expect(found.renewed == ["\(folder)/renewed.ips"])
    #expect(try crashReports(in: "\(folder)/none", since: start) == CrashReportsSince())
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
