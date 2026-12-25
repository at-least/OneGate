import Foundation

/// How many times names are replaced: one may come together of the words given and what stood beside the name they took
/// the place of, as `.github` of `kite.github`.
private let mostReplacings = 10

/// What `one-gate private-names --text <file> --replaced-by <words>` says of itself, on standard error, as one line of
/// JSON for the program that ran it.
struct NamesReplaced: Encodable {
  /// in how many places a name was replaced, of all of `names`
  let replaced: Int
  /// each name replaced, in small letters, with its places, one that came together of the words given and what stood
  /// beside them among them
  let names: [String: Int]
  /// each kind of key replaced, with how many of it there were; `replaced` counts none of them
  let keys: [String: Int]
  /// what was looked for, or why nothing was
  let said: String
  /// the file, as it was given, and how much was read of it
  let file: String
  let bytes: Int
  var seconds: Int64 = 0

  init(names: [String: Int], keys: [String: Int], said: String, file: String, bytes: Int) {
    self.replaced = names.values.reduce(0, +)
    self.names = names
    self.keys = keys
    self.said = said
    self.file = file
    self.bytes = bytes
  }

  func asJSON(took seconds: Int64) throws -> String {
    var line = self
    line.seconds = seconds
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(line), as: UTF8.self)
  }
}

/// The text of a file with each place that `--text` would refuse written as `words`, and what was replaced: every other
/// byte is the file's own, and the text holds no key and no name when read again. Where no name need be looked for, as in a private
/// repository, the keys alone are; where the names are not known, `NotJudged` is thrown, as by `--text`. A file
/// that is no UTF-8 is refused, as its bytes could not be given back.
func textWithKeysAndPrivateNamesReplaced(
  of file: String, by words: String, in folder: String, repository: String,
  privateRepositories listed: () throws -> [PrivateRepository]
) throws -> (text: String, said: NamesReplaced) {
  if words.isEmpty {
    throw Refused(
      "--replaced-by was given no words: give those a key or a name is to be written as")
  }
  if let key = keysOfServices(in: words.utf8).first {
    throw Refused("the words given to --replaced-by hold \(key.kind): give others")
  }
  let (text, bytes) = try textToRead(of: file, in: folder)
  if let before = bytesBeforeTheFirstOfNoUTF8(in: bytes, readAs: text) {
    throw Refused(
      "\(file) holds bytes that are no UTF-8, the first after \(before) bytes, which could not be given back: write it in "
        + "UTF-8")
  }
  let (withoutItsKeys, keys) = replacingKeys(in: text) { _, _ in words }
  let written: String
  let counts: [String: Int]
  let saidOfNames: String
  switch try privateNamesLookedFor(
    in: "\(file) (\(bytes.count) bytes)", goesTo: textsRepository, offGitHub: offGitHubFix,
    repository: repository,
    privateRepositories: listed)
  {
  case .nothing(let why):
    (written, counts) = (withoutItsKeys, [:])
    saidOfNames = " were looked for; no private repository's name was looked for, as \(why)"
  case .names(_, let names, let ordinary):
    let sought = names.without(ordinary)
    (written, counts) = try replacingPrivateNames(
      in: withoutItsKeys, among: sought.all, by: words)
    saidOfNames =
      " and \(names.saidOfWhatIsLookedFor) were looked for" + butFor(ordinary)
      + saidOfNamesThatMayBeSaid(names.mayBeSaid)
  }
  if let key = keysOfServices(in: written.utf8).first {
    throw Refused(
      "once each key and name was replaced the text still holds \(key.kind), as the words given to --replaced-by make "
        + "one with what stands beside them: give words that no key begins with")
  }
  let said = "\(kindsOfKeys.count) kinds of key" + saidOfNames
  return (
    written,
    NamesReplaced(names: counts, keys: keys, said: said, file: file, bytes: bytes.count)
  )
}

/// How many of `bytes`, which were read as `text`, stand before the first that is no UTF-8, nil where all are: it was read
/// as U+FFFD, whose own bytes may begin as what stands there does, so the two are held against each other by the character.
func bytesBeforeTheFirstOfNoUTF8(in bytes: Data, readAs text: String) -> Int? {
  if text.utf8.elementsEqual(bytes) { return nil }
  var at = bytes.startIndex
  for scalar in text.unicodeScalars {
    let its = String(scalar).utf8
    guard bytes[at...].starts(with: its) else { break }
    at += its.count
  }
  return at - bytes.startIndex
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
  for _ in 0..<mostReplacings {
    var written = ""
    var end = text.startIndex
    var next: (name: String, at: Range<String.Index>)?
    func writeTheNext() {
      guard let (name, range) = next, range.lowerBound >= end else { return }
      written += text[end..<range.lowerBound]
      written += words
      end = range.upperBound
      counts[name, default: 0] += 1
    }
    // of two that share a word the first is taken, and of two that begin together the longer, which comes after the other
    eachPlaceOfAPrivateName(in: text, among: names) { name, range in
      if next?.at.lowerBound != range.lowerBound { writeTheNext() }
      next = (name, range)
    }
    writeTheNext()
    if next == nil { break }
    written += text[end...]
    text = written
  }
  if let name = privateNamesIn(text, among: names).first {
    throw Refused(
      "after \(mostReplacings) times each name was replaced the text still holds \(name), a private repository's name, "
        + "as the words given to --replaced-by, \(words), make one with what stands beside them: give words that hold no "
        + "dot and that begin and end with a letter")
  }
  return (text, counts)
}
