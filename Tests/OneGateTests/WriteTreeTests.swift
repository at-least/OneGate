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

/// One that git lists and the checkout lacks is none of the files. One in a folder that this user may not look into is there,
/// so the list is refused and is not one without it, by which a step that reads it would be skipped.
@Test func aFileThatIsThereAndIsNotReadIsNotLeftOutOfTheRepositorysFiles() throws {
  try inRepository(["a": "1", "gone": "1", "kept/b": "1"]) { folder in
    try FileManager.default.removeItem(atPath: "\(folder)/gone")
    let repository = try Repository(holding: folder)
    #expect(try repository.files().sorted() == ["a", "kept/b"])
    let kept = "\(folder)/kept"
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: kept)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: kept)
    }
    let refused = #expect(throws: NotRead.self) { try repository.files() }
    #expect(refused?.path.hasSuffix("/kept/b") == true)
  }
}
