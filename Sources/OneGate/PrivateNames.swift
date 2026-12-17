import Foundation

/// A public repository names none of its owner's private ones: not in a file, a path or a commit's message. GitHub
/// gives the names at each run (`privateRepositories`, `owner/name` each), so no list of them is written anywhere;
/// what a push would publish (each commit origin lacks, with its message, and what is not yet committed) is read for
/// them, and a name that stands in origin's tree already, in a file or a path, is taken as a word of the repository's own (a common word
/// that names a repository too). Where they cannot be had, as on GitHub's machines or in a container, the check says
/// so and passes. A commit's message is read by a run made after the commit and before its push, as a stack's on its
/// tip; one committed after the run and pushed at once is read by no run.
package func refuseNamesOfPrivateRepositories(
  repository: String, say: (Line) -> Void,
  privateRepositories listed: () throws -> [String] = privateRepositoriesGitHubGives
) throws {
  let began = ContinuousClock.now
  func skipped(_ why: String) {
    say(.passed("gate: no private repository's name was looked for, as \(why)"))
  }
  let (name, names): (String, Set<String>)
  switch try namesSought(repository: repository, privateRepositories: listed) {
  case .notNeeded(let why), .notKnown(let why): return skipped(why)
  case .sought(let own, let sought): (name, names) = (own, sought)
  }
  guard let (found, ordinary) = try privateNamesUnpublished(repository: repository, names: names)
  else {
    return skipped("origin's branch is not fetched, so what a push would publish is not known")
  }
  guard found.isEmpty else {
    throw Refused("\(found.joined(separator: "\n"))\n\(namedPrivately(name))")
  }
  say(
    .passed(
      "gate: what a push would publish names none of the \(names.count) private repositories GitHub gave"
        + butFor(ordinary) + " (\(seconds(since: began))s)"))
}

/// The program `onegate-private-names --message <commit>`, run inside a checkout: the commit's message read as `gate
/// test` reads one, for a hook that runs right after the commit. It is installed on each machine apart from any
/// repository's pin, as it needs git and gh alone, so a repository with no Gate/ is read too. It ends with 0 where no
/// name is found or none need be looked for (origin is no public repository on GitHub), saying which;
/// `privateNameFound` naming each name found; `notJudged` where GitHub gives no list or origin's branch is not
/// fetched, saying why; 1 for any other refusal (other words, no such commit, no checkout); and 128 and the signal's
/// number where a signal ended it, which its last line tells. Each ending is one line, with how long it took.
package func privateNamesMain(
  _ words: [String], in folder: String = ".", say: (Line) -> Void,
  privateRepositories listed: () throws -> [String] = privateRepositoriesGitHubGives
) -> Int32 {
  let began = ContinuousClock.now
  // a signal ends it with 128 and the signal's number, whatever the work answered, as a gate's command does: a git
  // or a gh it ended would otherwise read as no origin on GitHub, a pass, or as no list, not judged
  return saidWhenSignalled(say: say) {
    do {
      guard words.count == 2, words[0] == "--message" else {
        throw Refused(
          "onegate-private-names takes --message <commit>, and was given \(words) (\(seconds(since: began))s)"
        )
      }
      let (end, root) = try attempt(git(["rev-parse", "--show-toplevel"]), in: folder)
      guard end == .exited(0) else {
        throw Refused(
          "no git repository holds \(folder): run onegate-private-names inside the checkout of the commit's "
            + "repository (git rev-parse ended with \(end): \(root)) (\(seconds(since: began))s)")
      }
      try refusePrivateNamesInTheMessage(
        of: words[1], repository: root, say: say, privateRepositories: listed)
      return 0
    } catch {
      if let status = interruptedStatus { return status }
      say(.failed("onegate-private-names: \(error)"))
      return error is NotJudged ? notJudged : error is PrivateNameFound ? privateNameFound : 1
    }
  }
}

