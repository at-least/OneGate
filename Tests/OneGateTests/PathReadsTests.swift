import Foundation
import Testing

@testable import OneGate

private let commit = String(repeating: "ab12", count: 10)
private let reviewer = Reviewer(
  name: "fake", model: "a-model", program: "/bin/sh", words: [], copied: [], marks: [],
  environment: [:], planPrompt: "", rangePrompt: "", quotaSpent: "QUOTA SPENT", tell: [])

/// Each line of what is not reviewed and of a path's parts, as OneGate writes them beside the ranges'.
private func newLines() throws -> [String] {
  let part = RangePart(index: 2, of: 12)
  func line(_ end: PartEnd) throws -> String {
    try PartLine.written(
      reviewer, part, of: "a port/", at: commit, asked: ["a port/x", "a port/y"], end: end)
  }
  return [
    "fake a-model not-reviewed \(commit)..\(commit) 3 a port/",
    "fake a-model not-reviewed-came \(commit)..\(commit) a port/",
    "fake a-model not-reviewed-went \(commit)..\(commit) a port/",
    try line(.points(3)), try line(.quotaSpent(at: "2026-12-21T00:44:05+0800")),
    try line(.failed(at: "2026-12-21T00:44:05+0800", why: "x", unread: nil)),
    try line(.failed(at: "2026-12-21T00:44:05+0800", why: "x", unread: ["a port/x"])),
  ]
}

/// The machines are not all of one version: what an older one reads, by `RangeLine` alone, takes none of these lines for a
/// range's, a start or an end of one, nor for a plan's.
@Test func anOlderOneGateReadsNoRangeInTheNewLines() throws {
  for line in try newLines() {
    #expect(RangeLine(line) == nil, "\(line)")
    #expect(!isAFinishedPlanReview(line), "\(line)")
  }
  let range = "fake a-model range \(commit)..\(commit) 0"
  #expect(rangesBeganAfter(by: "fake", lines: try newLines() + [range]) == [commit])
  #expect(rangesBeganAfter(by: "fake", lines: try newLines()) == [])
}

@Test func aPartsLineIsReadBackAsItWasWritten() throws {
  let read = try newLines().compactMap { PartLine($0, of: "fake") }
  let at = "2026-12-21T00:44:05+0800"
  #expect(
    read.map(\.end) == [
      .points(3), .failed(at: at, unread: nil), .failed(at: at, unread: nil),
      .failed(at: at, unread: .files(["a port/x"])),
    ])
  #expect(
    read.allSatisfy {
      $0.path == "a port/" && $0.commit == commit && $0.part == RangePart(index: 2, of: 12)
    })
  #expect(try newLines().compactMap { PartLine($0, of: "another") }.isEmpty)
}

/// Names that would make the line no whole one are not given up for others: each file of the turn is read again.
@Test func aFileWhosePathHoldsAKeyIsInNoNote() throws {
  let key = "ghp_" + String(repeating: "aB3dE6gH9", count: 4)
  let line = try PartLine.written(
    reviewer, RangePart(index: 1, of: 1), of: "port/", at: commit,
    asked: ["port/\(key)", "port/x"],
    end: .failed(at: "2026-12-21T00:44:05+0800", why: "x", unread: ["port/\(key)"]))
  #expect(line.hasSuffix("; not read: all"), "\(line)")
}

@Test func aPathIsSplitInItsOrderIntoPartsOfTheBound() {
  // each path is one byte, and a line's end with it another
  let files = [("a", 48), ("b", 48), ("c", 1), ("d", 900), ("e", 0), ("f", 96)]
  #expect(
    partsOfAPath(files.map { (path: $0.0, bytes: $0.1) }, atMost: 100)
      == [["a", "b"], ["c"], ["d"], ["e", "f"]])
  #expect(partsOfAPath([]) == [])
}

@Test(
  arguments: [
    ("Not read: none\nPoints raised: 0", []),
    ("Not read: none\n\nPoints raised: 0\n", []),
    ("Not read: port/x\nPoints raised: 0", ["port/x"]),
    ("Not read: `port/x`\nNot read: ./port/z z\nPoints raised: 0", ["port/x", "port/z z"]),
    ("Not read: /review/repository/kite/port/y\nPoints raised: 0", ["port/y"]),
    ("Not read: port/\nPoints raised: 0", ["port/x", "port/y", "port/z z"]),
    ("Not read: none\nNot read: port/y\nPoints raised: 0", ["port/y"]),
    ("Points raised: 0", nil),
    ("Not read: none\nOne thing more.\nPoints raised: 0", nil),
    ("Not read: port/none-such\nPoints raised: 0", nil),
    ("Not read: port/x\nNot read: the rest\nPoints raised: 0", nil),
  ] as [(String, [String]?)])
func whatATurnDidNotReadIsWhatItsLastLinesName(answer: String, unread: [String]?) throws {
  #expect(
    try filesNotRead(answer, of: ["port/x", "port/y", "port/z z"], repository: "kite") == unread)
}
