import Foundation

/// A point of a range's review as the reviewer wrote it: `found/<n>.md`, its title line `# …` and the text after it,
/// and the proofs of `found/<n>/` taken, by their paths in that folder.
struct FoundPoint: Equatable {
  let number: Int
  let title: String
  let text: String
  let proofs: [String]
}

/// What `found/` gave: its points in their order, and each thing of it left out, in OneGate's words.
struct FoundAnswer: Equatable {
  let points: [FoundPoint]
  let leftOut: [String]

  /// With `more` left out too, where it is given.
  func leavingOut(_ more: String?) -> FoundAnswer {
    FoundAnswer(points: points, leftOut: leftOut + (more.map { [$0] } ?? []))
  }

  /// Refused where what is to be written to the findings' repository, the proofs under `taken` too, holds the value of
  /// a variable the reviewer was given.
  fileprivate func refuseAValue(of values: [String: String], under taken: String) throws {
    if let name = nameOfAValue(in: Data(leftOut.joined(separator: "\n").utf8), of: values) {
      throw Refused(
        "a name in found/ held the value of \(name), which the reviewer was given, so nothing of it is kept"
      )
    }
    for point in points {
      let proofs = point.proofs.map { "\(point.number)/\($0)" }
      let words = ([point.title, point.text] + proofs).joined(separator: "\n")
      let files = try proofs.map { try Data(contentsOf: URL(fileURLWithPath: "\(taken)/\($0)")) }
      for data in [Data(words.utf8)] + files {
        guard let name = nameOfAValue(in: data, of: values) else { continue }
        throw Refused(
          "point \(point.number) or its proofs held the value of \(name), which the reviewer was given, so none of "
            + "its points are kept")
      }
    }
  }
}

/// The most files and folders that are looked at in `found/`, and the most in the whole of one point's folder there: a reviewer
/// makes any number of them, and the names of a folder are held to be put in their order. Of a `found/` with more nothing is
/// read, which is refused, and a point's folder with more is left out whole and named.
let namesOfFoundBound = 1000

/// What of `found/` is left out, in OneGate's words, as it is met: the first `named` of them, and how many more there are, as
/// each finding of the review names it all.
private struct LeftOut {
  static let named = 100

  private var first: [String] = []
  private var more = 0

  var isEmpty: Bool { first.isEmpty }

  var said: [String] {
    let others =
      more == 1 ? "1 thing more of found/, which is" : "\(more) things more of found/, which are"
    return first + (more == 0 ? [] : ["\(others) not named here"])
  }

  mutating func add(_ what: String) {
    if first.count < Self.named { first.append(what) } else { more += 1 }
  }
}

/// Where `foundAnswer` copies the proofs of a review in its `folder`: beside what the reviewer's mounts show, so that nobody
/// else writes there.
func proofsTaken(in folder: String) -> String { "\(folder)/proofs-taken" }

/// The most bytes a point's folder of proofs may hold: one past it is left out whole, and its finding says so. A point's
/// file past it is refused.
let proofsBound = 1 << 20

