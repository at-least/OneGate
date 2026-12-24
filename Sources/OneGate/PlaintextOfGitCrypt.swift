import Foundation

/// What each file that git-crypt encrypted begins with.
private let headerOfGitCrypt = Data("\0GITCRYPT\0".utf8)

/// The files that the commits give to git-crypt, with each that a commit publishes in plaintext though its own
/// .gitattributes gives it to git-crypt, as one committed where git-crypt was not unlocked, or where its filter was not
/// set, by which git takes the file as it is: by its path, with nothing of what it holds. Of a commit those it changes are
/// asked for, and where it changes a .gitattributes all that it holds; of a merge, those a parent does not publish so
/// already.
///
/// The attributes are those of the commit, not the checkout's nor those this clone or this machine adds, which would hide
/// a file from the look (`-filter`). A .gitattributes that is encrypted itself is one git reads nothing in where git-crypt
/// is locked, so each file in plaintext beneath it is told; a .gitattributes in plaintext is as git-crypt asks for it. An
/// empty file holds nothing, and some versions of git-crypt leave it empty.
///
/// A repository of which no commit asked for names git-crypt in a .gitattributes costs three programs, however many the
/// commits are, and one that does some four more for each commit.
func filesOfGitCrypt(committedBy commits: [String], repository: String) throws -> FilesOfGitCrypt {
  var found = FilesOfGitCrypt()
  // a first push publishes a whole history, of which so many commits are held at a time
  for start in stride(from: 0, to: commits.count, by: 500) {
    let some = Array(commits[start..<min(start + 500, commits.count)])
    try inFolder { scratch in
      try LookForPlaintext(repository: repository, scratch: scratch).look(at: some, &found)
    }
  }
  return found
}

struct FilesOfGitCrypt {
  /// Each that is in plaintext, by its commit and its path.
  var inPlaintext: [String] = []
  /// How many were asked for, one that several commits hold as often.
  var asked = 0

  /// Said behind what was read where none is in plaintext, and nothing where none was asked for.
  var said: String {
    asked == 0
      ? "" : " (its \(asked) file\(asked == 1 ? "" : "s") of git-crypt's encrypted or empty)"
  }
}

/// What is told of those in plaintext, each place on a line of its own.
func refusal(ofPlaintextAt places: [String]) -> String {
  places.joined(separator: "\n")
    + "\neach file above is one that the commit gives to git-crypt and holds in plaintext, as it was committed where "
    + "git-crypt was not unlocked or its filter was not set: take it out of each commit that is not pushed yet, by git "
    + "commit --amend for HEAD and git rebase's edit for an older one, each after git-crypt unlock and git-crypt status "
    + "-f, which stages the encrypted version of what was committed in plaintext; a later commit that encrypts it "
    + "publishes the earlier still. Where one was pushed before, the secret in it is revoked with whoever gave it, as "
    + "taking it out of the history does not undo that it was read"
}

private struct LookForPlaintext {
  let repository: String
  let scratch: String
  /// A git folder of no attributes of its own whose objects are the repository's.
  private let bare: String

  init(repository: String, scratch: String) throws {
    (self.repository, self.scratch) = (repository, scratch)
    bare = "\(scratch)/bare"
  }

  /// A file as a tree holds it.
  private struct File {
    let path: Data
    let id: String

    var name: String { String(decoding: path, as: UTF8.self) }
    var isOfAttributes: Bool {
      path.split(separator: UInt8(ascii: "/")).last == Data(".gitattributes".utf8)
    }
  }

  /// What the .gitattributes of a tree say of git-crypt.
  private struct Attributes {
    var nameGitCrypt = false
    /// The folders whose .gitattributes is encrypted, each with a / at its end, and the root as nothing.
    var foldersOfEncrypted: [Data] = []

    var sayNothing: Bool { !nameGitCrypt && foldersOfEncrypted.isEmpty }
  }

