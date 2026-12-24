import Foundation
import OneGateSteps

/// How much of the end of a run's output a message holds, and how much of the first lines of the failures before that.
let charactersOfOutputTold = 6000

/// How much of a log's end is read for what is told of it: a run prints for hours, which nothing bounds.
private let bytesOfTheEndRead = 256 * 1024

/// No key of a service is longer, a private key of 16384 bits among them.
private let mostBytesOfAKey = 32 * 1024

/// How much is held of a line that is looked at for a failure, and how much of one is told.
private let (bytesOfALineHeld, charactersOfALineTold) = (64 * 1024, 1000)

private let newline = UInt8(ascii: "\n")

private func reading(_ log: String) throws -> BytesRead {
  try BytesRead(file: log, printedBy: ["one-gate", "test"])
}

/// The end of what a run printed, `bytesOfTheEndRead` at most, from a line's start where one is among them. What is not
/// UTF-8 in it reads as marks.
private struct EndOfALog {
  let text: String
  let isWhole: Bool
  /// What stands before it may be the beginning of a private key, whose other lines nothing tells for a key's then.
  let mayBeginWithinAKey: Bool

  init(of log: String) throws {
    var file = try reading(log)
    let (bytes, areAll) = try file.last(bytesOfTheEndRead)
    let start = areAll ? 0 : bytes.firstIndex(of: newline).map { $0 + 1 } ?? 0
    text = String(decoding: bytes[start...], as: UTF8.self)
    isWhole = areAll
    // behind a longer line no key goes on
    mayBeginWithinAKey = !areAll && start < mostBytesOfAKey
  }
}

/// Which failure a run's end is, as it is compared with a later commit's: the steps it names, else the last line
/// printed in the file `log`, which need not be the cause (a message tells that by `endOfOutput`): the lines before it may
/// name a file of that run alone, as would the error of a file that cannot be read.
func failureKey(of steps: String?, inEndOf log: String) -> String {
  if let steps { return steps }
  do {
    let last = cutWithoutKeys(try EndOfALog(of: log).text, to: .lastLines(1)).text
    return "\(noStepNamed), its last line: \(last.isEmpty ? "none" : last)"
  } catch {
    return "\(noStepNamed), and what it printed could not be read"
  }
}

/// The end of what a run printed in the file `log`, `charactersOfOutputTold` at most, from a line's start where one is
/// among them; what is before it is said to be left out, and so is a file that cannot be read, with the error: nothing is
/// thrown, as the run's end would be lost with it.
func endOfOutput(_ log: String) -> String {
  orWhyItIsNotRead { try endToldOf(log) }
}

/// The end of what a run printed, after the first line of each check and step that failed before it, which names the file
/// of all it printed: a later one's output may fill the end.
func endOfOutputWithEachFailure(_ log: String) -> String {
  orWhyItIsNotRead {
    let end = try endToldOf(log)
    let before = try firstLinesOfFailures(in: log, butThoseIn: end)
    return (before + [end]).joined(separator: "\n")
  }
}

private func orWhyItIsNotRead(_ told: () throws -> String) -> String {
  do { return try told() } catch { return "(what it printed could not be read: \(error))" }
}

private func endToldOf(_ log: String) throws -> String {
  let read = try EndOfALog(of: log)
  let (end, leavesOut) = cutWithoutKeys(
    read.text.trimmingCharacters(in: .newlines), to: .lastCharacters(charactersOfOutputTold))
  if read.isWhole, !leavesOut { return end.isEmpty ? "nothing" : end }
  let before = "(what it printed before this is left out)"
  if leavesOut {
    let lines = end.firstIndex(of: "\n").map { end[end.index(after: $0)...] } ?? end[...]
    return "\(before)\n\(lines)"
  }
  return read.mayBeginWithinAKey
    ? "(its last \(bytesOfTheEndRead) bytes are hardly more than keys and ends of lines, so none is told)"
    : "\(before)\n\(end)"
}

/// The first line of each check and step that failed, in their order, but those that stand in `end`: the log is read as a
/// stream, one line of it in memory at once, and past `charactersOfOutputTold` in all the others are counted.
private func firstLinesOfFailures(in log: String, butThoseIn end: String) throws -> [String] {
  let told = Set(end.split(separator: "\n"))
  var file = try reading(log)
  var (lines, characters, leftOut) = ([String](), 0, 0)
  while let bytes = try file.part(endedBy: newline, keepingTheFirst: bytesOfALineHeld) {
    // most lines are none, and the system's search among bytes is the quicker one
    guard bytes[...].contains(" failed after ") else { continue }
    let line = withoutKeys(String(decoding: bytes, as: UTF8.self))
    guard line.contains(#/^[^ ]+: [^ ]+ failed after [0-9]+s(, after a wait of [^:]*)?: /#),
      !told.contains(line[...])
    else { continue }
    let (beginning, isCut) = cutWithoutKeys(line, to: .firstCharacters(charactersOfALineTold))
    characters += beginning.utf16.count
    if leftOut > 0 || characters > charactersOfOutputTold {
      leftOut += 1
    } else {
      lines.append(isCut ? "\(beginning) …" : beginning)
    }
  }
  if leftOut > 0 {
    lines.append(
      "(the first lines of \(leftOut) more failures are left out, as \(charactersOfOutputTold) characters of them are told "
        + "at the most: grep ' failed after ' \(quotedForTheShell(log)) prints them all)")
  }
  return lines
}

/// What each run printed last that named no step, and with `each` that did too, said once where both printed the same.
func printedLast(_ failures: [Failure], each: Bool) -> [String] {
  let printed = failures.map { failure in
    each
      ? endOfOutputWithEachFailure(failure.run.log)
      : failure.isSaidByItsOutput ? endOfOutput(failure.run.log) : nil
  }
  if printed.count == 2, let first = printed[0], first == printed[1] {
    return ["Both runs printed last:\n\(first)"]
  }
  return zip(["first", "second"], printed).compactMap { run, printed in
    printed.map { "The \(run) run printed last:\n\($0)" }
  }
}
