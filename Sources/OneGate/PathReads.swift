import Foundation

/// The most bytes of files that one turn is given of a path that is read whole, each file's path counted with it. Measured on
/// parts of this repository's sources, one turn each, by the lines of the files that stood in what the reviewer's tools gave
/// it: turns of 122, 227, 234 and 476 KB each read every line, with at the most 149, 217, 183 and 337 thousand tokens in
/// mind at once. So one of the bound leaves a reviewer room to look around and to prove a point, and one of twice as much
/// more than fills a model that holds 200 thousand.
let partOfAPathBound = 250_000

/// How many turns a part is given that end with the same file unread, before it waits for someone to ask.
let turnsOfAPart = 3

/// How a turn of a part ended.
enum PartEnd: Equatable {
  /// Every file it was given was read, and so many points were raised.
  case points(Int)
  case quotaSpent(at: String)
  /// `unread` are those of its files that were not read: of a reviewer that did not say, each it was given; nil where
  /// none was started, as by an error of OneGate's own, which says nothing of the files.
  case failed(at: String, why: String, unread: [String]?)

  var leftFilesUnread: Bool {
    if case .failed(_, _, .some) = self { true } else { false }
  }
}

/// The line of a part of a path that is read whole, in the note of the commit the path is read at:
/// `<reviewer> <model> read-part-<i>-of-<k> <path> <B> <points>`, or `failed at <time>: <why>` in place of the points, a
/// failure that left files unread with `unreadIs` and those at its end, `all` or a JSON array. An older OneGate reads
/// it as no line of a range.
struct PartLine: Equatable {
  enum End: Equatable {
    case points(Int)
    case failed(at: String, unread: Unread?)
  }
  enum Unread: Equatable {
    /// Each file the turn was given.
    case all
    case files([String])
  }
  let part: RangePart
  let path: String
  let commit: String
  let end: End

  private static let unreadIs = "; not read: "

  /// nil where `line` is none, or another reviewer's.
  init?(_ line: String, of reviewer: String) {
    // the path may hold blanks, and the hash after it is whole
    guard
      let read = line.wholeMatch(
        of: /(\S+) \S+ read-part-([0-9]+)-of-([0-9]+) (.+?) ([0-9a-f]{40}) (.*)/),
      read.output.1 == reviewer, let index = Int(read.output.2), let of = Int(read.output.3),
      index >= 1, index <= of
    else { return nil }
    part = RangePart(index: index, of: of)
    path = String(read.output.4)
    commit = String(read.output.5)
    let rest = read.output.6
    if let points = Int(rest), points >= 0 {
      end = .points(points)
      return
    }
    guard let failed = rest.wholeMatch(of: /failed at (\S+): .*/) else { return nil }
    var unread: Unread?
    if let begins = rest.range(of: Self.unreadIs) {
      let given = rest[begins.upperBound...]
      let files = try? JSONDecoder().decode([String].self, from: Data(given.utf8))
      unread = files.map(Unread.files) ?? .all
    }
    end = .failed(at: String(failed.output.1), unread: unread)
  }

  /// The line of a turn of `part` of `path` at `commit` that was given `asked` and ended as `end`.
  static func written(
    _ reviewer: Reviewer, _ part: RangePart, of path: String, at commit: String, asked: [String],
    end: PartEnd
  ) throws -> String {
    let given: String
    switch end {
    case .points(let points): given = String(points)
    case .quotaSpent(let at): given = "failed at \(at): \(reviewer.name)'s quota is spent"
    case .failed(let at, let why, let unread):
      var said = "failed at \(at): \(onOneLineWithoutKeys(why))"
      if let unread {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let files = String(decoding: try encoder.encode(unread), as: UTF8.self)
        // a path that holds a key goes into no note, and a file that is told otherwise than by its path would be lost
        let isWhole = unread.count < asked.count && onOneLineWithoutKeys(files) == files
        said += Self.unreadIs + (isWhole ? files : "all")
      }
      given = said
    }
    return
      "\(reviewer.name) \(reviewer.model) read-part-\(part.index)-of-\(part.of) \(path) \(commit) \(given)"
  }
}