/// One commit's message read for the names, as `privateNamesMain` says.
package func refusePrivateNamesInTheMessage(
  of commit: String, repository: String, say: (Line) -> Void,
  privateRepositories listed: () throws -> [String] = privateRepositoriesGitHubGives
) throws {
  let began = ContinuousClock.now
  func took() -> String { " (\(seconds(since: began))s)" }
  let (end, _) = try attempt(
    git(["rev-parse", "--verify", "--quiet", "\(commit)^{commit}"]), in: repository)
  guard end == .exited(0) else {
    throw Refused("--message takes a commit, and \(commit) names none here" + took())
  }
  let short = try answer(git(["rev-parse", "--short", "\(commit)^{commit}"]), in: repository)
  let message = try answer(git(["log", "-1", "--format=%B", "\(commit)^{commit}"]), in: repository)
  let (name, names): (String, Set<String>)
  switch try namesSought(repository: repository, privateRepositories: listed) {
  case .notNeeded(let why):
    return say(
      .passed(
        "onegate-private-names: no private repository's name was looked for in commit \(short)'s message, as "
          + "\(why)"
          + took())
    )
  case .notKnown(let why):
    throw NotJudged(
      description:
        "no private repository's name was looked for in commit \(short)'s message, as \(why)"
        + took())
  case .sought(let own, let sought): (name, names) = (own, sought)
  }
  guard let published = try publishedBranch(of: repository) else {
    throw NotJudged(
      description:
        "no private repository's name was looked for in commit \(short)'s message, as origin's branch "
        + "is not fetched, so the words its tree holds are not known" + took())
  }
  let ordinary = try wordsStanding(in: published, among: names, repository: repository)
  let found = privateNamesIn(message, among: names.subtracting(ordinary))
  guard found.isEmpty else {
    throw PrivateNameFound(
      description: found.map { "commit \(short)'s message: \($0)" }.joined(separator: "\n") + "\n"
        + namedPrivately(name) + took())
  }
  say(
    .passed(
      "onegate-private-names: commit \(short)'s message names none of the \(names.count) private repositories GitHub gave"
        + butFor(ordinary.sorted()) + took()))
}

/// `onegate-private-names`' exit status when the message names a private repository, apart from 1, any other refusal
/// (a word that names no commit), so its caller reads no words: sysexits' EX_DATAERR.
let privateNameFound: Int32 = 65

struct PrivateNameFound: Error, CustomStringConvertible {
  let description: String
}

/// A common word GitHub may give as a repository's name, never looked for: everyone calls the repository of their
/// settings so, and the word tells nothing of whose it is.
let commonWordNeverLookedFor = "dotfiles"

/// What is looked for in a repository: nothing where it need not be or cannot be, each saying why, else the names of
/// the owner's private repositories but the common word, with the repository's own `owner/name`.
private enum NamesSought {
  case notNeeded(String)
  case notKnown(String)
  case sought(repository: String, names: Set<String>)
}

/// Throws where a signal ended what it asked: that is no answer that origin is elsewhere, which would pass.
private func namesSought(repository: String, privateRepositories listed: () throws -> [String])
  throws -> NamesSought
{
  let url: String?
  do {
    url = try answer(git(["remote", "get-url", "origin"]), in: repository)
  } catch {
    try refuseIfInterrupted()
    url = nil
  }
  guard let url, let name = gitHubName(ofOrigin: url) else {
    return .notNeeded("origin is no repository on GitHub")
  }
  let privateRepositories: [String]
  do {
    privateRepositories = try listed()
  } catch {
    try refuseIfInterrupted()
    return .notKnown("GitHub did not give them: \(error)")
  }
  if privateRepositories.contains(where: { $0.lowercased() == name.lowercased() }) {
    return .notNeeded("\(name) is private itself")
  }
  let names = Set(privateRepositories.compactMap { $0.split(separator: "/").last?.lowercased() })
  return .sought(
    repository: name, names: names.subtracting([commonWordNeverLookedFor]))
}

