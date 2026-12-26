import Foundation

/// The .gitattributes files that a tree holds, by which git says of the files of a commit whether each is binary and
/// whether a filter is to encrypt it.
struct AttributesHeld: Hashable {
  /// The id of each regular file, by its path.
  fileprivate(set) var files: [Data: String] = [:]
  /// The paths of those that are links. The words of a link are the path it leads to and no attributes, and are read as none
  /// here, though git takes them for some where it reads a tree, or the index, as it does for a link that is checked out and
  /// staged: through the link itself, to the file it leads to, it reads none.
  fileprivate(set) var links: Set<Data> = []

  /// The tree that git is to read the attributes from, for `--attr-source` and for check-attr's `--source`: `tree`, whose
  /// these are, or where it holds one that is a link a tree of the regular ones alone, written into the folder `objects`.
  func source(of tree: String, in repository: String, writingInto objects: String) throws -> String
  {
    if links.isEmpty { return tree }
    return try inFolder { scratch in
      let (index, given) = ("\(scratch)/index", "\(scratch)/given")
      var entries = Data()
      for (path, id) in files { entries += Data("100644 \(id)\t".utf8) + path + [0] }
      try entries.write(to: URL(fileURLWithPath: given))
      let environment = ProgramEnvironment.ofThisProcess(adding: ["GIT_OBJECT_DIRECTORY": objects])
      try write(
        whatIsPrintedBy: git(["update-index", "-z", "--index-info"], index: index),
        to: "\(scratch)/printed", in: repository, environment: environment, reading: given)
      return try answer(git(["write-tree"], index: index), in: repository, environment: environment)
    }
  }
}

/// What each of `trees`, given by its id, holds of them: by one program of git's, each tree held against the one before it,
/// so that of the thousand trees of a push, which are nearly the same, git opens the folders alone that differ.
func attributesHeld(by trees: [String], in repository: String) throws -> [String: AttributesHeld] {
  var seen: Set<String> = []
  let trees = trees.filter { seen.insert($0).inserted }
  // the first against the tree of no file, as git diff-tree takes a pattern of paths and git ls-tree none
  let pairs = zip([try emptyTree(in: repository)] + trees, trees)
  // --raw's own form: mode mode id id status, of the file whose path is next
  let words = [
    "diff-tree", "--stdin", "-r", "-z", "--no-renames", "--", ":(glob)**/.gitattributes",
  ]
  return try inFolder { scratch in
    let (given, list) = ("\(scratch)/given", "\(scratch)/list")
    try write(eachLineOf: pairs, to: given) { "\($0.0) \($0.1)" }
    try write(whatIsPrintedBy: git(words), to: list, in: repository, reading: given)
    var changes: [String: [DifferenceTold]] = [:]
    let told = try eachDifference(in: list, printedBy: words) {
      changes[$0.tree, default: []].append($0)
    }
    // git ends with 0 also where it says nothing of a tree that it cannot read. A line of which git cannot read the first id
    // it gives back as it was and ends with 0 too, which is taken for two trees that hold the same: that first tree is the
    // second of the line before, of which nothing is told then, and the very first is `emptyTree(in:)`'s to give
    if let notTold = trees.first(where: { !told.contains($0) }) {
      throw Refused(
        "which .gitattributes the commits hold is not known, as git diff-tree says nothing of the tree \(notTold) of one "
          + "of them: git fsck says what is wrong with it")
    }
    var held: [String: AttributesHeld] = [:]
    var now = AttributesHeld()
    for tree in trees {
      for change in changes[tree] ?? [] {
        now.files[change.path] = change.isARegularFile ? change.id : nil
        if change.isALink { now.links.insert(change.path) } else { now.links.remove(change.path) }
      }
      held[tree] = now
    }
    return held
  }
}

/// The id of each .gitattributes that the trees hold, once however many of them hold it.
func idsOfAttributes(heldBy trees: [String: AttributesHeld]) -> Set<String> {
  var ids: Set<String> = []
  for held in trees.values { ids.formUnion(held.files.values) }
  return ids
}

/// A file as git diff-tree tells it, as the second of two trees holds it.
struct DifferenceTold {
  let path: Data
  /// Of the file, 000000 where it is gone.
  let mode: String
  let id: String
  /// The second of the two trees that git was given on its standard input, else nothing.
  let tree: String

  var isARegularFile: Bool { mode.hasPrefix("100") }
  var isALink: Bool { mode == "120000" }
}

/// Gives `take` each file that git diff-tree, which `words` start, told in the file `list`. Answers the second tree of each
/// two that it told of, with files or with none, and also that of a line which git could not read and gave back as it was.
func eachDifference(
  in list: String, printedBy words: [String], _ take: (DifferenceTold) throws -> Void
) throws -> Set<String> {
  var trees: Set<String> = []
  var tree = ""
  // :mode mode id id status, of the file whose path is next
  var ofTheNext: [Substring]?
  var bytes = try BytesRead(file: list, printedBy: git(words))
  while let part = try bytes.part(endedBy: 0) {
    if let told = ofTheNext {
      try take(
        DifferenceTold(path: Data(part), mode: String(told[1]), id: String(told[3]), tree: tree))
      ofTheNext = nil
      continue
    }
    var rest = part[...]
    while let first = rest.first, first != UInt8(ascii: ":") {
      // the two trees, on a line
      let line = rest.prefix { $0 != UInt8(ascii: "\n") }
      tree = String(
        decoding: line.split(separator: UInt8(ascii: " ")).last ?? [], as: UTF8.self)
      trees.insert(tree)
      rest = rest[line.endIndex...].dropFirst()
    }
    if rest.isEmpty { continue }
    let told = String(decoding: rest, as: UTF8.self).split(separator: " ")
    guard told.count == 5 else { throw notReadOfAttributes(Array(rest), of: "diff-tree") }
    ofTheNext = told
  }
  guard ofTheNext == nil else { throw notReadOfAttributes([], of: "diff-tree") }
  return trees
}

func notReadOfAttributes(_ told: [UInt8], of command: String) -> Refused {
  Refused(
    "what the .gitattributes of the commits say of their files is not known, as git \(command) answered what OneGate does "
      + "not read, which is a fault of OneGate's: \(String(decoding: told, as: UTF8.self))")
}