/// A part of a path that is still to be read.
struct OpenPart: Equatable {
  let part: RangePart
  /// The files a turn of it is given now: those the last turn left unread, or all of the part.
  let files: [String]
  let due: Date
  /// How many turns left files unread.
  let cutShort: Int

  /// Whether it is given no turn until someone asks. Each turn is given what the one before left, so the files left now
  /// were left by each of them.
  var isGivenUp: Bool { cutShort >= turnsOfAPart }
}

/// A path whose entry of `"not-reviewed"` went, which each reviewer reads once whole, as it stood at the end of the range
/// that took the entry away.
struct PathBeingRead: Equatable {
  let path: String
  let commit: String
  /// The files of each part, in git's order.
  let parts: [[String]]
  let finished: Int
  /// Those that are neither finished nor ended by an entry that came back.
  let open: [OpenPart]

  /// How many parts nobody reads any more, as an entry names their files again.
  var ended: Int { parts.count - finished - open.count }
}

/// `files` in their order, split into parts of at most `bound` bytes, each file's path and a line's end counted with it. One
/// past the bound is a part by itself.
func partsOfAPath(_ files: [(path: String, bytes: Int)], atMost bound: Int = partOfAPathBound)
  -> [[String]]
{
  var parts: [[String]] = []
  var size = 0
  for file in files {
    let bytes = file.bytes + file.path.utf8.count + 1
    if parts.isEmpty || size + bytes > bound {
      parts.append([])
      size = 0
    }
    parts[parts.count - 1].append(file.path)
    size += bytes
  }
  return parts
}

/// The files that `path` holds in the tree of `commit` with their bytes, in git's order, without the paths left out of a
/// review and those that an entry of `"not-reviewed"` there names, as one that is wider or narrower than the one that went. A
/// submodule is no file.
private func filesToRead(of path: String, at commit: String, in clone: String) throws -> [(
  path: String, bytes: Int
)] {
  let entries = try pathsNotReviewed(at: commit, in: clone).entries
  let went = PathNotReviewed(path: path, why: "")
  // a tree's paths as a difference from the empty tree, as ls-tree takes no glob
  let empty = try answer(git(["hash-object", "-t", "tree", "/dev/null"]), in: clone)
  let leftOut = Set(
    try answer(
      git(
        ["diff", "--no-color", "--no-renames", "--name-only", "-z", empty, commit, "--"]
          + leftOutPathspecs(excluding: false)), in: clone
    ).split(separator: "\0").map(String.init))
  return try answer(git(["ls-tree", "-r", "-z", "-l", commit]), in: clone)
    .split(separator: "\0").compactMap { line in
      // <mode> <kind> <hash> <bytes>, a tab, and the path
      guard let tab = line.firstIndex(of: "\t") else { return nil }
      let file = String(line[line.index(after: tab)...])
      guard let bytes = line[..<tab].split(separator: " ").last.flatMap({ Int($0) }),
        went.holds(file), !leftOut.contains(file), !entries.contains(where: { $0.holds(file) })
      else { return nil }
      return (file, bytes)
    }
}

/// The departures of `reviewer`'s notes in `clone` that count, as `went` lines name them: of each path the newest, by the
/// commits that origin's default branch reaches; what was passed over is said.
private struct Departures {
  var counted: [(path: String, commit: String)] = []
  var said: [String] = []

  init(_ lines: [String], by reviewer: String, in clone: String, branch: String, tip: String) throws
  {
    var found: [(path: String, commit: String)] = []
    for line in lines.compactMap({ NotReviewedLine($0, of: reviewer) }) where line.kind == .went {
      let asked =
        "whether \(line.tip.prefix(12)) of a line of a path that is reviewed again is a commit"
      guard let commit = try commitNamed(line.tip, whichTells: asked, in: clone),
        try isReached(commit, by: tip, called: branch, in: clone)
      else {
        said.append(
          "\(line.path) went from \"not-reviewed\" in \(line.tip.prefix(12)), which \(branch) does not reach, so it is not "
            + "read whole there")
        continue
      }
      if !found.contains(where: { $0 == (line.path, commit) }) { found.append((line.path, commit)) }
    }
    counted = try found.filter { one in
      try !found.contains { other in
        try other.path == one.path && other.commit != one.commit
          && isReached(one.commit, by: other.commit, called: other.commit, in: clone)
      }
    }
  }
}

