import Foundation

extension XcodeTestsRan {
  /// What failed each test that failed, by the run's record, where `output`, which is what xcodebuild printed, does not
  /// hold it, and none of a failure the record has no text of. Of tests that run in worker processes (`parallelizable` YES) it prints how each ended and no more. Each is
  /// laid out as Swift Testing prints an issue, so that `why` shows as many lines of it as of one that was printed.
  func failuresNotPrinted(in output: String) -> String {
    let recorded = failed.flatMap { test in
      (failures[test] ?? []).filter { !$0.hasSuffix(failedWithNoTextOfWhy) }
        .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        .map { (test: test, text: $0, pieces: pieces(of: $0)) }
    }
    var missing = recorded.reduce(into: Set<Substring>()) { $0.formUnion($1.pieces) }
    for line in output.split(whereSeparator: \.isNewline) {
      if missing.isEmpty { return "" }
      missing.subtract(pieces(of: line))
    }
    return recorded.filter { !missing.isDisjoint(with: $0.pieces) }
      .map { "✘ Test \($0.test) recorded an issue: \($0.text)" }.joined(separator: "\n")
  }
}

/// What this program itself says of a failure that the record has no text of.
let failedWithNoTextOfWhy = " failed, and the run's record says nothing of why"

/// The record joins by ": " and " → " what Swift Testing prints on lines of their own, and in another order, so a text and
/// what was printed of it are held together by these alone.
private func pieces(of text: some StringProtocol) -> Set<Substring> {
  Set(
    text.split(whereSeparator: \.isNewline).flatMap { line in
      String(line).split(separator: ": ").flatMap { $0.split(separator: " → ") }
        .map { $0.drop { $0 == " " || $0 == spaceOfNoWidth || marksOfMoreOfAnIssue.contains($0) } }
    }.filter { !$0.isEmpty })
}
