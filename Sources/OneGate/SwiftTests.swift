import Foundation

// What a gate reads of Swift's tests: how many each target holds, as the compiler built them, and how many a run of
// `swift test` passed.

/// How many tests each test target of the package in `package` holds, keyed by its module's name, by `swift test list
/// --skip-build`, its tests built already: what the compiler built, so a test written inside a string literal is none.
/// The test targets are the package's own, by `swift package describe`, and one that holds no test is refused, as a
/// run of it passes with none.
public func swiftTests(package: String) throws -> [String: Int] {
  let targets = try swiftTestTargets(
    description: try answer(["swift", "package", "describe", "--type", "json"], in: package))
  guard !targets.isEmpty else {
    throw Refused(
      "the package in \(package) has no test target: add one (.testTarget) to its Package.swift")
  }
  let counts = swiftTestsByTarget(
    list: try answer(["swift", "test", "list", "--skip-build"], in: package))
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

/// A target of a package, as `swift package describe --type json` writes it: its name in Package.swift, its module's,
/// which `swift test list` prints, its folder and its type, "test" for a test target.
private struct SwiftTarget: Decodable {
  let name: String
  let c99name: String
  let path: String
  let type: String
}

/// The test targets of `description`, `swift package describe --type json`'s.
private func swiftTestTargets(description: String) throws -> [SwiftTarget] {
  struct Package: Decodable {
    let targets: [SwiftTarget]
  }
  return try JSONDecoder().decode(Package.self, from: Data(description.utf8)).targets.filter {
    $0.type == "test"
  }
}

/// The tests of each target in `list`, `swift test list`'s lines `Target.Suite/test()`, or `Target.test()` for a test
/// outside a suite.
func swiftTestsByTarget(list: String) -> [String: Int] {
  var counts: [String: Int] = [:]
  // a test's name may hold spaces, as a raw identifier: what the build prints is told by the line's shape
  for line in list.split(separator: "\n") {
    let target = line.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
    guard !target.isEmpty, line.dropFirst(target.count).first == ".", line.hasSuffix(")") else {
      continue
    }
    counts[String(target), default: 0] += 1
  }
  return counts
}

/// Whether `output` of `swift test` says one run passed for each count, with exactly that many tests, and no other
/// run: a test target that ran no test would exit 0 too, and one run cannot stand for two targets of one count.
public func swiftTestsPassed(_ output: String, counts: [Int]) -> Bool {
  let runs = swiftTestRuns(in: output)
  return !counts.isEmpty && runs.allSatisfy { $0.passed && $0.tests > 0 }
    && runs.map(\.tests).sorted() == counts.sorted()
}

/// Refuses a `swift test` that ended with `end` and printed `output` unless it ended with 0 and `swiftTestsPassed`
/// takes it for `counts`, each test target's as `swiftTests` answers them: the lines `why` picks of the output, then
/// what failed, or the targets no passed run matched and the runs that matched none.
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
      : "no passed run held the tests of \(missed.joined(separator: ", ")), each target's in a run of its own: "
        + "build the tests again (swift build --build-tests) when they changed after they were counted"
  }
  let lines = why(output)
  throw Refused(lines.isEmpty ? said : "\(lines)\n\(said)", end: end == .exited(0) ? nil : end)
}

/// How many tests the runs of `output` of `swift test` held, in all, or 0 when a run failed or held no test: more than
/// 0 is some tests that ran and passed, though how many there were to run is not known.
public func swiftTestsPassedInAll(_ output: String) -> Int {
  let runs = swiftTestRuns(in: output)
  return runs.allSatisfy { $0.passed && $0.tests > 0 } ? runs.map(\.tests).reduce(0, +) : 0
}

/// Each "Test run with N tests … passed" or "… failed" line: its count and whether it passed.
private func swiftTestRuns(in output: String) -> [(tests: Int, passed: Bool)] {
  output.split(separator: "\n").compactMap { line in
    guard let start = line.range(of: "Test run with "),
      let tests = Int(line[start.upperBound...].prefix { $0.isNumber })
    else { return nil }
    return (tests, line.contains(" passed"))
  }
}