/// Whether `lines` hold a finished turn of every part of `path` at `commit`, however many those were when they were read, as
/// another version of OneGate may split it otherwise.
private func isReadWhole(_ path: String, at commit: String, lines: [PartLine]) -> Bool {
  var finished: [Int: Set<Int>] = [:]
  for line in lines where line.path == path && line.commit == commit {
    if case .points = line.end { finished[line.part.of, default: []].insert(line.part.index) }
  }
  return finished.contains { $0.value.count == $0.key }
}

/// The paths that `reviewer` is still to read whole in `clone`, from the notes fetched into `reviewNotesFetched`, and what
/// was passed over, each said as a line. A part is due as a range is: a day after its commit, and after a failed turn a day
/// after that. The files that an entry of origin's default branch names again are read by nobody.
func pathsBeingRead(in clone: String, by reviewer: String) throws -> (
  reads: [PathBeingRead], said: [String]
) {
  let noted = try linesNoted(by: reviewer, in: clone)
  // before the default branch is asked for, which only a path that went needs
  guard noted.contains(where: { NotReviewedLine($0, of: reviewer)?.kind == .went }) else {
    return ([], [])
  }
  let (branch, tip) = try defaultBranch(of: clone)
  let lines = noted.compactMap { PartLine($0, of: reviewer) }
  let departures = try Departures(noted, by: reviewer, in: clone, branch: branch, tip: tip)
  let entries = try pathsNotReviewed(at: tip, in: clone).entries
  var reads: [PathBeingRead] = []
  for (path, commit) in departures.counted
  where !isReadWhole(path, at: commit, lines: lines) {
    let parts = partsOfAPath(try filesToRead(of: path, at: commit, in: clone))
    let firstDue = try timeCommitted(commit, in: clone).addingTimeInterval(rangeWait)
    var finished = 0
    var open: [OpenPart] = []
    for (index, files) in parts.enumerated() {
      let part = RangePart(index: index + 1, of: parts.count)
      let turns = lines.filter { $0.path == path && $0.commit == commit && $0.part == part }
      var (left, due, cutShort) = (files, firstDue, 0)
      var isFinished = false
      // as they stand in the note, which is their order of time
      for turn in turns {
        switch turn.end {
        case .points: isFinished = true
        case .failed(let at, let unread):
          if let at = rangeLineTime(at) { due = at.addingTimeInterval(rangeWait) }
          if unread != nil { cutShort += 1 }
          if case .files(let names)? = unread {
            let kept = left.filter(names.contains)
            // names of none of them would leave the part with nothing to read, and never finished
            if !kept.isEmpty { left = kept }
          }
        }
      }
      if isFinished {
        finished += 1
        continue
      }
      left.removeAll { file in entries.contains { $0.holds(file) } }
      if !left.isEmpty {
        open.append(OpenPart(part: part, files: left, due: due, cutShort: cutShort))
      }
    }
    reads.append(
      PathBeingRead(path: path, commit: commit, parts: parts, finished: finished, open: open))
  }
  return (reads, departures.said)
}

/// What a run says of the parts that are open, or were ended by an entry that came back, one line a path.
func saidOfTheParts(of reads: [PathBeingRead]) -> [String] {
  reads.compactMap { read in
    let count = "\(read.parts.count) part\(read.parts.count == 1 ? "" : "s")"
    let since = "\(read.path) went from \"not-reviewed\" in \(read.commit.prefix(12))"
    let isNamedAgain =
      "\(read.ended) of its \(count) \(read.ended == 1 ? "is" : "are") read by nobody, as \"not-reviewed\" names "
      + "\(read.ended == 1 ? "its" : "their") files again"
    guard !read.open.isEmpty else { return read.ended > 0 ? "\(since), and \(isNamedAgain)" : nil }
    let waiting = read.open.filter { !$0.isGivenUp }
    let givenUp = read.open.filter(\.isGivenUp)
    var said = "\(since) and is read whole as it stood there: \(read.open.count) of \(count) open"
    if let next = waiting.map(\.due).min() {
      said += ", the next due at \(reviewTimeFormat().string(from: next))"
    }
    if !givenUp.isEmpty {
      said +=
        ", \(givenUp.map { "part \($0.part.index)" }.joined(separator: ", ")) only once someone asks, as "
        + "\(turnsOfAPart) turns left the same files unread: one-gate review range in the checkout, whose tip is "
        + "reviewed, gives the next open part a turn now"
    }
    return read.ended > 0 ? "\(said); \(isNamedAgain)" : said
  }
}

