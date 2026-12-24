import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

@Test func theReportsOfARunAreThoseWrittenSinceItBegan() throws {
  try inFolder { folder in
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    for (name, seconds) in [("before.ips", -1.0), ("after.ips", 1), ("after.spin", 1)] {
      try write([name: "{}"], in: folder)
      try FileManager.default.setAttributes(
        [.modificationDate: start.addingTimeInterval(seconds)], ofItemAtPath: "\(folder)/\(name)")
    }
    #expect(try crashReports(in: folder, since: start) == ["\(folder)/after.ips"])
    #expect(try crashReports(in: "\(folder)/none", since: start) == [])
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
