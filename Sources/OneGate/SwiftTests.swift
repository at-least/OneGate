import Foundation

// What a gate reads of Swift's tests: how many each target holds, as the compiler built them, and how many a run of
// `swift test` passed.

/// How many tests each test target of the package in `package` holds, by `swift test list --skip-build`, its tests
/// built already: what the compiler built, so a test written inside a string literal is none.
public func swiftTests(package: String) throws -> [String: Int] {
  let counts = swiftTestsByTarget(
    list: try answer(["swift", "test", "list", "--skip-build"], in: package))
  guard !counts.isEmpty else {
    throw Refused(
      "swift test list in \(package) lists no test: build its tests first (swift build --build-tests)"
    )
  }
  return counts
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
  let runs = output.split(separator: "\n").filter { $0.contains("Test run with ") }
  return !counts.isEmpty && !output.contains("Test run with 0 tests")
    && runs.allSatisfy { $0.contains(" passed") }
    && passedRuns(in: output).sorted() == counts.sorted()
}

/// How many tests the passed runs of `output` of `swift test` held, in all.
public func swiftTestsRan(_ output: String) -> Int {
  passedRuns(in: output).reduce(0, +)
}

/// The count of each "Test run with N tests … passed" line.
private func passedRuns(in output: String) -> [Int] {
  output.split(separator: "\n").compactMap { line in
    guard let start = line.range(of: "Test run with "), line.contains(" passed") else { return nil }
    return Int(line[start.upperBound...].prefix { $0.isNumber })
  }
}
