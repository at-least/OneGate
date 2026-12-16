import Foundation

/// `options` are the build's, the build system's among them: the list reads what that build made. `seconds` bound each
/// of the two programs it runs.
public func swiftTests(
  package: String, options: [String] = [], stoppingAfter seconds: Int = programBound
)
  throws -> [String: Int]
{
  let targets = try swiftTestTargets(
    description: try answer(
      ["swift", "package", "describe", "--type", "json"], in: package, stoppingAfter: seconds))
  guard !targets.isEmpty else {
    throw Refused(
      "the package in \(package) has no test target: add one (.testTarget) to its Package.swift")
  }
  let counts = swiftTestsByTarget(
    list: try answer(
      ["swift", "test", "list", "--skip-build"] + options, in: package, stoppingAfter: seconds))
  let empty = targets.filter { counts[$0.c99name] == nil }
  guard empty.isEmpty else {
    let named = empty.map { "\($0.name) (\($0.path))" }.joined(separator: ", ")
    throw Refused(
      "the test targets of \(package) that hold no test, \(named): write a test in each, or delete the target from "
        + "Package.swift; or build the tests again (swift build --build-tests) when they were written after the last build"
    )
  }
  return counts
}

private struct SwiftTarget: Decodable {
  let name: String
  let c99name: String
  let path: String
  let type: String
}

private func swiftTestTargets(description: String) throws -> [SwiftTarget] {
  struct Package: Decodable {
    let targets: [SwiftTarget]
  }
  return try JSONDecoder().decode(Package.self, from: Data(description.utf8)).targets.filter {
    $0.type == "test"
  }
}

func swiftTestsByTarget(list: String) -> [String: Int] {
  var counts: [String: Int] = [:]
  // a test's name may hold spaces, as a raw identifier: what the build prints is told by the line's shape
  for listed in list.split(separator: "\n") {
    // two tests of one name are each listed with their file after them: Target.name()/File.swift:261:2
    let line =
      listed.range(of: #"\(\)/[^/]+\.swift:[0-9]+:[0-9]+$"#, options: .regularExpression).map {
        listed[..<listed.index($0.lowerBound, offsetBy: 2)]
      } ?? listed
    let target = line.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
    guard !target.isEmpty, line.dropFirst(target.count).first == ".", line.hasSuffix(")") else {
      continue
    }
    counts[String(target), default: 0] += 1
  }
  return counts
}

/// A test target that ran no test would exit 0 too, and one run cannot stand for two targets of one count. The default
/// build system runs each target in a run of its own, the native one every target in one.
public func swiftTestsPassed(_ output: String, counts: [Int]) -> Bool {
  let runs = swiftTestRuns(in: output).map(\.tests)
  return !counts.isEmpty && swiftTestRuns(in: output).allSatisfy { $0.passed && $0.tests > 0 }
    && (runs.sorted() == counts.sorted() || runs == [counts.reduce(0, +)])
}

public func refuseSwiftTestsOtherThan(_ counts: [String: Int], end: End, output: String) throws {
  if end == .exited(0), swiftTestsPassed(output, counts: Array(counts.values)) { return }
  let runs = swiftTestRuns(in: output)
  let said: String
  if end != .exited(0) || runs.contains(where: { !$0.passed }) {
    let wanted = counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
    said =
      "swift test ended with \(end)\(end == .exited(0) ? " and a run failed" : ""): mend what failed, as each "
      + "test target's tests were to run and pass, \(wanted.joined(separator: ", "))"
  } else {
    var unmatched = runs.map(\.tests)
    var missed: [String] = []
    for (target, tests) in counts.sorted(by: { $0.key < $1.key }) {
      if let run = unmatched.firstIndex(of: tests) {
        unmatched.remove(at: run)
      } else {
        missed.append("\(target) \(tests)")
      }
    }
    let extra = unmatched.map(String.init).joined(separator: ", ")
    said =
      missed.isEmpty
      ? "runs of \(extra) tests match no test target counted: run the targets counted alone (swift test --filter)"
      : "no passed run held the tests of \(missed.joined(separator: ", ")), each target's in a run of its own or "
        + "every target's, \(counts.values.reduce(0, +)), in one: build the tests again (swift build --build-tests) "
        + "when they changed after they were counted, or the run was another build's"
  }
  // the last lines of hundreds run side by side seldom hold the start of the one that hung or crashed the run
  let unended = end == .exited(0) ? [] : testsStartedAndNotEnded(output)
  let named =
    unended.isEmpty ? "" : "\nthe tests started and not ended: \(unended.joined(separator: ", "))"
  throw Refused(
    failure(output, why: why(output), said: said + named), end: end == .exited(0) ? nil : end)
}

