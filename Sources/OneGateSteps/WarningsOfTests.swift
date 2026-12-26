import Foundation

/// How many of the warnings that a run's tests recorded are told, the first in the order they were printed, or in that of the
/// result bundle.
package let warningsTold = 20

/// How much of one warning is told, its test and its place with it, as `PartOfAText` counts characters.
package let charactersOfAWarningTold = 500

/// What a step says, a line each, of the warnings that Swift Testing says in `output` its tests recorded
/// (`Issue.record(_:severity: .warning)`), nothing where there is none: how many there were, then each, up to
/// `warningsTold`. A warning fails no test, so nothing else tells of it. Where something is left out it is said, and the
/// whole output is kept and named, as that of a program that failed.
///
/// A run counts its tests' warnings in its last line too, and so many are told of where the words of some were not read, as
/// where a line of errors was written in the middle of one. It counts none that a suite recorded, whose words may be read
/// all the same.
func saidOfWarnings(in output: String, keptIn folder: String = failuresFolder) -> [String] {
  let warnings = swiftTestsWarnings(output)
  let count = max(warnings.count, swiftTestRuns(in: output).reduce(0) { $0 + $1.warnings })
  if count == 0 { return [] }
  return saidOfWarnings(
    warnings, of: count,
    otherwiseLeftOut: count > warnings.count
      ? "\(count - warnings.count) that the run counts and whose words were not found in its output"
      : "",
    firstLine: "its tests recorded \(count) warning\(count == 1 ? "" : "s")"
  ) { kept(output, in: folder) }
}

/// The line `firstLine` of all the `count` warnings, what of them is left out and where `keptWhole` keeps it, then those of
/// `warnings` that are told, a line each.
private func saidOfWarnings(
  _ warnings: [String], of count: Int, otherwiseLeftOut: String, firstLine: String,
  keptWhole: () -> String
) -> [String] {
  let told = warnings.prefix(warningsTold).map {
    cutWithoutKeys(onOneLineWithoutKeys($0), to: .firstCharacters(charactersOfAWarningTold))
  }
  let cut = told.count(where: \.leavesOut)
  let leftOut = [
    warnings.count > told.count
      ? "\(warnings.count - told.count) past the first \(told.count)" : "",
    cut > 0 ? "the end of \(cut) longer than \(charactersOfAWarningTold) characters" : "",
    otherwiseLeftOut,
  ].filter { !$0.isEmpty }
  return [
    firstLine
      + (leftOut.isEmpty
        ? "" : ", of which are left out here: \(leftOut.joined(separator: ", ")); \(keptWhole())")
  ] + told.map { "warning: \($0.text)\($0.leavesOut ? "…" : "")" }
}

/// What a result bundle's list of its tests says of the warnings of one: each beneath the test, its argument or its try,
/// where that recorded one, and where it recorded more, one node that says so and holds none of them. `xcresulttool get
/// test-results test-details` has those.
struct WarningsInTheRecord {
  /// `Bundle/Suite/name()`, or the bundle of a warning that is in no test.
  let test: String
  /// By which xcresulttool takes the test, nil where the record gives none.
  let identifier: String?
  /// Each as `swiftTestsWarnings` gives one: the test with its arguments, the place, and the words.
  var told: [String]
  /// Whether some are left out of `told`.
  var hasMore: Bool
}

extension XcodeTestNode {
  /// The type of a warning's node, be it of `Issue.record(_:severity:)`, of an `XCTIssue`, or of what Xcode itself, or a
  /// library by the system's log, warns of as a test runs, which nothing in the node tells apart.
  static let warning = "Runtime Warning"

  /// The name of the node that stands for more than one, as Xcode 27.2 writes it. It has no place.
  private static let several = "Multiple Runtime Warnings"

  private func isOfSeveral() -> Bool {
    nodeType == Self.warning && name == Self.several && sourceLocation == nil
  }

  fileprivate func hasSeveralWarningsInOne() -> Bool {
    isOfSeveral() || (children ?? []).contains { $0.hasSeveralWarningsInOne() }
  }

  /// The warnings in it whose words it holds.
  fileprivate func warnings(of test: String) -> [String] {
    if nodeType == Self.warning {
      if isOfSeveral() { return [] }
      let line = sourceLocation?.lineNumber ?? 0
      let place = (sourceLocation?.filePath).map {
        " at \(URL(fileURLWithPath: $0).lastPathComponent)\(line > 0 ? ":\(line)" : "")"
      }
      // which says no more than that it was recorded, where words follow
      let words = name.hasPrefix(wordsOfItsOwn) ? name.dropFirst(wordsOfItsOwn.count) : name[...]
      return ["\(test)\(place ?? ""):\n\(words)"]
    }
    // the values alone, in the order of the test's parameters
    let run = nodeType == "Arguments" ? "\(test) with the arguments \(name)" : test
    return (children ?? []).flatMap { $0.warnings(of: run) }
  }
}