  func look(at commits: [String], _ found: inout FilesOfGitCrypt) throws {
    let attributes = try attributes(of: commits)
    for (commit, itsOwn) in zip(commits, attributes) where !itsOwn.sayNothing {
      try refuseIfInterrupted()
      let (inPlaintext, asked) = try inPlaintext(among: filesToAsk(of: commit), of: commit, itsOwn)
      found.asked += asked
      if inPlaintext.isEmpty { continue }
      let publishedByAParent = try publishedSo(inPlaintext, byAParentOfTheMerge: commit)
      let short = try answer(git(["rev-parse", "--short", commit]), in: repository)
      found.inPlaintext += inPlaintext.filter { !publishedByAParent.contains($0.path) }
        .map { "commit \(short), \($0.name): in plaintext" }
    }
  }

  /// The regular files that the commit has otherwise than a parent, or where a .gitattributes is among them all it holds:
  /// git gives no link and no repository to a filter. Each is answered once, as git tells one that a merge has otherwise
  /// than several of its parents once for each of them.
  private func filesToAsk(of commit: String) throws -> [File] {
    var changed: [File] = []
    var told: Set<Data> = []
    let words = ["diff-tree", "-m", "-r", "--root", "-z", "--no-commit-id", "--no-renames", commit]
    for (file, mode, _) in try differences(printedBy: words).files {
      if file.isOfAttributes { return try filesHeld(by: commit) }
      if mode.hasPrefix("100"), told.insert(file.path).inserted { changed.append(file) }
    }
    return changed
  }

  private func filesHeld(by commit: String, at paths: [Data] = []) throws -> [File] {
    let named = paths.map { String(decoding: $0, as: UTF8.self) }
    let words = ["--literal-pathspecs", "ls-tree", "-r", "-z", commit, "--"] + named
    return try printed(by: words).split(separator: 0).compactMap { entry in
      guard let tab = entry.firstIndex(of: UInt8(ascii: "\t")) else {
        throw notRead(entry, of: "ls-tree")
      }
      // mode, type, id
      let words = String(decoding: entry[..<tab], as: UTF8.self).split(separator: " ")
      guard words.count == 3 else { throw notRead(entry, of: "ls-tree") }
      return words[0].hasPrefix("100")
        ? File(path: Data(entry[(tab + 1)...]), id: String(words[2])) : nil
    }
  }

  /// Those of `files` that `commit`'s attributes give to git-crypt, or that an encrypted .gitattributes may give to it, and
  /// that are neither encrypted nor empty, and how many were asked for.
  private func inPlaintext(among files: [File], of commit: String, _ attributes: Attributes) throws
    -> (
      files: [File], asked: Int
    )
  {
    var given = attributes.nameGitCrypt ? try pathsGivenToGitCrypt(among: files, by: commit) : []
    for folder in attributes.foldersOfEncrypted {
      given.formUnion(files.map(\.path).filter { $0.starts(with: folder) })
    }
    let asked = files.filter { !$0.isOfAttributes && given.contains($0.path) }
    let beginnings = try beginnings(of: Set(asked.map(\.id)), bytes: headerOfGitCrypt.count)
    return (
      asked.filter { beginnings[$0.id] != Data() && beginnings[$0.id] != headerOfGitCrypt },
      asked.count
    )
  }

  /// The paths of `files` that a parent of the merge holds with the same bytes in plaintext, given to git-crypt there too:
  /// that is told of the parent's own commit, or origin has it. None for a commit that is no merge.
  private func publishedSo(_ files: [File], byAParentOfTheMerge commit: String) throws -> Set<Data>
  {
    let parents = try answer(git(["rev-parse", "\(commit)^@"]), in: repository).split(
      separator: "\n"
    ).map(String.init)
    if parents.count < 2 { return [] }
    var published: Set<Data> = []
    for (parent, itsOwn) in zip(parents, try attributes(of: parents)) where !itsOwn.sayNothing {
      // by paths among the words of a command, so many at a time
      for start in stride(from: 0, to: files.count, by: 500) {
        let some = files[start..<min(start + 500, files.count)]
        let ids = Dictionary(some.map { ($0.path, $0.id) }) { $1 }
        let same = try filesHeld(by: parent, at: some.map(\.path)).filter { ids[$0.path] == $0.id }
        published.formUnion(try inPlaintext(among: same, of: parent, itsOwn).files.map(\.path))
      }
    }
    return published
  }

