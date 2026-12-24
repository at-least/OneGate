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

private let id = "44bc71dd-0c9e-353e-a260-403979b6ccd2"

/// The head of a file for one processor with one load command of a UUID, `kind` being what its header says it is.
private func program(kind: UInt32, of processor: UInt32 = 0x0100_000c) -> [UInt8] {
  func bytes(_ number: UInt32) -> [UInt8] {
    (0..<4).map { UInt8(truncatingIfNeeded: number >> ($0 * 8)) }
  }
  let digits = Array(id.filter { $0 != "-" })
  let uuid = stride(from: 0, to: 32, by: 2).map {
    UInt8(String(digits[$0...$0 + 1]), radix: 16) ?? 0
  }
  return [0xfeed_facf, processor, 0, kind, 2, 32, 0, 0, 0x2a, 8].flatMap(bytes)
    + bytes(0x1b) + bytes(24) + uuid
}

/// What a process may load has a UUID, and an object file, whose UUID no report names, a script and a Java class are none.
@Test func theUUIDOfAProgramIsReadOfEachProcessorItIsFor() throws {
  func big(_ number: UInt32) -> [UInt8] {
    (0..<4).reversed().map { UInt8(truncatingIfNeeded: number >> ($0 * 8)) }
  }
  let one = program(kind: 6)
  let two =
    [0xcafe_babe, 2, 0, 0, 64, UInt32(one.count), 3, 0, 0, 64 + UInt32(one.count), 64, 3].flatMap(
      big)
  let forTwo = two + [UInt8](repeating: 0, count: 64 - two.count) + one + program(kind: 2)
  for (bytes, wanted) in [
    (one, [id]), (program(kind: 2), [id]), (program(kind: 8), [id]), (forTwo, [id, id]),
    (Array(one.prefix(40)), []), (program(kind: 1), nil), (big(0xcafe_babe) + big(61), nil),
    (Array("#!/bin/sh\n".utf8), nil), ([], nil),
  ] as [([UInt8], [String]?)] {
    try inFolder { folder in
      try Data(bytes).write(to: URL(fileURLWithPath: "\(folder)/file"))
      #expect(try identifiers(ofTheProgram: "\(folder)/file") == wanted, "\(bytes.prefix(16))")
    }
  }
}

#if os(macOS)
  @Test func theUUIDsReadAreThoseDwarfdumpNames() throws {
    for file in ["/bin/ls", "/usr/bin/true"] {
      let printed = try answer(["xcrun", "dwarfdump", "--uuid", file])
      let named = printed.split(separator: "\n").compactMap {
        $0.split(separator: " ").dropFirst().first?.lowercased()
      }
      #expect(try identifiers(ofTheProgram: file) == named)
    }
  }
#endif