/// The reviewer's `found/` read for an answer whose last line says `count` points. Only regular files are taken, as
/// a link would bring a file of the machine into the findings' repository: a link or anything else is left out and
/// named, and so is a name that is no point's file `<n>.md` or folder `<n>/`, a folder of proofs past
/// `proofsBound` or `namesOfFoundBound`, and a proof that holds a key, or whose path does (`whyLeftOutForAKey`): the first
/// `LeftOut.named` of them, and how many others there are. Refused, with why, where it holds more names than
/// `namesOfFoundBound`, where the point files are not `1.md` to `<count>.md`, where anything stands there beside a count of 0, whose review writes no
/// finding to name it in, or where a point's file is past `proofsBound`, no UTF-8 or has no title line, as then the last
/// line or the files are wrong; and where any of it holds one of `values`, which the reviewer was given. With no `count`,
/// as of a turn that was cut short and whose points are kept all the same, each point's file that can be read is one, and
/// each that cannot is left out and named with why. What the system does not give of the proofs, as of a folder whose rights
/// the reviewer took away, is left out so with any count, and the point stands without it.
///
/// The files are the reviewer's, which may have left a program that writes on, so each is looked at and read by one descriptor
/// (`OpenedFolder`). The proofs are copied so to `taken`, a folder of OneGate's own that is made here, as `<n>/<path>`: what is
/// asked of them after that, and pushed, are the bytes that stand there.
func foundAnswer(
  in found: String, takingProofsTo taken: String, raised count: Int?,
  withoutValuesOf values: [String: String]
) throws -> FoundAnswer {
  if FileManager.default.fileExists(atPath: taken) { try removeFolderWithRightsTaken(taken) }
  try FileManager.default.createDirectory(atPath: taken, withIntermediateDirectories: true)
  let its = try OpenedFolder(at: found)
  guard let names = try its.names(atMost: namesOfFoundBound) else {
    throw Refused(
      "found/ holds more than the \(namesOfFoundBound) files and folders that are looked at there, so nothing of it is read"
    )
  }
  var leftOut = LeftOut()
  var files: [Int: OpenedFolder.Name] = [:]
  var folders: [Int: OpenedFolder.Name] = [:]
  for given in names {
    let name = given.text
    let stem = name.hasSuffix(".md") ? String(name.dropLast(3)) : name
    guard let number = Int(stem), String(number) == stem, number >= 1 else {
      leftOut.add("found/\(name), which is no point's file <n>.md or folder <n>/")
      continue
    }
    let kind: OpenedFolder.Kind
    do { kind = try its.kind(of: given) } catch {
      leftOut.add("found/\(name), \(whyNotTaken(error))")
      continue
    }
    switch (name.hasSuffix(".md"), kind) {
    case (true, .file): files[number] = given
    case (false, .folder): folders[number] = given
    default: leftOut.add("found/\(name), which is no regular file or folder")
    }
  }
  let numbers = files.keys.sorted()
  // each is 1 or more and stands once, and nothing is made as long as the count, which the reviewer gives
  if let count, numbers.count != count || numbers.last ?? 0 != count {
    throw Refused(
      "its last line says \(count) points, and found/ holds the point files "
        + (numbers.isEmpty ? "of none" : numbers.map { "\($0).md" }.joined(separator: ", ")))
  }
  var points: [FoundPoint] = []
  for (number, file) in files.sorted(by: { $0.key < $1.key }) {
    let (title, body): (String, ArraySlice<String>)
    do { (title, body) = try titleAndText(ofThePoint: number, in: its, as: file) } catch {
      guard count == nil else { throw error }
      leftOut.add("\(error)")
      continue
    }
    var proofs: [String] = []
    if let folder = folders[number] {
      let given = TakenProofs(folder, of: its, to: "\(taken)/\(number)")
      if let bound = given.passed {
        leftOut.add("found/\(number)/, which holds \(bound.said), so none of it is taken")
      } else {
        for path in given.notTaken {
          leftOut.add(
            "found/\(number)/\(path), which is no regular file, or a repository of its own")
        }
        for one in given.notRead { leftOut.add("found/\(number)/\(one.path), \(one.why)") }
        for proof in given.taken {
          if let why = try whyLeftOutForAKey(
            proof, in: "\(taken)/\(number)", called: "found/\(number)/")
          {
            leftOut.add(why)
          } else {
            proofs.append(proof)
          }
        }
      }
    }
    func isBlank(_ line: String) -> Bool { line.allSatisfy(\.isWhitespace) }
    // by where they stand, as a file may hold a million blank lines, each of which a removal would move
    let begun = body.drop(while: isBlank)
    let text = begun.prefix(upTo: begun.lastIndex { !isBlank($0) }.map { $0 + 1 } ?? begun.startIndex)
    points.append(
      FoundPoint(
        number: number, title: title, text: text.joined(separator: "\n"),
        proofs: proofs))
  }
  for number in Set(folders.keys).subtracting(numbers).sorted() {
    leftOut.add("found/\(number)/, of no point")
  }
  let answer = FoundAnswer(points: points, leftOut: leftOut.said)
  // before the refusal below, which names what is left out
  try answer.refuseAValue(of: values, under: taken)
  if count == 0, !leftOut.isEmpty {
    throw Refused(
      "its last line says 0 points, and found/ holds \(leftOut.said.joined(separator: "; "))")
  }
  return answer
}

/// Why something of `found/` is left out that an error kept from being read, without the path of the review's folder.
private func whyNotTaken(_ error: any Error) -> String {
  "which cannot be read: \((error as? NotRead)?.why ?? "\(error)")"
}

