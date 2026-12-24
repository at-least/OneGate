import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// What `reading` makes of the lines that a git of the shell's lines `script` prints.
private func lines(of script: String, stoppingAfter seconds: Int = 600) throws -> [String] {
  try inFolder { folder in
    let git = "\(folder)/git"
    try Data("#!/bin/sh\n\(script)\n".utf8).write(to: URL(fileURLWithPath: git))
    try makeExecutable(git)
    return try reading(whatIsPrintedBy: [git], in: folder, stoppingAfter: seconds) { bytes in
      var lines: [String] = []
      while let line = try bytes.part(endedBy: UInt8(ascii: "\n")) {
        lines.append(String(decoding: line, as: UTF8.self))
      }
      return lines
    }
  }
}

/// As the git of a partial clone does whose origin takes the connection and then says nothing.
@Test(arguments: ["", "echo a line; "])
func aProgramThatSaysNothingMoreIsStoppedAtItsBoundWhileItsOutputIsRead(first: String) throws {
  let refused = try #require(throws: Refused.self) {
    try lines(of: "\(first)exec sleep 900", stoppingAfter: 1)
  }
  #expect(refused.end == .stopped(after: 1), "\(refused)")
}