private func namedPrivately(_ repository: String) -> String {
  "each place above names a private repository of the owner's, which \(repository), a public one, must not: say "
    + "what it is in general words (an app, a user's report, a server); a message is reworded before the push, by "
    + "git commit --amend for HEAD's and git rebase's reword for an older one's"
}

private func butFor(_ ordinary: [String]) -> String {
  ordinary.isEmpty
    ? ""
    : ", but for \(ordinary.joined(separator: " ")), taken as words of the repository's own as origin's tree "
      + "holds them: one that names the private repository there is mended in the tree"
}

/// The `owner/name` of each private repository the user gh is logged in as can see, of every owner; a network that
/// stalls ends it in seconds, as each gate test asks it.
package func privateRepositoriesGitHubGives() throws -> [String] {
  guard (try? programOnPath("gh")) != nil else {
    throw Refused("this machine has no gh, which asks GitHub for them")
  }
  return try answer(
    [
      "gh", "api", "--paginate", "user/repos?visibility=private&per_page=100", "--jq",
      ".[].full_name",
    ],
    stoppingAfter: 30
  ).split(separator: "\n").map(String.init)
}

/// Where each of `names` stands in what a push to origin would publish, as `<place>: <name>`: each commit origin
/// lacks, its message, the paths of the files it adds and the lines it adds, then what is not yet committed. Nil where origin has no branch
/// of HEAD's history fetched. `ordinary` are those of `names` that origin's tree holds, which are not looked for.
func privateNamesUnpublished(repository: String, names: Set<String>) throws -> (
  found: [String], ordinary: [String]
)? {
  guard let published = try publishedBranch(of: repository),
    let commits = try unpublishedCommits(repository: repository)
  else { return nil }
  let ordinary = try wordsStanding(in: published, among: names, repository: repository)
  let sought = names.subtracting(ordinary)
  func found(_ text: String, at place: String) -> [String] {
    privateNamesIn(text, among: sought).map { "\(place): \($0)" }
  }
  var places: [String] = []
  for commit in commits {
    let short = try answer(git(["rev-parse", "--short", commit]), in: repository)
    let message = try answer(git(["log", "-1", "--format=%B", commit]), in: repository)
    places += found(message, at: "commit \(short)'s message")
    let paths = try answer(
      git(["show", "--format="] + addedPathsWords + mergeWords + [commit]), in: repository)
    for path in paths.split(separator: "\0").map(String.init) {
      places += found(path, at: "commit \(short), \(path), its path")
    }
    let patch = try answer(
      git(["show", "--format="] + patchWords + mergeWords + [commit]), in: repository)
    places += try added(in: patch).flatMap { line in
      found(line.text, at: "commit \(short), \(line.file):\(line.at)")
    }
  }
  let uncommittedPaths = try answer(
    git(["diff"] + addedPathsWords + ["HEAD"]), in: repository)
  for path in uncommittedPaths.split(separator: "\0").map(String.init) {
    places += found(path, at: "\(path), not committed, its path")
  }
  let uncommitted = try answer(
    git(["diff"] + patchWords + ["HEAD"]), in: repository)
  places += try added(in: uncommitted).flatMap { line in
    found(line.text, at: "\(line.file):\(line.at), not committed")
  }
  let untracked = try untrackedPublished(in: repository)
  for path in untracked.paths {
    places += found(path, at: "\(path), not committed, its path")
  }
  places += untracked.lines.flatMap { line in
    found(line.text, at: "\(line.file):\(line.at), not committed")
  }
  return (places, ordinary.sorted())
}