/// The title and the lines after it of a point's file `found/<number>.md`.
private func titleAndText(
  ofThePoint number: Int, in found: borrowing OpenedFolder, as name: OpenedFolder.Name
) throws -> (title: String, text: ArraySlice<String>) {
  let bytes: Data
  do {
    guard let file = try found.file(name) else {
      throw Refused("found/\(number).md is no regular file any more")
    }
    // no further than the bound, as the reviewer's program wrote the file, and nothing bounds what it writes
    guard let read = try file.bytes(atMost: proofsBound) else {
      throw Refused("found/\(number).md is past the \(proofsBound) bytes a point may hold")
    }
    bytes = read
  } catch let notRead as NotRead {
    throw Refused("found/\(number).md, \(whyNotTaken(notRead))")
  }
  guard let whole = String(data: bytes, encoding: .utf8) else {
    throw Refused("found/\(number).md is no UTF-8 text")
  }
  let lines = whole.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  let body = lines.drop { $0.allSatisfy(\.isWhitespace) }
  guard let title = body.first, title.hasPrefix("# "), title.count > 2 else {
    throw Refused("found/\(number).md begins with no title line # <title>")
  }
  return (String(title.dropFirst(2)), body.dropFirst())
}

/// Why the proof at `path` in `folder`, which the reviewer knows as `called`, is left out for a key (`kindsOfKeys`) in it or
/// in its path, with the key's kind and never the key, so no path that holds one either; nil where none is. A proof is a
/// program, pushed as it is, so nothing is written into it in the key's place, as is done in a point's own words
/// (`findingWritten`).
private func whyLeftOutForAKey(_ path: String, in folder: String, called: String) throws -> String?
{
  let why =
    "and a proof is pushed as it is, so none with a key is taken: it is kept nowhere, and the point's own words are what is "
    + "left of it"
  if let key = keysOfServices(in: path.utf8).first {
    return "a proof of \(called), whose path holds \(key.kind), \(why)"
  }
  let data = try Data(contentsOf: URL(fileURLWithPath: "\(folder)/\(path)"))
  return keysOfServices(in: data).first.map {
    "\(called)\(path), which holds \($0.kind), \(why)"
  }
}

/// The regular files of a folder of proofs, copied to one of OneGate's own while they are within its bounds. A link is not
/// followed.
private struct TakenProofs {
  /// What a point's proofs may be at the most.
  enum Bound {
    case bytes, names

    var said: String {
      switch self {
      case .bytes: "more than the \(proofsBound) bytes that a point's proofs may"
      case .names: "more than the \(namesOfFoundBound) files and folders that a point's proofs may"
      }
    }
  }

  /// Their paths in the folder, sorted.
  private(set) var taken: [String] = []
  /// What is no regular file or folder, by its path, and what git gives no such name or is no text.
  private(set) var notTaken: [String] = []
  /// What an error kept from being taken, by its path, which is empty for the folder itself, with why.
  private(set) var notRead: [(path: String, why: String)] = []
  /// The bound that the folder is past, nil where it is within both: it is left out whole then, so that nothing more of it is
  /// opened, made or gone into, and the three above are those of its beginning.
  private(set) var passed: Bound?
  /// How many bytes are copied, and how many names were met, neither ever past its bound.
  private var bytes = 0
  private var names = 0

  /// Of the folder `name` in `found`, copied to `folder`, which is made.
  init(_ name: OpenedFolder.Name, of found: borrowing OpenedFolder, to folder: String) {
    do {
      guard let its = try found.folder(name) else {
        throw Refused("it is no folder any more")
      }
      try take(its, at: "", to: folder)
    } catch { notRead.append(("", whyNotTaken(error))) }
  }

  private mutating func take(_ its: borrowing OpenedFolder, at relative: String, to folder: String)
    throws
  {
    guard let given = try its.names(atMost: namesOfFoundBound - names) else {
      passed = .names
      return
    }
    names += given.count
    try FileManager.default.createDirectory(
      atPath: "\(folder)/\(relative)", withIntermediateDirectories: true)
    for name in given {
      let path = relative.isEmpty ? name.text : "\(relative)/\(name.text)"
      // git adds no path of such a name to a repository
      guard name.isItsText, name.text.lowercased() != ".git" else {
        notTaken.append(path)
        continue
      }
      // one that cannot be read takes no other with it
      do { try take(name, of: its, at: path, to: folder) } catch {
        notRead.append((path, whyNotTaken(error)))
      }
      if passed != nil { return }
    }
  }

