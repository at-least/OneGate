import Foundation

/// The entries of `"not-reviewed"` as `commit` of `clone` gives them, never as a work tree does. One that its `one-gate.json`
/// writes wrong, which the standard refuses, counts for nothing, so its path is reviewed: each is said, as is a file that is
/// no JSON.
func pathsNotReviewed(at commit: String, in clone: String) throws -> (
  entries: [PathNotReviewed], said: [String]
) {
  let place = "\(descriptionFile) of \(commit.prefix(12))"
  let spec = "\(commit):\(descriptionFile)"
  guard
    let blob = try answerWhereItPasses(git(["rev-parse", "--verify", "--quiet", spec]), in: clone)
  else { return ([], []) }
  guard let text = try answerWhereItPasses(git(["cat-file", "blob", blob]), in: clone) else {
    return ([], ["\(place) is no file that git can read, so every path is taken for reviewed"])
  }
  let whole: JSONWithLines
  do { whole = try jsonWithLines(Data(text.utf8)) } catch {
    return (
      [], ["\(place) is no JSON, at line \(error.line), so every path is taken for reviewed"]
    )
  }
  func member(_ key: DescriptionKey, of object: JSONWithLines) -> JSONWithLines? {
    guard case .object(let members) = object.value else { return nil }
    return members.first { $0.key == key.rawValue }?.value
  }
  guard let list = member(.notReviewed, of: whole) else { return ([], []) }
  func wrong(_ line: Int) -> String {
    "line \(line) of \(place) is no entry of \(said(.notReviewed)), as \(DescriptionKey.notReviewed.example), so what it "
      + "names is taken for reviewed"
  }
  guard case .array(let values) = list.value else { return ([], [wrong(list.line)]) }
  var entries: [PathNotReviewed] = []
  var unread: [String] = []
  for value in values {
    guard case .string(let path)? = member(.path, of: value)?.value,
      case .string(let why)? = member(.why, of: value)?.value,
      PathNotReviewed.fitsALine(path), !why.allSatisfy(\.isWhitespace)
    else {
      unread.append(wrong(value.line))
      continue
    }
    entries.append(PathNotReviewed(path: path, why: onOneLineWithoutKeys(why)))
  }
  return (entries, unread)
}

/// What a range has to do with the entries of `"not-reviewed"`.
struct RangeNotReviewed {
  /// The entries that count for it: those that stand at each commit it begins after and at its end. So no commit frees
  /// itself by the entry it brings, which counts from the next range on, and the range in which an entry goes is read whole.
  let counting: [PathNotReviewed]
  /// The paths whose entries count from the next range on.
  let came: [String]
  /// Those whose entries stood where it began, at one of its commits at least, and are gone at its end.
  let went: [String]
  /// The paths of those that count that a commit of it changes, and how many do.
  let passedOver: [(path: String, commits: Int)]
  /// Whether its commits change nothing else, so that a reviewer has nothing of it to read.
  let isNoneToReview: Bool
  /// What was taken for reviewed as its entry could not be read.
  let said: [String]

  init(_ range: ReviewRange, of clone: String) throws {
    let end = try pathsNotReviewed(at: range.tip, in: clone)
    let begins = try range.excluded.map { try pathsNotReviewed(at: $0, in: clone) }
    said = end.said + begins.flatMap(\.said)
    let before = begins.map { Set($0.entries.map(\.path)) }
    let after = Set(end.entries.map(\.path))
    counting = end.entries.filter { entry in before.allSatisfy { $0.contains(entry.path) } }
    let counted = Set(counting.map(\.path))
    came = end.entries.map(\.path).filter { !counted.contains($0) }
    went = Set(before.joined()).subtracting(after).sorted()
    let commits = counting.isEmpty ? [] : try filesOfEachCommit(of: range, in: clone)
    let entries = counting
    passedOver = entries.compactMap { entry in
      let count = commits.count { $0.contains(where: entry.holds) }
      return count > 0 ? (entry.path, count) : nil
    }
    isNoneToReview =
      !passedOver.isEmpty
      && commits.allSatisfy { files in
        files.allSatisfy { file in entries.contains { $0.holds(file) } }
      }
  }

  /// The lines that stand beside the range's own in its note, `reviewed` being the range's words. An older OneGate reads
  /// none of them: `RangeLine` takes them for no range's.
  func lines(of reviewer: Reviewer, reviewed: String) -> [String] {
    let own = "\(reviewer.name) \(reviewer.model)"
    return passedOver.map { "\(own) not-reviewed \(reviewed) \($0.commits) \($0.path)" }
      + came.map { "\(own) not-reviewed-came \(reviewed) \($0)" }
      + went.map { "\(own) not-reviewed-went \(reviewed) \($0)" }
  }
}

/// `entries` as a reader is told them: each path and why.
func named(_ entries: [PathNotReviewed]) -> String {
  entries.map { "\($0.path) (\($0.why))" }.joined(separator: ", ")
}

/// The files that each commit of `range` changes, by their paths; of a merge those that it took from none of its parents
/// as they were, as what it joins are commits of the range too, or were reviewed.
private func filesOfEachCommit(of range: ReviewRange, in clone: String) throws -> [[String]] {
  let printed = try answer(
    git(
      [
        "log", "--root", "--format=%x01%H", "--name-only", "-z", "--no-renames",
        "--diff-merges=combined", range.tip,
      ] + range.excluded.map { "^\($0)" }), in: clone)
  let commits = printed.split(separator: "\u{1}").map { commit in
    // the hash, and a line's end before the first file
    commit.split(separator: "\0").dropFirst().enumerated().map { index, file in
      String(index == 0 ? file.drop { $0 == "\n" } : file)
    }.filter { !$0.isEmpty }
  }
  guard commits.count == range.commits.count else {
    throw Refused(
      "git log gave the files of \(commits.count) commits of the range up to \(range.tip.prefix(12)) in \(clone), which "
        + "has \(range.commits.count)")
  }
  return commits
}
