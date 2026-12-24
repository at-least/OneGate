import Foundation
import OneGate
import OneGateFixtures
import Testing

/// The open finding `n` of `kite`, a point of a range.
private func finding(_ n: Int) -> String {
  """
  ---
  state: open
  kind: range
  repository: kite
  reviewer: fake
  raised: 2026-12-20T10:00:00+0800
  ---
  # Point \(n)

  Its words.

  """
}

private func idOf(_ n: Int) -> String { "kite/range-a-fake-\(n)" }

private func findings(_ numbers: ClosedRange<Int>) -> [String: String] {
  Dictionary(uniqueKeysWithValues: numbers.map { ("\(idOf($0)).md", finding($0)) })
}

/// Nobody weighed the point, so it is told apart from one that did not hold, by which a reviewer would be judged.
@Test func aPointThatNobodyWeighedIsClosedAsNotTakenUp() throws {
  try withAReviewedRepository(findings: findings(1...1)) { reviewed in
    let (end, text) = try reviewed.review(
      "close", idOf(1), "not-taken-up", "the port stands still")
    #expect(end == .exited(0), "\(text)")
    let file = try reviewed.ofTheFindings("show", "main:\(idOf(1)).md")
    #expect(file.contains("\nstate: closed\n"), "\(file)")
    #expect(file.contains("\noutcome: not-taken-up\n"), "\(file)")
    #expect(
      file.hasSuffix("\n\nNot weighed, so not known to hold or not: the port stands still"),
      "\(file)")
    #expect(!file.contains("Did not hold"), "\(file)")
  }
}

/// As with no-fault, whoever reads the finding later is told why.
@Test func notTakenUpWithNoReasonIsRefused() throws {
  try withAReviewedRepository(findings: findings(1...1)) { reviewed in
    let (end, text) = try reviewed.review("close", idOf(1), "not-taken-up", " ")
    #expect(end == .exited(1), "\(text)")
    #expect(
      text.contains("nothing closed: not-taken-up takes why nobody weighed it: "), "\(text)")
    #expect(try reviewed.ofTheFindings("rev-list", "--count", "main") == "1")
  }
}
