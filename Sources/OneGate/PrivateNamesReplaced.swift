import Foundation

/// How many times the text that was written is read again: a name may come together of the words given and what stood
/// beside the name they took the place of, as `.github` of `kite.github`.
private let mostReadings = 10

/// What `onegate private-names --text <file> --replaced-by <words>` says of itself, on standard error, as one line of
/// JSON for the program that ran it.
private struct NamesReplaced: Encodable {
  /// in how many places a name was replaced, of all of `names`
  let replaced: Int
  /// each name replaced, in small letters, with its places
  let names: [String: Int]
  /// what was looked for, or why nothing was
  let said: String
}

/// The text of a file with each place that `--text` would refuse written as `words`, and the line that says what was
/// replaced: every other byte is the file's own, and the text holds no name when read again. Throws what `--text` does
/// where nothing is judged. A file that is no UTF-8 is refused, as its bytes could not be given back.
func textWithPrivateNamesReplaced(
  of file: String, by words: String, in folder: String, repository: String,
  privateRepositories listed: () throws -> [PrivateRepository]
) throws -> (text: String, said: String) {
  let began = ContinuousClock.now
  if words.isEmpty {
    throw Refused("--replaced-by was given no words: give those a name is to be written as")
  }
  let (text, bytes) = try textToRead(of: file, in: folder, began: began)
  guard Data(text.utf8) == bytes else {
    throw Refused(
      "\(file) holds bytes that are no UTF-8, which could not be given back: write it in UTF-8")
  }
  func answer(_ text: String, _ counts: [String: Int], _ said: String) throws -> (String, String) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let line = NamesReplaced(replaced: counts.values.reduce(0, +), names: counts, said: said)
    return (text, String(decoding: try encoder.encode(line), as: UTF8.self))
  }
  switch try privateNamesLookedFor(
    in: file, offGitHub: offGitHubFix, repository: repository, privateRepositories: listed)
  {
  case .nothing(let why):
    return try answer(text, [:], "no private repository's name was looked for, as \(why)")
  case .names(_, let sought, let ordinary, let open):
    let (written, counts) = try replacingPrivateNames(in: text, among: sought, by: words)
    return try answer(
      written, counts,
      "the names of \(sought.count) private repositories were looked for"
        + butFor(ordinary) + saidOfOpenNames(open))
  }
}

/// `text` with each of `names` it holds written as `words`, and how many places of each were.
func replacingPrivateNames(in text: String, among names: Set<String>, by words: String) throws -> (
  text: String, counts: [String: Int]
) {
  if let name = privateNamesIn(words, among: names).first {
    throw Refused(
      "the words given to --replaced-by hold \(name), a private repository's name: give others")
  }
  var (text, counts): (String, [String: Int]) = (text, [:])
  for _ in 0..<mostReadings {
    let places = placesOfPrivateNames(in: text, among: names)
    if places.isEmpty { return (text, counts) }
    var written = ""
    var end = text.startIndex
    // of two that share a word the first is taken, and of two that begin together the longer
    for (name, range) in places.sorted(by: {
      ($0.range.lowerBound, $1.range.upperBound) < ($1.range.lowerBound, $0.range.upperBound)
    }) where range.lowerBound >= end {
      written += text[end..<range.lowerBound] + words
      end = range.upperBound
      counts[name, default: 0] += 1
    }
    text = written + text[end...]
  }
  throw Refused(
    "the words given to --replaced-by make a private repository's name with what stands beside them, however often "
      + "that is replaced: give words with none of its letters")
}
