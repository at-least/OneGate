import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private let commit = String(repeating: "ab12", count: 10)
private let reviewer = Reviewer(
  name: "fake", model: "a-model", program: "/bin/sh", words: [], copied: [], marks: [],
  environment: [:], planPrompt: "", rangePrompt: "", quotaSpent: "QUOTA SPENT", tell: [],
  atOnce: 1)

/// Each line of what is not reviewed, of a path's parts and of a baseline, as OneGate writes them beside the ranges'.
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
    BaselineLine.written(reviewer, at: commit),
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
  #expect(
    rangesFinished(lines: try newLines() + [range], passedOver: [])
      == [NamedRange(excluded: [commit], tip: commit)])
  #expect(rangesFinished(lines: try newLines(), passedOver: []) == [])
}

@Test func aPartsLineIsReadBackAsItWasWritten() throws {
  let read = try newLines().compactMap { PartLine($0) }
  let at = "2026-12-21T00:44:05+0800"
  #expect(
    read.map(\.end) == [
      .points(3), .quotaSpent, .failed(at: at, unread: nil),
      .failed(at: at, unread: .files(["a port/x"])),
    ])
  #expect(
    read.allSatisfy {
      $0.reviewer == "fake" && $0.path == "a port/" && $0.commit == commit
        && $0.part == RangePart(index: 2, of: 12)
    })
}

/// A path may hold words of hex digits, alone or behind a digit, and is read whole for all that: the hash behind it is told
/// by its length, of either kind of id.
@Test(arguments: [40, 64])
func aPathThatHoldsWordsOfHexDigitsIsReadWhole(digits: Int) throws {
  let commit = String(repeating: "ab12", count: digits / 4)
  for path in ["port 2 old/", "Phase a notes/", "a b c/", "port/"] {
    let line = try PartLine.written(
      reviewer, RangePart(index: 1, of: 2), of: path, at: commit, asked: ["\(path)x"],
      end: .points(3))
    let read = try #require(PartLine(line), "\(line)")
    #expect(read.path == path)
    #expect(read.commit == commit)
    #expect(read.end == .points(3))
  }
}

/// Two reviews may begin in one second, and the second would write over the answer that the first one's findings name.
@Test func eachReviewsAnswerHasAFileOfItsOwn() {
  for (begins, name) in [
    ("read-1-of-2", { nameOfATurnsAnswer(RangePart(index: 1, of: 2), at: commit, by: "fake") }),
    ("range", { nameOfARangesAnswer(endingAt: commit, by: "fake") }),
  ] {
    let names = (1...3).map { _ in name() }
    #expect(Set(names).count == 3, "\(names)")
    #expect(names.allSatisfy { $0.hasPrefix("\(commit)-\(begins)-20") }, "\(names)")
  }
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

private let day: TimeInterval = 24 * 60 * 60

/// The turns of a part one by one: a day after its own failed one it is due for a reviewer, and at once for another, with what
/// that left, three that left files give it up, whoever had them, and a spent quota or a fault of OneGate's own is none of
/// them, a spent quota no failure either, whenever it was noted.
@Test func whatIsLeftOfAPartFollowsFromItsTurns() throws {
  let failedAt = "2026-12-21T00:44:05+0800"
  let failed = try #require(rangeLineTime(failedAt))
  let firstDue = failed.addingTimeInterval(-day)
  let part = RangePart(index: 1, of: 2)
  func open(
    after ends: [PartEnd], ofOther: [PartEnd] = [], isNobodys: (String) -> Bool = { _ in false }
  ) throws -> (open: [OpenPart], finished: Int, ended: [RangePart]) {
    let turns = try (ends.map { ("fake", $0) } + ofOther.map { ("other", $0) }).map { name, end in
      try #require(
        PartLine(
          PartLine.written(
            Reviewer(
              name: name, model: "m", atOnce: 1, rangeCommits: 1, madeBy: .command(["x"])), part,
            of: "port/", at: commit, asked: ["a", "b"], end: end)))
    }
    return openParts([["a", "b"], ["c"]], turns: turns, firstDue: firstDue, isNobodys: isNobodys)
  }
  func leaving(_ files: [String]?) -> PartEnd { .failed(at: failedAt, why: "x", unread: files) }
  let second = OpenPart(
    part: RangePart(index: 2, of: 2), files: ["c"], firstDue: firstDue, failedAt: [:], cutShort: 0)
  func first(_ files: [String], failedBy: [String] = ["fake"], cutShort: Int) -> OpenPart {
    OpenPart(
      part: part, files: files, firstDue: firstDue,
      failedAt: Dictionary(uniqueKeysWithValues: failedBy.map { ($0, failed) }), cutShort: cutShort)
  }
  #expect(try open(after: []).open == [first(["a", "b"], failedBy: [], cutShort: 0), second])
  let once = try open(after: [leaving(["b"])]).open
  #expect(once == [first(["b"], cutShort: 1), second])
  #expect(once[0].due(for: "fake") == failed.addingTimeInterval(day))
  #expect(once[0].due(for: "other") == firstDue)
  #expect(try open(after: [leaving(nil)]).open == [first(["a", "b"], cutShort: 0), second])
  let spent = PartEnd.quotaSpent(at: "2026-12-23T00:44:05+0800")
  #expect(
    try open(after: [spent]).open == [first(["a", "b"], failedBy: [], cutShort: 0), second])
  #expect(try open(after: [leaving(["b"]), spent]).open == [first(["b"], cutShort: 1), second])
  for (own, others) in [(3, 0), (1, 2)] {
    let turns = [leaving(["a", "b"]), leaving(["b"]), leaving(["b"])]
    let thrice = try open(after: Array(turns[..<own]), ofOther: Array(turns[own...])).open
    #expect(
      thrice == [
        first(["b"], failedBy: others > 0 ? ["fake", "other"] : ["fake"], cutShort: 3), second,
      ])
    #expect(thrice.map(\.isGivenUp) == [true, false])
  }
  for finished in [
    try open(after: [leaving(["b"]), .points(0)]),
    try open(after: [leaving(["b"])], ofOther: [.points(0)]),
  ] {
    #expect(finished.open == [second])
    #expect(finished.finished == 1)
  }
  #expect(try open(after: [], isNobodys: { $0 != "b" }).open.map(\.files) == [["b"]])
}

