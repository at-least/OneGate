import Foundation

/// A test a run left out, which the run's own total counts as one that passed.
struct SkippedTest: Equatable {
  package let name: String
  /// On one line, as what a gate says of a step is, a key in it by its kind, masked before the lines are joined, as
  /// `onOneLineWithoutKeys` does; nil where none was given.
  let reason: String?

  init(name: String, reason: String?) {
    self.name = name
    let words = reason.map(withoutKeys)?.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      .joined(separator: " ")
    self.reason = words?.isEmpty == true ? nil : words
  }
}

/// What is said of a test skipped where all that a reason could have been given in was read.
let noReasonGiven = "no reason was given"

/// The names of the tests skipped, and after those of one reason that reason, once. `noReason` says of the others that
/// there is none, in the words that hold for what the reasons were read from.
func namedWithReasons(_ tests: [SkippedTest], noReason: String) -> String {
  var reasons: [String?] = []
  for test in tests where !reasons.contains(test.reason) { reasons.append(test.reason) }
  return reasons.map { reason in
    let names = tests.filter { $0.reason == reason }.map(\.name).joined(separator: ", ")
    return "\(names) (\(reason.map { "the reason given: \($0)" } ?? noReason))"
  }.joined(separator: "; ")
}

/// What the line of a step that passed says of the tests it skipped, "" where it skipped none.
func saidSkipped(_ tests: [SkippedTest], noReason: String) -> String {
  tests.isEmpty
    ? "" : ", \(tests.count) of them skipped: \(namedWithReasons(tests, noReason: noReason))"
}
