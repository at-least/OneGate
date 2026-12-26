import Foundation

/// The line by which a repository is read whole once, a baseline, in the note of the commit it is read at:
/// `<reviewer> <model> baseline <T>`. Its parts are those of the path `PathNotReviewed.everything` at T, in lines of their own
/// (`PartLine`). It is no line of a range and no start, and an older OneGate reads it as none of anything.
struct BaselineLine: Equatable {
  /// The one that reads its parts.
  let reviewer: String
  let commit: String

  /// nil where `line` is none.
  init?(_ line: String) {
    guard let read = line.wholeMatch(of: /(\S+) \S+ baseline ([0-9a-f]{64}|[0-9a-f]{40})/) else {
      return nil
    }
    (reviewer, commit) = (String(read.output.1), String(read.output.2))
  }

  static func written(_ reviewer: Reviewer, at commit: String) -> String {
    "\(reviewer.name) \(reviewer.model) baseline \(commit)"
  }

  /// The one that counts of `lines`, those of every reviewer, whose commits the default branch reaches, nil where there is none, and
  /// what is said of the others. Of two that were written at the same time, each before the other's was seen, that of the earlier
  /// commit counts, and of two at one commit, or at commits of which neither reaches the other, the first by the commit's id and
  /// then the reviewer's name: so every machine takes the same one by the notes alone, whichever push came first.
  static func thatCounts(among lines: [BaselineLine], by ancestry: Ancestry) -> (
    one: BaselineLine?, said: [String]
  ) {
    var standing: [BaselineLine] = []
    for line in lines where ancestry.commitOnTheBranch(line.commit) != nil {
      if !standing.contains(line) { standing.append(line) }
    }
    let first = standing.filter { one in
      !standing.contains { $0.commit != one.commit && ancestry.reaches(one.commit, $0.commit) }
    }.min { ($0.commit, $0.reviewer) < ($1.commit, $1.reviewer) }
    guard let first else { return (nil, []) }
    return (
      first,
      standing.filter { $0 != first }.map {
        "\($0.words) counts for nothing, as \(first.words) was noted at the same time, and of two the one of the earlier "
          + "commit counts, or at one commit the first by the reviewer's name"
      }
    )
  }

  /// `the baseline of fake at 0123456789ab`
  var words: String { "the baseline of \(reviewer) at \(commit.prefix(12))" }
}

/// The files that a baseline leaves out of its parts, and a path's read does not.
struct LeftOutOfABaseline {
  /// Those that .gitattributes of the commit marks `linguist-generated` or `linguist-vendored`.
  private(set) var marked: Set<String> = []
  /// Of the others, those that are no text, by their bytes alone: with a NUL among the first ones, as git tells it.
  private(set) var noText: Set<String> = []

  var all: Set<String> { marked.union(noText) }

  func holds(_ file: String) -> Bool { marked.contains(file) || noText.contains(file) }

  /// Of `files`, which the tree of `commit` holds.
  init(among files: [FileToRead], at commit: String, in clone: String) throws {
    if files.isEmpty { return }
    marked = try Self.marked(among: files, at: commit, in: clone)
    let left = Dictionary(grouping: files.filter { !marked.contains($0.path) }, by: \.id)
    guard !left.isEmpty else { return }
    try inFolder { scratch in
      let given = "\(scratch)/ids"
      let ids = left.keys.sorted()
      try write(eachLineOf: ids, to: given) { $0 }
      try sayingWhatMends(clone, whereItIsNotKnown: "which files of \(commit.prefix(12)) are text")
      {
        try reading(
          whatIsPrintedBy: git(["cat-file", "--batch", "--buffer"]), in: clone, reading: given
        ) { answers in
          for id in ids {
            // id, type and size, then the file, which is read as it comes and held nowhere, and the end of its line
            let line = String(
              decoding: try answers.part(endedBy: UInt8(ascii: "\n")) ?? [], as: UTF8.self)
            guard let size = line.split(separator: " ").last.flatMap({ Int($0) }) else {
              throw Refused(
                "which files of \(commit.prefix(12)) are text is not known, as git cat-file gave no size of \(id), but "
                  + "\(line)\n\(mendOfWhatNoOriginPromised)")
            }
            if try answers.take(size, keeping: bytesThatTellText).contains(0) {
              noText.formUnion(left[id, default: []].map(\.path))
            }
            _ = try answers.take(1, keeping: 0)
          }
        }
      }
    }
  }

  /// By the commit's own .gitattributes, and none of the machine's, the clone's or the files checked out: each machine is to
  /// leave out the same.
  private static func marked(among files: [FileToRead], at commit: String, in clone: String) throws
    -> Set<String>
  {
    let tree = try answer(git(["rev-parse", "\(commit)^{tree}"]), in: clone)
    let held = try attributesHeld(by: [tree], in: clone)[tree] ?? AttributesHeld()
    if held.files.isEmpty { return [] }
    let attributes = ["linguist-generated", "linguist-vendored"]
    return try withCommittedBytes(of: clone) { borrowed, environment in
      let source = try held.source(
        of: tree, in: clone, writingInto: "\(borrowed)/.git/objects")
      return try inFolder { scratch in
        let given = "\(scratch)/paths"
        try Data(files.map(\.path).joined(separator: "\0").utf8)
          .write(to: URL(fileURLWithPath: given))
        var marked: Set<String> = []
        try reading(
          whatIsPrintedBy: git(["check-attr", "--source=\(source)", "--stdin", "-z"] + attributes),
          in: borrowed, environment: .ofThisProcess(adding: environment), reading: given
        ) { answers in
          // path, attribute and value, each ended by a NUL, in the order of the files
          for file in files {
            for _ in attributes {
              _ = try answers.part(endedBy: 0)
              _ = try answers.part(endedBy: 0)
              guard let value = try answers.part(endedBy: 0) else {
                throw notReadOfAttributes([], of: "check-attr")
              }
              if !["unspecified", "unset", "false"].contains(String(decoding: value, as: UTF8.self))
              {
                marked.insert(file.path)
              }
            }
          }
        }
        return marked
      }
    }
  }
}

/// How many bytes of a file git looks at for a NUL, by which it takes the file for no text.
private let bytesThatTellText = 8000