  /// What each commit's .gitattributes say of git-crypt, all of them read by three programs.
  private func attributes(of commits: [String]) throws -> [Attributes] {
    let trees = try printed(
      by: ["cat-file", "--batch-check=%(objectname)"],
      reading: Data(commits.map { "\($0)^{tree}\n" }.joined().utf8)
    ).split(separator: UInt8(ascii: "\n")).map { String(decoding: $0, as: UTF8.self) }
    guard trees.count == commits.count, trees.allSatisfy({ $0.allSatisfy(\.isHexDigit) }) else {
      throw Refused(
        "whether a file that is given to git-crypt is committed in plaintext is not known, as git cat-file gives no tree of "
          + "one of the commits: \(trees.first { !$0.allSatisfy(\.isHexDigit) } ?? "fewer trees than commits")"
      )
    }
    // by the tree against the one of no file, as git diff-tree takes a pattern of paths and git ls-tree none
    let noFile = try emptyTree(in: repository)
    let (found, told) = try differences(
      printedBy: [
        "diff-tree", "--stdin", "-r", "-z", "--no-renames", "--", ":(glob)**/.gitattributes",
      ],
      reading: Data(Set(trees).map { "\(noFile) \($0)\n" }.joined().utf8))
    // git ends with 0 also where it says nothing of a tree that it cannot read
    if let notTold = trees.first(where: { !told.contains($0) }) {
      throw Refused(
        "whether a file that is given to git-crypt is committed in plaintext is not known, as git diff-tree says nothing of "
          + "the tree \(notTold) of one of the commits: git fsck says what is wrong with it")
    }
    // git reads none through a link
    let files = found.filter { $0.mode.hasPrefix("100") }
    // one of more bytes is taken as one that names git-crypt
    let most = 1024 * 1024
    let texts = try beginnings(of: Set(files.map(\.file.id)), bytes: most)
    var said: [String: Attributes] = [:]
    for (file, _, tree) in files {
      let text = texts[file.id] ?? Data()
      if text.starts(with: headerOfGitCrypt) {
        said[tree, default: Attributes()].foldersOfEncrypted.append(
          file.path.dropLast(".gitattributes".utf8.count))
      } else if text.count == most || text.range(of: Data("git-crypt".utf8)) != nil {
        said[tree, default: Attributes()].nameGitCrypt = true
      }
    }
    return trees.map { said[$0] ?? Attributes() }
  }

  private func pathsGivenToGitCrypt(among files: [File], by commit: String) throws -> Set<Data> {
    if files.isEmpty { return [] }
    if !FileManager.default.fileExists(atPath: bare) {
      let objects = try answer(
        git(["rev-parse", "--path-format=absolute", "--git-path", "objects"]), in: repository)
      let ids = try answer(git(["rev-parse", "--show-object-format"]), in: repository)
        .trimmingCharacters(in: .newlines)
      _ = try answer(
        git(["init", "--quiet", "--bare", "--template=", "--object-format=\(ids)", bare]),
        in: repository)
      try FileManager.default.createDirectory(
        atPath: "\(bare)/objects/info", withIntermediateDirectories: true)
      try Data("\(objects)\n".utf8).write(
        to: URL(fileURLWithPath: "\(bare)/objects/info/alternates"))
    }
    let said: Data
    do {
      said = try printed(
        by: [
          "--git-dir=\(bare)", "-c", "core.attributesFile=/dev/null", "check-attr",
          "--source=\(commit)", "--stdin", "-z",
          "filter",
        ], reading: Data(files.map(\.path).joined(separator: [0])),
        environment: .ofThisProcess(adding: ["GIT_ATTR_NOSYSTEM": "1"]))
    } catch let refused as Refused where refused.end == .exited(129) {
      throw Refused(
        "whether a file that is given to git-crypt is committed in plaintext is not known, as git check-attr --source is "
          + "of git 2.40 or later, and \(try answer(git(["--version"]), in: repository)) answered: install git 2.40 or later "
          + "here", end: refused.end)
    }
    // path, attribute, value, each ended by a NUL
    let words = said.split(separator: 0, omittingEmptySubsequences: false)
    guard words.count == 3 * files.count + 1 else {
      throw notRead(words.first ?? Data(), of: "check-attr")
    }
    var given: Set<Data> = []
    for at in stride(from: 0, to: words.count - 1, by: 3)
    where isAFilterOfGitCrypt(String(decoding: words[at + 2], as: UTF8.self)) {
      given.insert(Data(words[at]))
    }
    return given
  }

