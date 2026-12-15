/// What a failed program's refusal says after its first line, which names the file that holds all it printed; nil when
/// its first line is another.
public func afterTheFileNamed(in refusal: String) -> String? {
  let lines = refusal.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
  guard lines.count == 2, lines[0].hasPrefix("all it printed: "), lines[0].hasSuffix(".txt") else {
    return nil
  }
  return String(lines[1])
}
