import Foundation

/// How many of the warnings that a run's tests recorded are told, the first in the order they were printed.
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
  let told = warnings.prefix(warningsTold).map {
    cutWithoutKeys(onOneLineWithoutKeys($0), to: .firstCharacters(charactersOfAWarningTold))
  }
  let cut = told.count(where: \.leavesOut)
  let leftOut = [
    warnings.count > told.count
      ? "\(warnings.count - told.count) past the first \(told.count)" : "",
    cut > 0 ? "the end of \(cut) longer than \(charactersOfAWarningTold) characters" : "",
    count > warnings.count
      ? "\(count - warnings.count) that the run counts and whose words were not found in its output"
      : "",
  ].filter { !$0.isEmpty }
  return [
    "its tests recorded \(count) warning\(count == 1 ? "" : "s")"
      + (leftOut.isEmpty
        ? ""
        : ", of which are left out here: \(leftOut.joined(separator: ", ")); \(kept(output, in: folder))")
  ] + told.map { "warning: \($0.text)\($0.leavesOut ? "…" : "")" }
}