  /// The first bytes of each blob, by its id: they are printed to a file, of which those bytes alone are read.
  private func beginnings(of ids: Set<String>, bytes most: Int) throws -> [String: Data] {
    if ids.isEmpty { return [:] }
    let path = "\(scratch)/blobs"
    try print(
      ["cat-file", "--batch", "--buffer"], reading: Data(ids.map { "\($0)\n" }.joined().utf8),
      to: path)
    let blobs = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
    defer { try? blobs.close() }
    var beginnings: [String: Data] = [:]
    var at: UInt64 = 0
    while true {
      try blobs.seek(toOffset: at)
      // id, type and size
      let line = (try blobs.read(upToCount: 200) ?? Data()).prefix { $0 != UInt8(ascii: "\n") }
      if line.isEmpty { break }
      let words = String(decoding: line, as: UTF8.self).split(separator: " ")
      guard words.count == 3, let size = UInt64(words[2]) else {
        throw Refused(
          "whether a file that is given to git-crypt is committed in plaintext is not known, as git cannot read it: git "
            + "cat-file answered \(String(decoding: line, as: UTF8.self))")
      }
      at += UInt64(line.count) + 1
      try blobs.seek(toOffset: at)
      beginnings[String(words[0])] =
        size == 0 ? Data() : try blobs.read(upToCount: min(most, Int(size))) ?? Data()
      at += size + 1
    }
    guard beginnings.count == ids.count else { throw notRead(Data(), of: "cat-file") }
    return beginnings
  }

  /// The files that git diff-tree tells, each with its mode, or 000000 where it is gone, and the second of the two trees it
  /// was given on its standard input; and each such tree that it told of, with files or with none.
  private func differences(printedBy words: [String], reading input: Data? = nil) throws -> (
    files: [(file: File, mode: String, tree: String)], trees: Set<String>
  ) {
    var found: [(file: File, mode: String, tree: String)] = []
    var trees: Set<String> = []
    var tree = ""
    var rest = try printed(by: words, reading: input)[...]
    while let first = rest.first {
      if first != UInt8(ascii: ":") {
        // the two trees, on a line
        let line = rest.prefix { $0 != UInt8(ascii: "\n") }
        tree = String(
          decoding: line.split(separator: UInt8(ascii: " ")).last ?? Data(), as: UTF8.self)
        trees.insert(tree)
        rest = rest[line.endIndex...].dropFirst()
        continue
      }
      // :mode mode id id status, then the path
      let told = rest.prefix { $0 != 0 }
      let path = rest[told.endIndex...].dropFirst().prefix { $0 != 0 }
      let words = String(decoding: told, as: UTF8.self).split(separator: " ")
      guard words.count == 5, !path.isEmpty else { throw notRead(told, of: "diff-tree") }
      found.append((File(path: Data(path), id: String(words[3])), String(words[1]), tree))
      rest = rest[path.endIndex...].dropFirst()
    }
    return (found, trees)
  }

  private func printed(
    by words: [String], reading input: Data? = nil,
    environment: ProgramEnvironment = .ofThisProcess()
  ) throws -> Data {
    let path = "\(scratch)/printed"
    try print(words, reading: input, to: path, environment: environment)
    return try Data(contentsOf: URL(fileURLWithPath: path))
  }

  private func print(
    _ words: [String], reading input: Data?, to path: String,
    environment: ProgramEnvironment = .ofThisProcess()
  ) throws {
    let given = "\(scratch)/input"
    if let input { try input.write(to: URL(fileURLWithPath: given)) }
    try write(
      whatIsPrintedBy: git(words), to: path, in: repository, environment: environment,
      reading: input == nil ? "/dev/null" : given)
  }

  private func notRead(_ told: Data, of command: String) -> Refused {
    Refused(
      "whether a file that is given to git-crypt is committed in plaintext is not known, as git \(command) answered what "
        + "OneGate does not read, which is a fault of OneGate's: \(String(decoding: told, as: UTF8.self))"
    )
  }
}
