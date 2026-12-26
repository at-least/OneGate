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

  /// Refused where what is to be written to the findings' repository, the proofs under `found` too, holds the value of
  /// a variable the reviewer was given.
  fileprivate func refuseAValue(of values: [String: String], under found: String) throws {
    if let name = nameOfAValue(in: Data(leftOut.joined(separator: "\n").utf8), of: values) {
      throw Refused(
        "a name in found/ held the value of \(name), which the reviewer was given, so nothing of it is kept"
      )
    }
    for point in points {
      let proofs = point.proofs.map { "\(point.number)/\($0)" }
      let words = ([point.title, point.text] + proofs).joined(separator: "\n")
      let files = try proofs.map { try Data(contentsOf: URL(fileURLWithPath: "\(found)/\($0)")) }
      for data in [Data(words.utf8)] + files {
        guard let name = nameOfAValue(in: data, of: values) else { continue }
        throw Refused(
          "point \(point.number) or its proofs held the value of \(name), which the reviewer was given, so none of "
            + "its points are kept")
      }
    }
  }
}

/// The most bytes a point's folder of proofs may hold: one past it is left out whole, and its finding says so. A point's
/// file past it is refused.
let proofsBound = 1 << 20

/// The reviewer's `found/` read for an answer whose last line says `count` points. Only regular files are taken, as
/// a link would bring a file of the machine into the findings' repository: a link or anything else is left out and
/// named, and so is a name that is no point's file `<n>.md` or folder `<n>/`, a folder of proofs past
/// `proofsBound`, and a proof that holds a key, or whose path does (`whyLeftOutForAKey`). Refused, with why, where
/// the point files are not `1.md` to `<count>.md`, where anything stands there beside a count of 0, whose review writes no
/// finding to name it in, or where a point's file is past `proofsBound`, no UTF-8 or has no title line, as then the last
/// line or the files are wrong; and where any of it holds one of `values`, which the reviewer was given. With no `count`,
/// as of a turn that was cut short and whose points are kept all the same, each point's file that can be read is one, and
/// each that cannot is left out and named with why.
func foundAnswer(
  in found: String, raised count: Int?, withoutValuesOf values: [String: String]
) throws -> FoundAnswer {
  var leftOut: [String] = []
  var files: [Int: String] = [:]
  var folders: Set<Int> = []
  for name in try FileManager.default.contentsOfDirectory(atPath: found).sorted() {
    let path = "\(found)/\(name)"
    let kind = try FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
    let stem = name.hasSuffix(".md") ? String(name.dropLast(3)) : name
    guard let number = Int(stem), String(number) == stem, number >= 1 else {
      leftOut.append("found/\(name), which is no point's file <n>.md or folder <n>/")
      continue
    }
    switch (name.hasSuffix(".md"), kind) {
    case (true, .typeRegular?): files[number] = path
    case (false, .typeDirectory?): folders.insert(number)
    default: leftOut.append("found/\(name), which is no regular file or folder")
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
    do { (title, body) = try titleAndText(ofThePointAt: file, number: number) } catch {
      guard count == nil, error is Refused else { throw error }
      leftOut.append("\(error)")
      continue
    }
    var proofs: [String] = []
    if folders.contains(number) {
      let (taken, notTaken, bytes) = try regularFiles(under: "\(found)/\(number)")
      leftOut += notTaken.map {
        "found/\(number)/\($0), which is no regular file, or a repository of its own"
      }
      if bytes > proofsBound {
        leftOut.append(
          "found/\(number)/, of \(bytes) bytes, past the \(proofsBound) a point's proofs may hold")
      } else {
        for proof in taken {
          if let why = try whyLeftOutForAKey(
            proof, in: "\(found)/\(number)", called: "found/\(number)/")
          {
            leftOut.append(why)
          } else {
            proofs.append(proof)
          }
        }
      }
    }
    var text = Array(body)
    while text.first?.allSatisfy(\.isWhitespace) == true { text.removeFirst() }
    while text.last?.allSatisfy(\.isWhitespace) == true { text.removeLast() }
    points.append(
      FoundPoint(
        number: number, title: title, text: text.joined(separator: "\n"),
        proofs: proofs))
  }
  for number in folders.subtracting(numbers).sorted() {
    leftOut.append("found/\(number)/, of no point")
  }
  let answer = FoundAnswer(points: points, leftOut: leftOut)
  // before the refusal below, which names what is left out
  try answer.refuseAValue(of: values, under: found)
  if count == 0, !leftOut.isEmpty {
    throw Refused(
      "its last line says 0 points, and found/ holds \(leftOut.joined(separator: "; "))")
  }
  return answer
}

/// The title and the lines after it of the point's file at `path`, `found/<number>.md`.
private func titleAndText(ofThePointAt path: String, number: Int) throws -> (
  title: String, text: ArraySlice<String>
) {
  // no further than the bound, as the reviewer's program wrote the file, and nothing bounds what it writes
  var bytes = Data()
  try eachPiece(ofFile: path) { piece in
    bytes += piece
    return bytes.count <= proofsBound
  }
  guard bytes.count <= proofsBound else {
    throw Refused("found/\(number).md is past the \(proofsBound) bytes a point may hold")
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

/// The regular files under `folder`, by their paths there, sorted; what is no regular file or folder, by its path; and
/// the bytes of the files taken. A link is not followed.
private func regularFiles(under folder: String) throws -> (
  taken: [String], notTaken: [String], bytes: Int
) {
  var taken: [String] = []
  var notTaken: [String] = []
  var bytes = 0
  func walk(_ relative: String) throws {
    let here = relative.isEmpty ? folder : "\(folder)/\(relative)"
    for name in try FileManager.default.contentsOfDirectory(atPath: here).sorted() {
      let path = relative.isEmpty ? name : "\(relative)/\(name)"
      // git adds no path of such a name to a repository
      if name.lowercased() == ".git" {
        notTaken.append(path)
        continue
      }
      let attributes = try FileManager.default.attributesOfItem(atPath: "\(folder)/\(path)")
      switch attributes[.type] as? FileAttributeType {
      case .typeRegular?:
        guard let size = (attributes[.size] as? NSNumber)?.intValue else {
          throw Refused("the size of a proof in found/ was not given by the system")
        }
        taken.append(path)
        bytes += size
      case .typeDirectory?: try walk(path)
      default: notTaken.append(path)
      }
    }
  }
  try walk("")
  return (taken, notTaken, bytes)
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
  /// What becomes of the range's commits where it came to its bound now.
  let followsTheBound: WhatFollowsTheBound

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
private let minutesOfTheBound = "bound-minutes"

/// The titles of the points kept of the reviews that came to their bound and had one of the commits of `range`, among the
/// repository's findings, `written`, of whichever reviewer: a reviewer raises again what it is not told of. One whose commits the clone does not
/// hold any more, or the default branch does not reach, had none of them.
func titlesKept(ofReviewsOfCommitsIn range: ReviewRange, among written: [Finding], in clone: String)
  throws -> [String]
{
  var had: [String: Bool] = [:]
  return try written.filter { finding in
    guard finding["kind"] == "range", finding[minutesOfTheBound] != nil, let line = finding["note"],
      let its = RangeLine(line)?.range
    else { return false }
    if let known = had[its.words] { return known }
    let held = try commits(
      of: its, reachedBy: range.branch, called: range.branch, in: clone)
    had[its.words] = held.map { !$0.isDisjoint(with: range.commits) } ?? false
    return had[its.words] ?? false
  }.map(\.title)
}

/// The end of a point's finding.
func howToHandleAPoint(_ id: String) -> String {
  """
  ## How to handle it

  - It is reference, not a verdict: verify it in the code or by a test before it counts. Read a proof before you run \
  it, and run it as a test would be run; weigh a patch as one of your own, never applied unread.
  - Close it: \(closingCommands(id)).
  - Write nothing of it in a public repository: a commit there says what it mends, in its own words.
  """
}

/// What a point's finding says of the review that raised it.
enum ReviewOfAPoint {
  /// It read the range whole, and raised so many.
  case finished(points: Int)
  /// It was ended at its bound, which `line` notes.
  case atTheBound(minutes: Int, line: String)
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
    header = "point: \(point.number)\n\(minutesOfTheBound): \(minutes)\nnote: \(line)"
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
    \(header)
    machine: \(review.machine)
    system: linux
    raised: \(review.raised)
    ---
    # \(point.title)

    \(which) of the review by \(review.reviewer.name) (\(review.reviewer.model)) of the range \
    `\(review.range.words)` of \(review.repository), given \(review.given). The whole answer is on \(review.machine) at \
    `\(review.answer)`.

    \(whole)**The reviewer could build and run tests, and the point says what it ran, or that it ran nothing. Check it in the \
    code or by a test before anything else.**

    The range's \(review.commits.count) commit\(review.commits.count == 1 ? "" : "s"), newest first:

    \(review.commits.map { "- \($0)" }.joined(separator: "\n"))

    ## The point

    \(point.text)

    ## Its proof

    \((proofs + leftOut.map { "Left out of the answer: \($0)." }).joined(separator: "\n"))

    \(howToHandleAPoint(id))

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
/// where it is not empty, why nothing is.
func rangeAtTheBoundFinding(
  _ review: RangeReviewed, minutes: Int, line: String, kept: [String], leftOut: [String],
  why: String, failures: Int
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
  switch review.followsTheBound {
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
      once more, a day after \(review.raised). Another reviewer may have it before that, with what came on top of it. Once it \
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
      the range, \(commits), is not counted as reviewed. Until \(tip) is reviewed, each range of \(name) holds \
      \(max(1, count / 2)) at the most, or its first commit alone with what that merges, and the next is due at once. Another \
      reviewer may have the same range before that, by its own number of commits.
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
/// nothing. `standing` is what the repository's findings hold.
func findingsOfARange(
  _ review: RangeReviewed, end: RangeReviewEnd, why: String, given: FoundAnswer,
  standing: [Finding]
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
  switch end {
  case .quotaSpent: return []
  case .failed: return [try failedRangeFinding(review, why: why, failures: failures())]
  case .atTheBound(_, let minutes):
    guard
      let line = rangeNoteLine(
        review.reviewer, excluded: review.range.excluded, tip: review.range.tip, end: end)
    else { return [] }
    let failed = try rangeAtTheBoundFinding(
      review, minutes: minutes, line: line, kept: ids, leftOut: given.leftOut, why: why,
      failures: failures())
    return try points(.atTheBound(minutes: minutes, line: line)) + [failed]
  case .points:
    let points = try points(.finished(points: given.points.count))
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
