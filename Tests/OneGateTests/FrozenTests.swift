import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Each breaks the standard, and so does the plain file beside them.
private let migration = "-- user decision \("2026-10-12"): one per provider\nselect 1;\n"
private let script = "echo  'laid out otherwise'\n"

private func sum(_ file: String, in folder: String) throws -> String {
  try sha256(of: "\(folder)/\(file)")
}

@Test func aFrozenFileIsHeldToItsBytesAndToNoRuleOfTheStandard() throws {
  try inRepository(["sql/001.sql": migration, "old.sh": script]) { folder in
    let frozen = [
      "sql/001.sql": try sum("sql/001.sql", in: folder), "old.sh": try sum("old.sh", in: folder),
    ]
    #expect(throws: Refused.self) { try refuseWhatIsNotTheStandard(repository: folder) }
    try refuseWhatIsNotTheStandard(repository: folder, frozen: frozen)
    // nor does the mend of the layout change it
    #expect(try rewriteToTheStandard(repository: folder, frozen: Set(frozen.keys)) == [])

    // the list is no way round a rule for a file beside them
    try write(["sql/002.sql": migration], in: folder)
    #expect(throws: Refused.self) {
      try refuseWhatIsNotTheStandard(repository: folder, frozen: frozen)
    }
  }
}

@Test func aFrozenFileChangedOrGoneIsRefusedWithItsFix() throws {
  try inRepository(["a.sql": "select 1;\n", "b.sql": "select 2;\n"]) { folder in
    let kept = try sum("a.sql", in: folder)
    func said(_ frozen: [String: String]) -> String? {
      do { try refuseFrozenFilesChanged(frozen, repository: folder) } catch { return "\(error)" }
      return nil
    }
    #expect(said(["a.sql": kept]) == nil)
    #expect(said(["a.sql": "1234"])?.contains("no SHA-256: the file's is \(kept)") == true)
    #expect(
      said(["gone.sql": kept])?.contains(
        "gone.sql is frozen by \"frozen\" of one-gate.json and is not")
        == true)
    try write(["a.sql": "select 3;\n"], in: folder)
    #expect(
      said(["./a.sql": kept])?.contains(
        "./a.sql is frozen by \"frozen\" of one-gate.json and is not") == true
    )
    let both = said(["a.sql": kept, "b.sql": kept])
    #expect(
      both?.contains("a.sql is frozen by \"frozen\" of one-gate.json and was changed") == true)
    #expect(both?.contains("wanted \(kept)") == true)
    // one run names every one
    #expect(both?.contains("b.sql is frozen") == true)
  }
}

/// A frozen file is hashed whatever its name: one that begins with `-` is no option of the hashing program, and one
/// whose name holds `\`, which sha256sum marks with a `\` before the hash, is still held to its own.
@Test func aFrozenFileOfAnyNameIsHeldToItsOwnHash() throws {
  try inRepository(["-a.sql": "select 1;\n", #"b\c.sql"#: "select 1;\n"]) { folder in
    // printf 'select 1;\n' | sha256sum
    let selectOne = "4a45092ccf992ea92250053a80b931b787924ba61648f420555511b84f10ab6c"
    try refuseFrozenFilesChanged(["-a.sql": selectOne, #"b\c.sql"#: selectOne], repository: folder)
  }
}