/// How the words begin that a test recorded a warning with by `Issue.record`.
private let wordsOfItsOwn = "Issue recorded: "

extension XcodeTestsRan {
  mutating func keepWarnings(of node: XcodeTestNode, named test: String) {
    let (told, hasMore) = (node.warnings(of: test), node.hasSeveralWarningsInOne())
    if told.isEmpty, !hasMore { return }
    // a record may have a node for each of a test's runs, and what is asked of the test answers for all of them
    if let at = warnings.firstIndex(where: { $0.test == test }) {
      warnings[at].told += told
      warnings[at].hasMore = warnings[at].hasMore || hasMore
      return
    }
    warnings.append(
      WarningsInTheRecord(
        test: test, identifier: node.nodeIdentifierURL ?? node.nodeIdentifier, told: told,
        hasMore: hasMore))
  }
}

/// `json` is what `xcresulttool get test-results test-details` prints of the test: a tree for each of its runs. Refused where
/// it does not hold each warning by itself, as it is asked for that.
func xcodesWarnings(ofTheTest test: String, in json: Data) throws -> [String] {
  struct Details: Decodable { let testRuns: [XcodeTestNode] }
  let runs = try JSONDecoder().decode(Details.self, from: json).testRuns
  let warnings = runs.flatMap { $0.warnings(of: test) }
  guard !warnings.isEmpty, !runs.contains(where: { $0.hasSeveralWarningsInOne() }) else {
    throw Refused("it does not hold each warning of \(test) by itself")
  }
  return warnings
}

/// `json` is what `xcresulttool get test-results summary` prints: the words of every warning, with no test and no line.
func wordsOfXcodesWarnings(inTheSummary json: Data) throws -> [String] {
  struct Summary: Decodable {
    struct Warning: Decodable { let message: String }
    let runtimeWarnings: [Warning]?
  }
  return try JSONDecoder().decode(Summary.self, from: json).runtimeWarnings?.map(\.message) ?? []
}

/// What an `xcodebuild-test` says of the warnings that the record of its run holds, in the bounds that `saidOfWarnings` of a
/// printed one has. `record` answers what `xcresulttool get test-results` prints for the words it is given. It is asked for
/// each test that recorded several at once, until as many warnings are read as are told, and then for the number of all. The
/// first answer that cannot be read is said and ends the questions, and fails nothing, as no run is judged by a warning.
func saidOfXcodesWarnings(
  _ recorded: [WarningsInTheRecord], keptIn folder: String = failuresFolder,
  asking record: ([String]) throws -> Data
) -> [String] {
  var warnings: [String] = []
  var notRead: [WarningsInTheRecord] = []
  var why: String?
  func answer(_ words: [String], _ read: (Data) throws -> [String]) -> [String]? {
    if why != nil { return nil }
    do { return try read(record(words)) } catch {
      why =
        "as xcresulttool's \(words[0]) of the run's record was not read: \(onOneLineWithoutKeys("\(error)"))"
      return nil
    }
  }
  for test in recorded {
    if test.hasMore, warnings.count < warningsTold, let identifier = test.identifier,
      let all = answer(
        ["test-details", "--test-id", identifier],
        { try xcodesWarnings(ofTheTest: test.test, in: $0) })
    {
      warnings += all
    } else {
      warnings += test.told
      if test.hasMore { notRead.append(test) }
    }
  }
  if warnings.isEmpty, notRead.isEmpty { return ["the run's record holds no warning of its tests"] }
  let every =
    notRead.isEmpty
    ? [] : answer(["summary"]) { try wordsOfXcodesWarnings(inTheSummary: $0) } ?? []
  let count = max(warnings.count, every.count)
  let isWhole = notRead.isEmpty || !every.isEmpty
  let ofTheseTests =
    (isWhole ? "\(count - warnings.count)" : "those")
    + " of \(notRead.count) test\(notRead.count == 1 ? "" : "s") that recorded several each"
  return saidOfWarnings(
    warnings, of: count,
    otherwiseLeftOut: ([notRead.isEmpty ? nil : ofTheseTests, why] as [String?]).compactMap(\.self)
      .joined(separator: ", "),
    firstLine:
      "the run's record holds \(isWhole ? "" : "at least ")\(count) warning\(count == 1 ? "" : "s") of its tests (any "
      + "that Xcode itself gave as they ran is among them, as the record does not tell them apart)"
  ) {
    kept(
      (warnings
        + (notRead.isEmpty
          ? [] : ["the tests that recorded more: \(notRead.map(\.test).joined(separator: ", "))"])
        + (every.isEmpty ? [] : ["the words of every warning, with no test:"] + every))
        .joined(separator: "\n"), as: "the words of those read", in: folder)
  }
}
