import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Foundation rounds such a time up to a second's billionth nanosecond, which the system refuses to set.
@Test func theTreeIsWrittenWhateverTheTimeOfGitsIndex() throws {
  let id = try inRepository(["a": "a"]) { folder in
    try run(
      ["touch", "-d", "2026-12-15T10:00:00.999999500", "\(folder)/.git/index"],
      output: .ofThisProcess, errors: .ofThisProcess)
    return try Repository(holding: folder).writeTree().id
  }
  #expect(id.count == 40)
}