/// Of the open parts, the one whose turn it is: at `now` the one due longest, of those not given up; where that is nil
/// the same, due or not, and those given up after all others, as someone asks.
func partDueLongest(_ reads: [PathBeingRead], at now: Date?) -> (
  read: PathBeingRead, part: OpenPart
)? {
  let open = reads.flatMap { read in read.open.map { (read: read, part: $0) } }
  let due = open.filter { one in
    guard let now else { return true }
    return !one.part.isGivenUp && one.part.due <= now
  }
  return due.min { a, b in
    a.part.isGivenUp == b.part.isGivenUp
      ? a.part.due < b.part.due : b.part.isGivenUp
  }
}

/// The commits that changed files of a part while no reviewer was asked about them, the oldest range first and in each the
/// oldest commit, and the commits of the starts before which the notes do not say what was reviewed.
struct CommitsPassedOver: Equatable {
  var commits: [String] = []
  var notKnownBefore: [String] = []

  /// Those of the ranges that `reviewer` noted for an entry that names `files`, and those before a start of its ranges, as
  /// one noted by hand passes over all that stands between the finished range before it and itself. What a path's earlier
  /// read covered is left out.
  init(of files: [String], in read: PathBeingRead, by reviewer: String, in clone: String) throws {
    let lines = try linesNoted(by: reviewer, in: clone)
    let parts = lines.compactMap { PartLine($0, of: reviewer) }
    func reached(_ given: String, by tip: String) throws -> String? {
      let asked = "whether \(given.prefix(12)) of a reviewer's line is a commit"
      guard let commit = try commitNamed(given, whichTells: asked, in: clone),
        try isReached(commit, by: tip, called: String(tip.prefix(12)), in: clone)
      else { return nil }
      return commit
    }
    let noted = lines.compactMap { NotReviewedLine($0, of: reviewer) }
    var readBefore: [String] = []
    for line in noted where line.kind == .went {
      guard PathNotReviewed(path: line.path, why: "").encloses(read.path),
        let commit = try reached(line.tip, by: read.commit), commit != read.commit,
        isReadWhole(line.path, at: commit, lines: parts)
      else { continue }
      readBefore.append(commit)
    }
    var ranges: [(entry: PathNotReviewed, excluded: [String], tip: String)] = []
    for start in try startsNoted(by: reviewer, lines: lines, in: clone)
    where try reached(start.tip, by: read.commit) != nil {
      let older = try rangesBeganAfter(by: reviewer, lines: lines).compactMap {
        try reached($0, by: start.tip)
      }.filter { $0 != start.tip }
      if older.isEmpty {
        if try readBefore.allSatisfy({ try reached(start.tip, by: $0) == nil }) {
          notKnownBefore.append(start.tip)
        }
      } else {
        let all = PathNotReviewed(path: PathNotReviewed.everything, why: "")
        ranges.append((all, older, start.tip))
      }
    }
    for line in noted {
      guard case .passedOver = line.kind, let tip = try reached(line.tip, by: read.commit) else {
        continue
      }
      ranges.append((PathNotReviewed(path: line.path, why: ""), line.excluded, tip))
    }
    let timed = try ranges.map { (range: $0, at: try timeCommitted($0.tip, in: clone)) }
    for (range, _) in timed.sorted(by: { $0.at < $1.at }) {
      let named = Set(files.filter(range.entry.holds))
      guard !named.isEmpty else { continue }
      for (commit, changed) in try filesOfEachCommit(
        upTo: range.tip, after: range.excluded + readBefore, in: clone)
      where !named.isDisjoint(with: changed) && !commits.contains(commit) {
        commits.append(commit)
      }
    }
  }
}