/// Two reviewers' ranges may overlap so that neither begins where an entry stands and ends where it is gone, by which no line says
/// that it went: what the one passed over is read all the same, as it stands at the first reviewed commit without the entry.
@Test func anEntryThatWentBetweenTwoReviewersRangesIsReadThoughNoLineSaysSo() throws {
  try inRepository(["port/a": "0\n"]) { folder in
    func made(_ value: String, isReviewed: Bool) throws -> String {
      let entry = #"{ "path": "port/", "why": "the port stands still" }"#
      try write(
        [
          "port/a": "\(value)\n",
          "one-gate.json": "{ \"not-reviewed\": [\(isReviewed ? "" : entry)], \"parts\": [] }\n",
        ], in: folder)
      try OneGateFixtures.commit(value, in: folder)
      let made = try gitAnswer(["rev-parse", "HEAD"], in: folder)
      let branch = "refs/remotes/origin/main"
      try git(["update-ref", branch, made], in: folder)
      try git(["symbolic-ref", "refs/remotes/origin/HEAD", branch], in: folder)
      return made
    }
    let start = try made("1", isReviewed: false)
    let opened = try made("2", isReviewed: true)
    let closed = try made("3", isReviewed: false)
    let again = try made("4", isReviewed: true)
    try noted("fake m start \(start)", on: start, in: folder)
    try noted("fake m range \(start)..\(closed) 0", on: closed, in: folder)
    try noted("fake m not-reviewed \(start)..\(closed) 2 port/", on: closed, in: folder)
    #expect(try pathsBeingRead(in: folder).reads.map(\.path) == [])
    try noted("other m range \(opened)..\(again) 0", on: again, in: folder)
    let reads = try pathsBeingRead(in: folder).reads
    #expect(reads.map(\.path) == ["port/"])
    #expect(reads.map(\.commit) == [again])
    #expect(reads.first?.open.count == 1)
    // and once, by whoever reads it
    try noted("other m read-part-1-of-1 port/ \(again) 0", on: again, in: folder)
    #expect(try pathsBeingRead(in: folder).reads.allSatisfy { $0.open.isEmpty })
    // those of branches that never landed as they were, in one line
    for digit in ["a", "b"] {
      let gone = String(repeating: digit, count: 40)
      try noted("fake m not-reviewed-went \(start)..\(gone) port/", on: start, in: folder)
    }
    #expect(
      try pathsBeingRead(in: folder).said == [
        "2 entries went from \"not-reviewed\" in commits that refs/remotes/origin/main does not reach, so their paths are not "
          + "read whole there"
      ])
  }
}

/// A path that stood still for years has more commits than a turn can look at: the newest are given, and that there are older
/// ones is known.
@Test func thePatchesOfAPartHaveABound() throws {
  try inRepository(["port/a": "0\n", "app": "0\n"]) { folder in
    func made(_ files: [String: String]) throws -> String {
      try write(files, in: folder)
      try OneGateFixtures.commit("x", in: folder)
      return try answer(git(["rev-parse", "HEAD"]), in: folder)
    }
    let start = try answer(git(["rev-parse", "HEAD"]), in: folder)
    let port = try (1...3).map { try made(["port/a": "\($0)\n"]) }
    let tip = try made(["app": "1\n"])
    let branch = "refs/remotes/origin/main"
    try OneGateFixtures.git(["update-ref", branch, tip], in: folder)
    try OneGateFixtures.git(["symbolic-ref", "refs/remotes/origin/HEAD", branch], in: folder)
    try OneGateFixtures.git(
      [
        "notes", "--ref", "\(reviewNotesFetched)fake", "add", "-m",
        "fake a-model not-reviewed \(start)..\(tip) 3 port/", tip,
      ], in: folder)
    let read = PathBeingRead(
      path: "port/", commit: tip, parts: [["port/a"]], finished: 0, open: [], ended: 0)
    let all = try CommitsPassedOver(of: ["port/a"], in: read, in: folder)
    #expect(all.commits == port)
    #expect(!all.leavesOutOlder)
    let some = try CommitsPassedOver(of: ["port/a"], in: read, in: folder, atMost: 2)
    #expect(some.commits == Array(port.suffix(2)))
    #expect(some.leavesOutOlder)
  }
}

/// A partial or a broken clone may lack the tree that says whether there are entries: that is no answer that there are none,
/// by which a range would note each entry as gone.
@Test func aTreeThatTheCloneLacksIsNotOneWithoutEntries() throws {
  try inRepository(["one-gate.json": "{}\n"]) { folder in
    let head = try answer(git(["rev-parse", "HEAD"]), in: folder)
    #expect(try pathsNotReviewed(at: head, in: folder).entries == [])
    let tree = try answer(git(["rev-parse", "HEAD^{tree}"]), in: folder)
    try FileManager.default.removeItem(
      atPath: "\(folder)/.git/objects/\(tree.prefix(2))/\(tree.dropFirst(2))")
    #expect(throws: Refused.self) { try pathsNotReviewed(at: head, in: folder) }
  }
}
