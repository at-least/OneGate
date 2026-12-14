import Foundation

// What a gate reads of Kotlin's tests: how many a test file declares, and whether Gradle's JUnit reports hold that
// many, all passed. No program runs here.

/// How many tests a Kotlin test file declares: each line that starts with `@Test` is one, as JUnit runs each such
/// method once. Swift's are counted by `swiftTests`, as a Swift test file can hold `@Test` inside a string.
public func kotlinTestsDeclared(in text: String) -> Int {
  text.split(separator: "\n").filter {
    let words = $0.drop { $0 == " " }
    return words == "@Test" || words.hasPrefix("@Test ") || words.hasPrefix("@Test(")
  }.count
}

/// Refuses a Gradle test run that ended with `end`, printed `output` and wrote `reports`, the text of each JUnit
/// report it wrote, unless it ended with 0 and the reports hold `declared` tests in all, none failed, errored or
/// skipped: a test Gradle did not find or compile is in no report, and the run still passes.
public func refuseKotlinTestsOtherThan(
  _ declared: Int, end: End, output: String, reports: [String]
) throws {
  guard declared > 0 else {
    throw Refused(
      "the test files declare no test (no line starts with @Test): write one, as a run of none passes"
    )
  }
  let ran = kotlinTestsRan(reports: reports)
  if end == .exited(0), let ran, ran.tests == declared, ran.notPassed == 0 { return }
  let said: String
  if reports.isEmpty {
    said =
      "Gradle ended with \(end) and wrote no JUnit report: the tests did not build or run; mend what the lines above "
      + "say"
  } else if let ran {
    let counted =
      "the test files declare \(declared) tests (a line that starts with @Test each), and the JUnit reports hold "
      + "\(ran.tests), \(ran.notPassed) of them failed, errored or skipped"
    var fixes: [String] = []
    if ran.notPassed > 0 { fixes.append("mend each failure above") }
    if ran.tests < declared {
      fixes.append("a declared test in no class above is one Gradle did not compile or find")
    }
    if ran.tests > declared {
      fixes.append(
        "a test no line that starts with @Test declares is counted by none: put its @Test at the start of a "
          + "line")
    }
    if fixes.isEmpty { fixes.append("mend what the lines above say") }
    said = "Gradle ended with \(end); \(counted): \(fixes.joined(separator: "; "))"
  } else {
    said =
      "Gradle ended with \(end), and a report given holds no <testsuite> tag with its tests, failures, errors and "
      + "skipped counts: give the text of Gradle's XML reports alone, its build/test-results/<task>/*.xml"
  }
  let lines = [
    why(output, marks: ["FAILED", "AssertionError", "e: ", "What went wrong"]),
    kotlinWhy(reports: reports),
  ].filter { !$0.isEmpty }
  throw Refused((lines + [said]).joined(separator: "\n"))
}

/// How many tests `reports` hold in all, and how many of them failed, errored or were skipped; nil when a report
/// holds no `<testsuite` tag with all four counts.
func kotlinTestsRan(reports: [String]) -> (tests: Int, notPassed: Int)? {
  var ran = (tests: 0, notPassed: 0)
  for report in reports {
    guard let suite = report.range(of: "<testsuite ") else { return nil }
    let tag = report[suite.lowerBound...].prefix { $0 != ">" }
    func count(_ name: String) -> Int? {
      guard let start = tag.range(of: " \(name)=\"") else { return nil }
      return Int(tag[start.upperBound...].prefix { $0 != "\"" })
    }
    guard let tests = count("tests"), let skipped = count("skipped"),
      let failures = count("failures"),
      let errors = count("errors")
    else {
      return nil
    }
    ran.tests += tests
    ran.notPassed += skipped + failures + errors
  }
  return ran
}

/// What each failing test wanted and got, the first 20, then how many tests each class ran, the first 20: the
/// failures first, so many classes do not crowd them out.
func kotlinWhy(reports: [String]) -> String {
  func lines(marked mark: String) -> [Substring] {
    reports.flatMap { report in
      report.split(separator: "\n").compactMap { line in
        line.range(of: mark).map { line[$0.lowerBound...].prefix(240) }
      }
    }
  }
  return
    (lines(marked: "<failure message=\"").prefix(20)
    + lines(marked: "<testsuite name=\"").prefix(20))
    .joined(separator: "\n")
}