  /// What stands in `its` by the `name`, at `path` in the folder of proofs.
  private mutating func take(
    _ name: OpenedFolder.Name, of its: borrowing OpenedFolder, at path: String, to folder: String
  ) throws {
    switch try its.kind(of: name) {
    case .file:
      guard let file = try its.file(name) else {
        notTaken.append(path)
        return
      }
      // by what it held as it was opened, and by what it gives, as it may be written on since
      let left = proofsBound - bytes
      guard file.size <= left, let data = try file.bytes(atMost: left) else {
        passed = .bytes
        return
      }
      guard
        FileManager.default.createFile(
          atPath: "\(folder)/\(path)", contents: data,
          attributes: [.posixPermissions: file.isAProgram ? 0o700 : 0o600])
      else {
        throw Refused("\(folder)/\(path), a copy of a proof in found/, could not be written")
      }
      bytes += data.count
      taken.append(path)
    case .folder:
      guard let inner = try its.folder(name) else {
        notTaken.append(path)
        return
      }
      try take(inner, at: path, to: folder)
    case .another: notTaken.append(path)
    }
  }
}

/// What a range's finding says of its range, beside its points.
struct RangeReviewed {
  let repository: String
  let range: ReviewRange
  let reviewer: Reviewer
  let form: RangeCopyForm
  /// Each commit of the range as `<short> <subject>`, the newest first.
  let commits: [String]
  /// The machine it ran on, and where its answer is kept there.
  let machine: String
  let answer: String
  let raised: String
  let stands: WhereARangeStands

  var given: String {
    switch form {
    case .history: "the range's history cut at its first A"
    case .lastTree(let why):
      "the tip's tree alone, as \(why), with the difference from each A and each commit's patch beside it"
    }
  }
}

/// The id of a range's finding: `<repository>/range-<B12>-<reviewer>-<n>`, its proofs in the folder of that name.
func rangeFindingId(repository: String, tip: String, reviewer: String, number: Int) -> String {
  "\(repository)/range-\(tip.prefix(12))-\(reviewer)-\(number)"
}

/// What the id of each point begins with that was kept of a review that came to its bound,
/// `<repository>/bound-range-<B12>-<reviewer>-`, before a number that goes on through the tries of ranges that end there. It is
/// another than a finished review's, whose points with no note are taken for a range that was read whole.
private func prefixOfPointsKept(repository: String, tip: String, reviewer: String) -> String {
  "\(repository)/bound-range-\(tip.prefix(12))-\(reviewer)-"
}

/// The id of each of `points`, those that a review which ended as `end` gave, in their order. `standing` is what the
/// repository's findings hold: those of another range that ends at the same tip keep their ids, and the numbers go on after
/// them.
func idsOfThePoints(
  _ points: [FoundPoint], of review: RangeReviewed, end: RangeReviewEnd, standing: [Finding]
) -> [String] {
  let (repository, tip) = (review.repository, review.range.tip)
  let name = review.reviewer.name
  func last(_ prefix: String, where isOne: (Finding) -> Bool = { _ in true }) -> Int {
    standing.compactMap {
      $0.id.hasPrefix(prefix) && isOne($0) ? Int($0.id.dropFirst(prefix.count)) : nil
    }.max() ?? 0
  }
  guard case .atTheBound = end else {
    let before = last("\(repository)/range-\(tip.prefix(12))-\(name)-") {
      $0["reviewed"] != review.range.words
    }
    return points.map {
      rangeFindingId(
        repository: repository, tip: tip, reviewer: name, number: before + $0.number)
    }
  }
  let prefix = prefixOfPointsKept(repository: repository, tip: tip, reviewer: name)
  let before = last(prefix)
  return points.indices.map { "\(prefix)\(before + $0 + 1)" }
}

/// The key of the header of each finding of a review that came to its bound: the minutes that it had.
let minutesOfTheBound = "bound-minutes"

/// The titles of the points kept of the reviews that came to their bound and had one of the commits of `range`, among the
/// repository's findings, `written`, of whichever reviewer: a reviewer raises again what it is not told of. One whose commits the clone does not
/// hold any more, or the branch of `range` does not reach, had none of them.
func titlesKept(ofReviewsOfCommitsIn range: ReviewRange, among written: [Finding], in clone: String)
  throws -> [String]
{
  var had: [String: Bool] = [:]
  return try written.filter { finding in
    guard finding["kind"] == "range", finding[minutesOfTheBound] != nil,
      let its = finding["reviewed"].flatMap(NamedRange.init(words:))
    else { return false }
    if let known = had[its.words] { return known }
    let held = try commits(
      of: its, reachedBy: range.branch, called: range.branch, in: clone)
    had[its.words] = held.map { !$0.isDisjoint(with: range.commits) } ?? false
    return had[its.words] ?? false
  }.map(\.title)
}