/// What a push would publish of the files git does not track yet: each one's path, and the lines a patch gives of
/// them, as `added(in:)` reads a commit's. git itself shows them, as new files of a scratch
/// index of their own (`git add --intent-to-add`), so each is text or binary by `gitJudgesWhatIsText`, read through
/// its attributes (working-tree-encoding) as git would commit it, and found by its path's bytes, which may be no UTF-8.
/// A folder git lists with a / at its end is a repository of its own, whose path alone is read: git adds none that
/// has no commit. A file removed between git's listing and its adding (an editor's swap file) ends the check with
/// git's error naming it, and the check is run again.
private func untrackedPublished(in repository: String) throws -> (
  paths: [String], lines: [(file: String, at: Int, text: String)]
) {
  try inFolder { scratch in
    let (listed, index) = ("\(scratch)/listed", "\(scratch)/index")
    let end = try Running(
      git(["ls-files", "-z", "--others", "--exclude-standard"]), in: repository,
      output: listed, errors: "\(scratch)/errors"
    ).wait()
    guard end == .exited(0) else {
      throw Refused(
        "\(try trimmedText(ofFile: "\(scratch)/errors"))\ngit ls-files --others ended with \(end)")
    }
    let paths = try Data(contentsOf: URL(fileURLWithPath: listed)).split(separator: 0)
    let named = paths.map { String(decoding: $0, as: UTF8.self) }
    let files = paths.filter { $0.last != UInt8(ascii: "/") }
    guard !files.isEmpty else { return (named, []) }
    let pathspecs = "\(scratch)/pathspecs"
    try Data(files.joined(separator: [0])).write(to: URL(fileURLWithPath: pathspecs))
    // each path is the file's name, never a pattern (*.md, :x)
    _ = try answer(
      git(
        [
          "--literal-pathspecs", "add", "--intent-to-add", "--pathspec-from-file=\(pathspecs)",
          "--pathspec-file-nul",
        ], index: index), in: repository)
    return (named, try added(in: answer(git(["diff"] + patchWords, index: index), in: repository)))
  }
}

/// Where onegate-background fetches origin's main in a clone, leaving origin/main to the agents to move: what it holds
/// is origin's though origin/main lags.
package let backgroundsMain = "refs/onegate/background"

/// The commits a push would publish, the oldest first: each of HEAD's that no branch of origin holds, as origin/… or
/// `backgroundsMain` has it. Nil where origin has no branch fetched, as then every commit would be taken for one.
func unpublishedCommits(repository: String) throws -> [String]? {
  guard try publishedBranch(of: repository) != nil else { return nil }
  let (fetched, _) = try attempt(
    git(["rev-parse", "--verify", "--quiet", backgroundsMain]), in: repository)
  return try answer(
    git(
      ["rev-list", "--reverse", "HEAD", "--not", "--remotes=origin"]
        + (fetched == .exited(0) ? [backgroundsMain] : [])),
    in: repository
  ).split(separator: "\n").map(String.init)
}

/// origin's branch that the push goes to: its HEAD's, else main.
private func publishedBranch(of repository: String) throws -> String? {
  for ref in ["refs/remotes/origin/HEAD", "refs/remotes/origin/main"] {
    let (end, _) = try attempt(git(["rev-parse", "--verify", "--quiet", ref]), in: repository)
    if end == .exited(0) { return ref }
  }
  return nil
}

/// Those of `names` that stand as words in the tree of `ref`, in a file or a path.
private func wordsStanding(in ref: String, among names: Set<String>, repository: String) throws
  -> Set<String>
{
  guard !names.isEmpty else { return [] }
  // one alternation, not a pattern a name: git grep -i -F with 46 patterns took 39 s over a tree an alternation reads
  // in under half of one. Without -w, as -w with an alternation tries the longest name at a place alone (kite.js at
  // kite.json) and leaves the line; the lines hold every place a name may stand, and privateNamesIn reads the word
  let alternation = names.sorted().map { name in
    name.map { "\\.[]()*+?{}|^$".contains($0) ? "\\\($0)" : "\($0)" }.joined()
  }.joined(separator: "|")
  let (end, lines) = try attempt(
    git(["grep", "-I", "-h", "-i", "-E", "-e", "(\(alternation))", ref]), in: repository)
  let paths = try answer(git(["ls-tree", "-r", "-z", "--name-only", ref]), in: repository)
    .replacingOccurrences(of: "\0", with: "\n")
  // git grep ends with 1 where nothing matches
  return Set(privateNamesIn(paths, among: names))
    .union(end == .exited(0) ? privateNamesIn(lines, among: names) : [])
}

