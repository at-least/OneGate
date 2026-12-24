import Foundation

/// The hash of the file's bytes, by `sha256sum` (Linux) or `shasum -a 256` (macOS), each printing it before the path,
/// with a `\` before it where the path holds a `\` or a line's end; the path comes after `--`, so one that begins with
/// `-` is no option.
package func sha256(of path: String) throws -> String {
  let words = hashing(path)
  return try hash(in: try answer(words), printedBy: words)
}

/// The same of a file that may be gone or no longer be read: nil then.
package func sha256(ofWhatIsLeftOf path: String, in root: String) throws -> String? {
  let words = hashing("\(root)/\(path)")
  return try answerWhereItPasses(words, in: root).map { try hash(in: $0, printedBy: words) }
}

private func hashing(_ path: String) -> [String] {
  #if os(macOS)
    ["shasum", "-a", "256", "--", path]
  #else
    ["sha256sum", "--", path]
  #endif
}

private func hash(in line: String, printedBy words: [String]) throws -> String {
  let first = line.split(separator: " ").first ?? ""
  let hash = first.hasPrefix("\\") ? first.dropFirst() : first
  guard hash.count == 64 else {
    throw Refused(
      "\(words.joined(separator: " ")) printed \(line), with no hash of 64 digits first")
  }
  return String(hash)
}
