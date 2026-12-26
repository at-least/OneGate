/// The signs Swift Testing begins its lines with, one space after each; and those of Apple's SF Symbols, with two spaces
/// after, which it takes on macOS where SWT_SF_SYMBOLS_ENABLED is 1, and holds the path of their font to look for
/// (/Library/Fonts/SF-Pro.ttf). As Swift 6.4.2 printed them into a file on macOS, that variable set and not, but for the two
/// of a difference, which it did not print there.
private let marksOfSwiftTesting: Set<Character> = marksOfMoreOfAnIssue.union(marksOfAWarning).union(
  [
    // a start, a skipped test, a known issue, a test that passed, a failure
    "◇", "\u{1007C8}", "➜", "\u{10065F}", "━", "\u{100882}", "✔", "\u{10105B}", "✘", "\u{100884}",
    // an attachment
    "⎙", "\u{100237}",
  ])

/// Those of a line that tells of a warning, the first with the variation selector that makes it another Character than the
/// sign alone.
let marksOfAWarning: Set<Character> = ["⚠\u{FE0E}", "⚠", "\u{1001FF}"]

/// Those of a line that tells more of the issue before it: a comment, a difference.
let marksOfMoreOfAnIssue: Set<Character> = ["↳", "\u{100135}", "±", "\u{10017A}"]

/// A space of no width, one or more of which xcodebuild puts before some of the lines of Swift Testing's that it passes on.
let spaceOfNoWidth: Character = "\u{200B}"

/// The lines that a run of tests printed, each from its mark on where it has one.
func linesOfTests(in output: String) -> [Substring] {
  output.split(separator: "\n").map { $0.drop { $0 == spaceOfNoWidth } }
}

/// Whether Swift Testing wrote the line, or its first.
func beginsWithAMark(_ line: Substring) -> Bool {
  let line = line.drop { $0 == spaceOfNoWidth }
  return line.first.map(marksOfSwiftTesting.contains) == true && line.dropFirst().first == " "
}