/// A patch as git prints it whatever the user's settings: a renamed file's lines as added, each path after a/ and b/,
/// a file's lines as git commits them, and none of a binary file's, by `gitJudgesWhatIsText`.
private let patchWords =
  [
    "--no-color", "--no-ext-diff", "--no-renames", "--src-prefix=a/", "--dst-prefix=b/",
    "--unified=0",
  ] + gitJudgesWhatIsText

/// gitJudgesWhatIsText: a file is text or binary as git diff judges it, in each state alike (committed, staged,
/// untracked): binary where `.gitattributes` says so (`binary`, `-diff`) or, with no attribute, where its first 8000
/// bytes hold a zero; text where they hold none or `.gitattributes` says `diff`. A text file's added lines are read; a
/// binary file's are not, as a chance word in compressed bytes would be refused with no fix to give, but its path is
/// read all the same. A file is judged by git itself, in its patch ("Binary files … differ" and no line), and so are
/// the words origin's tree holds (`git grep -I`), so a binary file origin holds and a change edits is read on neither
/// side. The words keep git's judgment whatever the user's settings: no textconv driver shows a binary file as text;
/// and no `--text` is ever given.
private let gitJudgesWhatIsText = ["--no-textconv"]

/// The paths of the files a commit or a diff adds, each ended by a zero and never quoted: a renamed file as one added,
/// and a file of no line (empty, or not text), which a patch gives no `+++` header, as any other.
private let addedPathsWords = ["--no-renames", "--diff-filter=A", "--name-only", "-z"]

/// A commit shown as what it adds to every parent, whatever the user's `log.diffMerges`: a merge as git's combined diff,
/// which gives a file only where it is new to every parent and a line with a column a parent, so a line or a file of
/// one parent's is read in that parent's own commit, or not at all where origin holds it. Never given to `git diff`,
/// where it turns a path a merge left in conflict into a combined diff of its stages.
private let mergeWords = ["--diff-merges=dense-combined"]

/// Whether a character is of a word as a name is read: a letter or a digit of any script, `_` or `-`.
func isOfAWord(_ character: Character) -> Bool {
  character.isLetter || character.isNumber || character == "_" || character == "-"
}