/// The end of a point's finding, `landing` being the branch that was reviewed before it lands, as a sentence names it, where
/// it was one.
func howToHandleAPoint(_ id: String, before landing: String?) -> String {
  let beforeItLands =
    landing.map {
      "\n- It is of \($0), reviewed before it lands: mend it there, by a commit that is pushed to it. Its commits are not "
        + "read again once they landed as they are, so nobody else finds it, and no later review closes it."
    } ?? ""
  return """
    ## How to handle it

    - It is reference, not a verdict: verify it in the code or by a test before it counts. Read a proof before you run \
    it, and run it as a test would be run; weigh a patch as one of your own, never applied unread.\(beforeItLands)
    - Close it: \(closingCommands(id)).
    - Write nothing of it in a public repository: a commit there says what it mends, in its own words.
    """
}

/// What a point's finding says of the review that raised it.
enum ReviewOfAPoint {
  /// It read the range whole, and raised so many.
  case finished(points: Int)
  /// It was ended at its bound, which `line` notes: nil where that is noted nowhere, as of a range of a branch.
  case atTheBound(minutes: Int, line: String?)
}

/// The finding `id` of `point`, as the findings' repository holds it.
func rangeFinding(
  _ id: String, of point: FoundPoint, _ of: ReviewOfAPoint, _ review: RangeReviewed,
  leftOut: [String]
) throws -> Finding {
  let (header, which, whole): (String, String, String)
  switch of {
  case .finished(let total):
    let ofAll = "\(point.number) of \(total)"
    (header, which, whole) = ("point: \(ofAll)", "Point \(ofAll)", "")
  case .atTheBound(let minutes, let line):
    header =
      "point: \(point.number)\n\(minutesOfTheBound): \(minutes)"
      + (line.map { "\nnote: \($0)" } ?? "")
    which = "Point \(point.number)"
    whole = """
      **The review was ended at its bound of \(minutes) minutes, so the range was not read whole: more points may be in it, \
      and the last file that the reviewer wrote may not have been finished.**


      """
  }
  let proofs =
    point.proofs.isEmpty
    ? ["None taken."] : point.proofs.map { "- `\(id)/\($0)`" }
  let file = """
    ---
    state: open
    kind: range
    repository: \(review.repository)
    reviewer: \(review.reviewer.name)
    model: \(review.reviewer.model)
    reviewed: \(review.range.words)
    \(header)\(review.stands.branches.map { "\nbranch: \($0)" } ?? "")
    machine: \(review.machine)
    system: linux
    raised: \(review.raised)
    ---
    # \(point.title)

    \(which) of the review by \(review.reviewer.name) (\(review.reviewer.model)) of the range \
    `\(review.range.words)` of \(review.stands.ofItsBranches.map { "\($0) of " } ?? "")\(review.repository), given \
    \(review.given). The whole answer is on \(review.machine) at \
    `\(review.answer)`.

    \(whole)**The reviewer could build and run tests, and the point says what it ran, or that it ran nothing. Check it in the \
    code or by a test before anything else.**

    The range's \(review.commits.count) commit\(review.commits.count == 1 ? "" : "s"), newest first:

    \(review.commits.map { "- \($0)" }.joined(separator: "\n"))

    ## The point

    \(point.text)

    ## Its proof

    \((proofs + leftOut.map { "Left out of the answer: \($0)." }).joined(separator: "\n"))

    \(howToHandleAPoint(id, before: review.stands.ofItsBranches))

    """
  return try findingWritten(id, file)
}

/// The id of the finding of a range's failed review: `<repository>/failed-range-<B12>-<reviewer>`.
func failedRangeFindingId(repository: String, tip: String, reviewer: String) -> String {
  "\(repository)/failed-range-\(tip.prefix(12))-\(reviewer)"
}

