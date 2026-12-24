import Foundation

/// Each line that starts with `@Test`, after spaces or tabs, is one, as JUnit runs each such method once; a line ends
/// at an LF or a CRLF. Swift's are counted by `swiftTests`, as a Swift test file can hold `@Test` inside a string.
package func kotlinTestsDeclared(in text: String) -> Int {
  text.split(whereSeparator: \.isNewline).filter {
    let words = $0.drop { $0 == " " || $0 == "\t" }
    return words == "@Test" || words.hasPrefix("@Test ") || words.hasPrefix("@Test(")
  }.count
}

/// A test Gradle did not find or compile is in no report, and the run still passes.
package func refuseKotlinTestsOtherThan(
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
      + "skipped counts: only Gradle's own XML reports may stand in build/test-results/<task>, so look at what else wrote one "
      + "there"
  }
  let lines = [
    why(output, marks: ["FAILED", "AssertionError", "e: ", "What went wrong"]),
    kotlinWhy(reports: reports),
  ].filter { !$0.isEmpty }
  throw Refused(failure(output, why: lines.joined(separator: "\n"), said: said))
}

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

/// The failures first, so many classes do not crowd them out.
func kotlinWhy(reports: [String]) -> String {
  func lines(marked mark: String) -> String {
    let marked = reports.flatMap { report in
      report.split(separator: "\n").compactMap { line in
        line.range(of: mark).map {
          cutWithoutKeys(String(line[$0.lowerBound...]), to: .firstCharacters(240)).text
        }
      }
    }
    return cutWithoutKeys(marked.joined(separator: "\n"), to: .firstLines(20)).text
  }
  return ["<failure message=\"", "<testsuite name=\""].map(lines).filter { !$0.isEmpty }
    .joined(separator: "\n")
}