/// The lines a patch adds, each with its file and line. The patch is read as bytes, split at each LF: a line of a CRLF
/// file keeps its CR, which is of no word, and one that begins with a mark that joins the character before it still
/// begins with `+`. A file's header (`--- a/…`, `+++ b/…`) comes only between its `diff` line and its first `@@` line,
/// so an added line that begins with `++` (`+++…`) is read as a line. A path git quotes (a letter outside ASCII, a
/// quote, a tab) is read back as git has it. A binary file gives no line (`gitJudgesWhatIsText`).
///
/// A merge's combined diff marks each line with a column a parent, after a hunk header of one `@` more than the
/// parents (`@@@ -<old>,<count> -<old>,<count> +<new>,<count> @@@`): a line is added where every column is `+`, and is
/// the result's (counted for the next line's number) where no column is `-`; a line with `+` in some columns alone is
/// one of a parent's, read in that parent's own commit. A plain patch is the same with one column.
func added(in patch: String) throws -> [(file: String, at: Int, text: String)] {
  let (plus, space) = (UInt8(ascii: "+"), UInt8(ascii: " "))
  var file = ""
  var inHunk = false
  // one a parent: a combined diff's hunk header has one @ more than its parents
  var columns = 1
  var line = 0
  var lines: [(file: String, at: Int, text: String)] = []
  for bytes in patch.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false) {
    if bytes.starts(with: "diff ".utf8) {
      (file, inHunk) = ("", false)
    } else if !inHunk, bytes.starts(with: "+++ ".utf8) {
      // git ends the line with a tab when the path holds a space
      var path = String(decoding: bytes.dropFirst("+++ ".utf8.count), as: UTF8.self)
      if path.hasSuffix("\t") { path.removeLast() }
      path = unquoted(path)
      file = path.hasPrefix("b/") ? String(path.dropFirst(2)) : ""
    } else if bytes.starts(with: "@@".utf8),
      let ats = bytes.firstIndex(where: { $0 != UInt8(ascii: "@") }), bytes[ats] == space
    {
      // @@ -<old>,<count> +<new>,<count> @@, with a -<old>,<count> a parent
      let header = String(decoding: bytes, as: UTF8.self)
      guard
        let start = header.split(separator: " ").dropFirst().first(where: { $0.hasPrefix("+") })?
          .dropFirst().split(separator: ",").first.flatMap({ Int($0) })
      else {
        throw Refused(
          "the private-name check read a hunk header with no +<line>,<count> it could read in \(file): "
            + "\(header); this is a fault of OneGate's, as git writes one in each "
            + "header: report it to OneGate with this line")
      }
      (inHunk, columns, line) = (true, bytes.distance(from: bytes.startIndex, to: ats) - 1, start)
    } else if inHunk {
      let marks = bytes.prefix(columns)
      // a line of a parent's that the result lacks (a - in a column), or git's "\ No newline at end of file"
      guard marks.count == columns, marks.allSatisfy({ $0 == plus || $0 == space }) else {
        continue
      }
      if marks.allSatisfy({ $0 == plus }) {
        lines.append((file, line, String(decoding: bytes.dropFirst(columns), as: UTF8.self)))
      }
      line += 1
    }
  }
  return lines
}

/// A path as git quotes it, in C's way with each byte outside ASCII as three octal digits, read back to its text.
private func unquoted(_ path: String) -> String {
  guard path.count >= 2, path.hasPrefix("\""), path.hasSuffix("\"") else { return path }
  var bytes: [UInt8] = []
  var rest = Substring(path.dropFirst().dropLast()).utf8[...]
  let escapes: [UInt8: UInt8] = [
    UInt8(ascii: "n"): 10, UInt8(ascii: "t"): 9, UInt8(ascii: "\""): 34, UInt8(ascii: "\\"): 92,
    UInt8(ascii: "a"): 7, UInt8(ascii: "b"): 8, UInt8(ascii: "f"): 12, UInt8(ascii: "r"): 13,
    UInt8(ascii: "v"): 11,
  ]
  while let byte = rest.popFirst() {
    guard byte == UInt8(ascii: "\\"), let next = rest.first else {
      bytes.append(byte)
      continue
    }
    let octal = rest.prefix(3)
    if octal.count == 3, octal.allSatisfy({ (48...55).contains($0) }) {
      bytes.append(octal.reduce(0) { $0 * 8 + ($1 - 48) })
      rest = rest.dropFirst(3)
    } else {
      bytes.append(escapes[next] ?? next)
      rest = rest.dropFirst()
    }
  }
  return String(decoding: bytes, as: UTF8.self)
}

/// Each of `names` that `text` holds as a word of its own, in any case, once, in the order they first stand: a word
/// runs over letters, digits, `_` and `-`, so a name inside a longer word or a longer hyphened name is not it.
func privateNamesIn(_ text: String, among names: Set<String>) -> [String] {
  var found: [String] = []
  let words = text.lowercased().split { !isOfAWord($0) }
  for word in words {
    let name = word.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    if names.contains(name), !found.contains(name) { found.append(name) }
  }
  return found
}

/// `owner/name` of a GitHub origin, by ssh or https; nil for any other host.
func gitHubName(ofOrigin url: String) -> String? {
  let path = url.wholeMatch(
    of: /(?:git@github\.com:|(?:https|ssh):\/\/(?:git@)?github\.com\/)(.+?)(?:\.git)?\/?/)
  return path.map { String($0.1) }
}