/// Swift Testing's and XCTest's, in the order they started; a name started twice, as two targets may hold it, is
/// ended twice.
func testsStartedAndNotEnded(_ output: String) -> [String] {
  var started: [String] = []
  var ended: [String: Int] = [:]
  for line in output.split(separator: "\n") {
    guard let (name, starts) = testLine(line) else { continue }
    if starts { started.append(name) } else { ended[name, default: 0] += 1 }
  }
  return started.filter { name in
    guard let times = ended[name], times > 0 else { return true }
    ended[name] = times - 1
    return false
  }
}

/// The test a line starts or ends, told by how the line goes on after the name, as a display name may hold anything.
private func testLine(_ line: Substring) -> (name: String, starts: Bool)? {
  if let mark = line.range(of: "Test Case '"),
    let close = line.range(of: "' ", options: .backwards),
    mark.upperBound < close.lowerBound
  {
    let rest = line[close.upperBound...]
    let starts = rest.hasPrefix("started")
    guard starts || ["passed", "failed", "skipped"].contains(where: { rest.hasPrefix($0) }) else {
      return nil
    }
    return (String(line[mark.upperBound..<close.lowerBound]), starts)
  }
  guard let mark = line.range(of: " Test ") else { return nil }
  let rest = line[mark.upperBound...]
  // one argument's case of a test: its start has a line, its end none, and the test's own end stands for it
  if rest.hasPrefix("case passing ") { return nil }
  var name: Substring
  let starts: Bool
  if rest.hasSuffix(" started.") {
    (name, starts) = (rest.dropLast(" started.".count), true)
  } else if rest.hasSuffix(" skipped.") {
    (name, starts) = (rest.dropLast(" skipped.".count), false)
  } else if let end = [" passed after ", " failed after "].lazy.compactMap({
    rest.range(of: $0, options: .backwards)
  }).first ?? rest.range(of: " skipped: \"") {
    // the reason a skip gives comes after it
    (name, starts) = (rest[..<end.lowerBound], false)
  } else {
    return nil
  }
  // a test of arguments ends as f(a:) with 3 test cases
  name.replace(/\ with \d+ test cases?$/, with: "")
  // a test's name ends in its parameters or its display name's quote, which a line of the whole run lacks
  guard name.hasSuffix(")") || name.hasSuffix("\"") else { return nil }
  return (String(name), starts)
}

public func swiftTestsPassedInAll(_ output: String) -> Int {
  let runs = swiftTestRuns(in: output)
  return runs.allSatisfy { $0.passed && $0.tests > 0 } ? runs.map(\.tests).reduce(0, +) : 0
}

private func swiftTestRuns(in output: String) -> [(tests: Int, passed: Bool)] {
  linesOfRunsMended(output.split(separator: "\n")).compactMap { line in
    guard let start = line.range(of: "Test run with "),
      let tests = Int(line[start.upperBound...].prefix { $0.isNumber })
    else { return nil }
    return (tests, line.contains(" passed"))
  }
}

/// The lines, each run's last line made whole where lines of errors were written in its middle: a program writes its
/// output to a file in blocks, and what it writes to its errors at once falls between two, as SwiftPM's warning of a
/// deprecated flag once did. The rest of the line then starts a line of its own after them, with no sign of Swift
/// Testing's, which are none of ASCII's and start each line of its own; it is joined to the start of the cut line
/// before it where the two make a run's last line whole.
func linesOfRunsMended(_ lines: [Substring]) -> [Substring] {
  let wholeRun =
    /[^\w\s] Test run with [0-9]+ tests?(?: in [0-9]+ suites?)? (?:passed|failed) after [0-9]+\.[0-9]+ seconds(?: with [0-9]+ issues?)?\./
  let head = " Test run with "
  var mended = lines
  for (at, rest) in lines.enumerated() {
    guard let first = rest.first, first.isASCII, rest.hasSuffix("."),
      rest.firstMatch(of: wholeRun) == nil
    else { continue }
    // the lines of errors between are few
    for start in stride(from: at - 1, through: max(0, at - 8), by: -1) {
      let cut = lines[start]
      guard let sign = cut.first, !sign.isASCII else { continue }
      // a line of a test, as most are, is cut no further in than the run's own words
      let isARun = cut.dropFirst().hasPrefix(head)
      let found = (1...(isARun ? cut.count : min(cut.count, head.count))).reversed().lazy
        .map { cut.prefix($0) }
        .filter { isARun || head.hasPrefix($0.dropFirst()) }
        .map { $0 + rest }
        .first { $0.wholeMatch(of: wholeRun) != nil }
      if let found {
        mended[start] = Substring(found)
        mended[at] = ""
        break
      }
    }
  }
  return mended
}
