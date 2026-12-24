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
  #expect(kept("a", in: "/dev/null/no").hasPrefix("all it printed is kept nowhere: "))
  #expect(kept("", in: "/dev/null/no").isEmpty)
}
