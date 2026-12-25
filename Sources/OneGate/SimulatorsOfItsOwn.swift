import Foundation

/// One of them stands in each place that `simulatorsOfItsOwn` finds.
private let wordsOfASimulator = ["simctl", "Simulator"]

/// Where a file's code makes, boots or ends a simulator, or has xcodebuild pick one by its name, as `line: what: fix`. A
/// program's words may be a list, each in quotes, on one line or more.
func simulatorsOfItsOwn(in text: String, isDocument: Bool = false) -> [String] {
  // a search for a word is done at once, where the expressions below take seconds on a file of some megabytes
  guard wordsOfASimulator.contains(where: text.contains) else { return [] }
  // the words of a program: past xcrun, in quotes, or given to a function of that name
  let verb =
    /(?:\bxcrun[ \t]+(?:-\S+[ \t]+)*simctl|["']simctl["']|\bsimctl(?=\())(?:[,\[(\\]\s*\n|["',\[\]()+ \t]|--set["', \t]+\S+)+(?<verb>\w+)\b/
  let variable = /\bxcrun[ \t]+(?:-\S+[ \t]+)*simctl[ \t]+["']?(?<name>\$[\w${(]+)/
  let boots =
    /(?:\bxcrun[ \t]+(?:-\S+[ \t]+)*simctl|["']simctl["']|\bsimctl\()["', \t\[]+bootstatus\b[^\n;|&]*?[ \t"',]-b\b/
  let named =
    /iOS[\\ ]+Simulator["']?,[^\n]*?\bname=|-destination\b[^\n]*?\bname=[^\n"',]*,[ \t]*platform=iOS[\\ ]+Simulator/
  var found: [(at: String.Index, says: String)] = []
  // the verb is any word, and verbsOfItsOwn alone says which are refused
  for match in text.matches(of: verb) {
    let verb = String(match.output.verb)
    guard let fix = verbsOfItsOwn[verb] else { continue }
    found.append((match.range.lowerBound, "simctl \(verb): \(fix)"))
  }
  for match in text.matches(of: variable) {
    found.append(
      (
        match.range.lowerBound,
        "simctl \(match.output.name): write the verb itself, so that what is done is read here"
      ))
  }
  for match in text.matches(of: boots) {
    found.append(
      (
        match.range.lowerBound,
        "simctl bootstatus -b: write it without -b, which boots one that is off"
      ))
  }
  for match in text.matches(of: named) {
    found.append(
      (match.range.lowerBound, "-destination … name=: write id=<the simulator's id> in its place"))
  }
  return found.filter { isDocument || !isInAComment($0.at, of: text) }
    .sorted { $0.at < $1.at }.map { "\(line(of: $0.at, in: text)): \($0.says)" }
}

/// Whether a file is text, with no zero byte as a picture and a database have, that holds a word `simulatorsOfItsOwn`
/// looks for: read as it comes and not held.
private func mayNameASimulator(inFile path: String) throws(NotRead) -> Bool {
  let words = wordsOfASimulator.map { Data($0.utf8) }
  let most = (words.map(\.count).max() ?? 1) - 1
  var (isNamed, isText) = (false, true)
  var before = Data()
  try eachPiece(ofFile: path) { piece in
    isText = !piece.contains(0)
    let bytes = before + piece
    // Data's own search, as a collection's `firstRange(of:)` takes half a minute for 100 MB
    isNamed = isNamed || words.contains { bytes.range(of: $0) != nil }
    before = bytes.suffix(most)
    return isText
  }
  return isNamed && isText
}

/// Whether the place's line is a comment's alone, in any of the languages a repository holds.
private func isInAComment(_ place: String.Index, of text: String) -> Bool {
  let start =
    text[..<place].lastIndex(where: \.isNewline).map(text.index(after:)) ?? text.startIndex
  let before = text[start..<place].drop(while: \.isWhitespace)
  return ["#", "//", "*", "/*"].contains(where: before.hasPrefix)
}

/// A simulator a project makes itself is left on, left behind or shared with another checkout, whose run then erases it
/// or ends its tests: every one is OneGate's. Read in all git lists but documents, whose words run nothing, unless an
/// agent is to follow them. `keepers` are the files that keep the machine's own simulators; one that holds nothing this
/// refuses is refused, as the list would hide what is written into it later.
func refuseSimulatorsOfItsOwn(
  repository: String, frozen: Set<String>, keepers: [String] = []
) throws {
  func simulators(in file: String) throws -> [String] {
    let name = (file as NSString).lastPathComponent
    let isDocument = ["md", "markdown", "rst", "txt", "adoc"].contains(
      (name as NSString).pathExtension.lowercased())
    if isDocument, name != "AGENTS.md" { return [] }
    // most files name none, and one of data may be of any length
    guard try mayNameASimulator(inFile: "\(repository)/\(file)") else { return [] }
    let bytes = try OneGate.bytes(ofFile: "\(repository)/\(file)")
    return simulatorsOfItsOwn(in: String(decoding: bytes, as: UTF8.self), isDocument: isDocument)
      .map { "\(file):\($0)" }
  }
  let files = try filesWrittenByHand(
    endingIn: [""], repository: repository, frozen: frozen, inHiddenFoldersToo: true)
  let idle = try keepers.filter { try !files.contains($0) || simulators(in: $0).isEmpty }
  if !idle.isEmpty {
    throw Refused(
      "\(said(.simulatorKeepers)) names \(idle.joined(separator: ", ")), which is no file of the repository or makes, "
        + "boots, ends or picks no simulator: delete it from the list, or write its path from the root"
    )
  }
  let found = try files.filter { !keepers.contains($0) }.flatMap(simulators)
  if !found.isEmpty {
    throw Refused(
      "\(found.joined(separator: "\n"))\neach place above makes, boots, ends or picks a simulator itself. \(simulatorFix)"
    )
  }
}