/// The finding of a range's review that failed as `why`, at the time `raised` names: the `failures`th failure of a
/// range ending at its tip.
func failedRangeFinding(_ review: RangeReviewed, why: String, failures: Int) throws -> Finding {
  let id = failedRangeFindingId(
    repository: review.repository, tip: review.range.tip, reviewer: review.reviewer.name)
  let tip = String(review.range.tip.prefix(12))
  let file = """
    ---
    state: open
    kind: failed
    repository: \(review.repository)
    reviewer: \(review.reviewer.name)
    model: \(review.reviewer.model)
    reviewed: \(review.range.words)
    failures: \(failures)
    machine: \(review.machine)
    system: linux
    raised: \(review.raised)
    ---
    # Review failed (\(review.reviewer.name) \(review.reviewer.model)): the range ending at \(tip)

    The review of the range `\(review.range.words)` of \(review.repository) by \(review.reviewer.name) \
    (\(review.reviewer.model)) failed on \(review.machine) at \(review.raised), its failure \(failures) of a range ending \
    there.

    **Why:** \(onOneLineWithoutKeys(why))

    **What follows:** its commits are not counted as reviewed. It is tried again with the next range that holds \(tip): \
    a new tip once it is due, or this tip by \(review.reviewer.name) a day after \(review.raised), and at once by another \
    reviewer that has not failed on it. What the reviewer said, if it ran, is on \(review.machine) \
    at `\(review.answer)`.

    ## How to handle it

    - The failure is the review's: where its why names nothing of this repository, nothing here is to mend. It is closed \
    as reviewed once a range holding \(tip) is reviewed, or by \(closingCommands(id)).

    """
  return try findingWritten(id, file)
}

/// The finding of a range whose review came to its bound of `minutes`, which `line` notes: the `failures`th failure of a range
/// ending at its tip. `kept` are the ids of the points that are kept, `leftOut` what is not of what it had written, and `why`,
/// where it is not empty, why nothing is. `whatFollows` is what becomes of the range's commits now.
func rangeAtTheBoundFinding(
  _ review: RangeReviewed, minutes: Int, line: String, kept: [String], leftOut: [String],
  why: String, failures: Int, followedBy whatFollows: WhatFollowsTheBound
) throws -> Finding {
  let name = review.reviewer.name
  let id = failedRangeFindingId(
    repository: review.repository, tip: review.range.tip, reviewer: name)
  let tip = String(review.range.tip.prefix(12))
  let count = review.range.commits.count
  let commits = "\(count) commit\(count == 1 ? "" : "s")"
  let points =
    kept.isEmpty
    ? (why.isEmpty
      ? "nothing, as the reviewer had written no point that can be read"
      : onOneLineWithoutKeys(why))
    : "the points that the reviewer had written by then, \(kept.map { "`\($0)`" }.joined(separator: ", "))"
  let left = leftOut.map { " Left out of what it had written: \($0)." }.joined()
  let (follows, handling): (String, String)
  let closing =
    "it is closed as reviewed once a range holding \(tip) is reviewed, or by \(closingCommands(id))."
  let newestFirst = review.commits.map { "- \($0)" }.joined(separator: "\n")
  switch whatFollows {
  case .nobody:
    follows = """
      this range was given to a reviewer \(triesAtTheBound) times and read whole neither time. It is not given to one \
      again: the ranges begin after \(tip). The range is not reviewed, and no later review closes this finding. It holds \
      \(commits), newest first, for whoever handles the finding to read:

      \(newestFirst)
      """
    handling =
      "- Read those commits, as nobody else does, and mend what is wrong in them. Then close it, by "
      + "\(closingCommands(id))."
  case .theSameRange:
    follows = """
      the range, \(commits), is not counted as reviewed, and none that begins where it does is smaller: \(name) is given it \
      once more, a day after \(review.raised). Another reviewer may have it before that. Once it \
      came to its bound \(triesAtTheBound) times, whoever had it, it is given to nobody any more, and the ranges begin after \
      \(tip). It holds, newest first:

      \(newestFirst)
      """
    handling =
      "- Nothing here is to mend while the range is given to a reviewer: \(closing) Where one-gate review says that it is "
      + "given to nobody any more, read those commits, as nobody else does, mend what is wrong in them, and close it by the "
      + "same commands."
  case .smallerRanges:
    follows = """
      the range, \(commits), is not counted as reviewed. Until \(tip) is reviewed, each range holds \
      \(max(1, count / 2)) at the most, whoever reviews it, or its first commit alone with what that merges, and the next is \
      due at once.
      """
    handling = "- Nothing here is to mend: \(closing)"
  }
  let file = """
    ---
    state: open
    kind: failed
    repository: \(review.repository)
    reviewer: \(name)
    model: \(review.reviewer.model)
    reviewed: \(review.range.words)
    failures: \(failures)
    \(minutesOfTheBound): \(minutes)
    note: \(line)
    machine: \(review.machine)
    system: linux
    raised: \(review.raised)
    ---
    # Review ended at its bound (\(name) \(review.reviewer.model)): the range ending at \(tip)

    The review of the range `\(review.range.words)` of \(review.repository) by \(name) (\(review.reviewer.model)) was ended \
    on \(review.machine) at \(review.raised), its failure \(failures) of a range ending there.

    **Why:** OneGate ended it at its bound of \(minutes) minutes, before the reviewer had read the range whole.

    **What is kept:** \(points).\(left) What the reviewer said is on \(review.machine) at `\(review.answer)`.

    **What follows:** \(follows)

    ## How to handle it

    \(handling)

    """
  return try findingWritten(id, file)
}

/// The finding of a file OneGate wrote, refused with the file where its own reader of findings does not read it. A key in
/// it, as in a commit's subject or in what the reviewer quotes, is told by its kind, as the file is pushed.
func findingWritten(_ id: String, _ file: String) throws -> Finding {
  let file = withoutKeys(file)
  guard let finding = Finding(id: id, file: file) else {
    throw Refused(
      "OneGate wrote a finding \(id) that it does not read (Finding's init), which is:\n\(file)")
  }
  return finding
}

/// What a review of a range that ended as `end` writes: its points, and closed as reviewed each open failure, of
/// whichever reviewer, whose range ended at a commit of this one; or its failure, as `why`, counted on from the one that stands
/// for the same tip; or, where it came to its bound, that failure and the points it had written by then; or for a spent quota
/// nothing. `standing` is what the repository's findings hold. Of a range that stood on another branch than the default one
/// its points alone are written where it did not finish: no daily review is told of its failure, which says nothing of what
/// that one has to read. Nor does it close a failure but where the range `isOnTheDefaultBranch` by now, as one that landed while
/// its review ran: a daily range that failed there is given to nobody again, as its commits count by this review.
func findingsOfARange(
  _ review: RangeReviewed, end: RangeReviewEnd, why: String, given: FoundAnswer,
  isOnTheDefaultBranch: Bool, standing: [Finding]
) throws -> [Finding] {
  let name = review.reviewer.name
  let ofFailures = "\(review.repository)/failed-range-"
  let ids = idsOfThePoints(given.points, of: review, end: end, standing: standing)
  func points(_ of: ReviewOfAPoint) throws -> [Finding] {
    try zip(ids, given.points).map {
      try rangeFinding($0, of: $1, of, review, leftOut: given.leftOut)
    }
  }
  /// How many failures of a range ending at the tip there are with this one.
  func failures() -> Int {
    let id = failedRangeFindingId(
      repository: review.repository, tip: review.range.tip, reviewer: name)
    return (standing.first { $0.id == id }?["failures"].flatMap { Int($0) } ?? 0) + 1
  }
  switch (review.stands, end) {
  case (_, .quotaSpent), (.onBranches, .failed): return []
  case (.onBranches, .atTheBound(_, let minutes)):
    return try points(.atTheBound(minutes: minutes, line: nil))
  case (_, .failed): return [try failedRangeFinding(review, why: why, failures: failures())]
  case (.onTheDefaultBranch(let follows), .atTheBound(_, let minutes)):
    guard
      let line = rangeNoteLine(
        review.reviewer, excluded: review.range.excluded, tip: review.range.tip, end: end)
    else { return [] }
    let failed = try rangeAtTheBoundFinding(
      review, minutes: minutes, line: line, kept: ids, leftOut: given.leftOut, why: why,
      failures: failures(), followedBy: follows)
    return try points(.atTheBound(minutes: minutes, line: line)) + [failed]
  case (_, .points):
    let points = try points(.finished(points: given.points.count))
    guard isOnTheDefaultBranch else { return points }
    let mended = standing.filter { failed in
      guard failed.isOpen, failed.id.hasPrefix(ofFailures) else {
        return false
      }
      let tip = failed.id.dropFirst(ofFailures.count).prefix(12)
      return review.range.commits.contains { $0.hasPrefix(tip) }
    }
    return points
      + mended.map { $0.closed(.reviewed(range: review.range.words), at: review.raised) }
  }
}
