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
  guard let published = try publishedBranch(of: repository) else { return nil }
  let ordinary = try wordsStanding(in: published, among: names, repository: repository)
  let sought = names.subtracting(ordinary)
  func found(_ text: String, at place: String) -> [String] {
    privateNamesIn(text, among: sought).map { "\(place): \($0)" }
  }
  let commits = try answer(
    git(["rev-list", "--reverse", "HEAD", "--not", "--remotes=origin"]), in: repository
  ).split(separator: "\n").map(String.init)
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
  let untracked = try answer(
    git(["ls-files", "-z", "--others", "--exclude-standard"]), in: repository
  ).split(separator: "\0").map(String.init)
  for path in untracked {
    places += found(path, at: "\(path), not committed, its path")
    try linesPublished(of: "\(repository)/\(path)") { number, line in
      places += found(line, at: "\(path):\(number), not committed")
    }
  }
  return (places, ordinary.sorted())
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

/// A patch as git prints it whatever the user's settings and the repository's attributes: a renamed file's lines as
/// added, each path after a/ and b/, every file's lines as git commits them, of a file `.gitattributes` calls binary
/// (or -diff) and of one that is no text alike.
private let patchWords = [
  "--no-color", "--no-ext-diff", "--no-textconv", "--text", "--no-renames", "--src-prefix=a/",
  "--dst-prefix=b/", "--unified=0",
]

/// The paths of the files a commit or a diff adds, each ended by a zero and never quoted: a renamed file as one added,
/// and a file of no line (empty, or not text), which a patch gives no `+++` header, as any other.
private let addedPathsWords = ["--no-renames", "--diff-filter=A", "--name-only", "-z"]

/// A commit shown as what it adds to every parent, whatever the user's `log.diffMerges`: a merge as git's combined diff,
/// which gives a file only where it is new to every parent and a line with a column a parent, so a line or a file of
/// one parent's is read in that parent's own commit, or not at all where origin holds it. Never given to `git diff`,
/// where it turns a path a merge left in conflict into a combined diff of its stages.
private let mergeWords = ["--diff-merges=dense-combined"]

/// The lines git would publish of an untracked file, given one by one with each's number from 1: a link's own text,
/// which is its target's path; a file's lines, read `part` bytes at a time, none where its first `textProbe` bytes hold a
/// zero, as git then takes it for no text (its lines are read once it is added or committed, as every file's are), a
/// line longer than a part given in pieces cut between words, and a
/// word longer than any name passed over, so neither a line nor the file is held whole; nothing of anything else (a pipe, a socket), which is never opened, nor
/// of a path gone since git listed it.
func linesPublished(of path: String, part: Int = 1 << 20, each: (Int, String) -> Void) throws {
  // one gone since git listed it publishes nothing
  guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else { return }
  let type = attributes[.type] as? FileAttributeType
  if type == .typeSymbolicLink {
    if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) {
      each(1, target)
    }
    return
  }
  guard type == .typeRegular, let file = FileHandle(forReadingAtPath: path) else { return }
  defer { try? file.close() }
  var number = 1
  var rest = Data()
  var first = Data()
  // in a word longer than any name, whose bytes are dropped up to its end
  var passingOver = false
  while let read = try file.read(upToCount: part), !read.isEmpty {
    if first.count < textProbe {
      first += read.prefix(textProbe - first.count)
      if first.contains(0) { return }
    }
    rest += read
    if passingOver {
      let (text, cut) = completeCharacters(of: rest)
      if let end = text.firstIndex(where: { !isOfAWord($0) }) {
        rest = Data(text[end...].utf8) + cut
        passingOver = false
      } else {
        rest = cut
      }
    }
    while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
      each(number, String(decoding: rest[rest.startIndex..<end], as: UTF8.self))
      number += 1
      rest = Data(rest[(end + 1)...])
    }
    // a line longer than a part is given up to its last word, which is kept for the next part, or passed over when
    // longer than any name
    guard rest.count > part, !passingOver else { continue }
    let (text, cut) = completeCharacters(of: rest)
    let word: Data
    if let last = text.lastIndex(where: { !isOfAWord($0) }) {
      each(number, String(text[...last]))
      word = Data(text[text.index(after: last)...].utf8) + cut
    } else {
      word = rest
    }
    passingOver = word.count > longestName
    rest = passingOver ? Data() : word
  }
  if !rest.isEmpty { each(number, String(decoding: rest, as: UTF8.self)) }
}

/// The longest name GitHub gives a repository: a longer word names none.
private let longestName = 100

/// The text of the bytes up to the last whole UTF-8 sequence, each byte that is no UTF-8 read as U+FFFD, and the bytes
/// of the sequence a part cuts, so that its letter is read with the next. What is kept of a line is taken from the text,
/// never by counting its UTF-8 in the bytes: a replaced byte is three bytes of the text.
private func completeCharacters(of bytes: Data) -> (text: String, cut: Data) {
  var start = bytes.endIndex
  // back over the continuation bytes at the end, to the first byte of their sequence
  while start > bytes.startIndex, bytes[start - 1] & 0xC0 == 0x80, bytes.endIndex - start < 3 {
    start -= 1
  }
  guard start > bytes.startIndex else { return (String(decoding: bytes, as: UTF8.self), Data()) }
  let lead = bytes[start - 1]
  let length = lead < 0xC0 ? 1 : lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : 2
  let end = bytes.endIndex - (start - 1) >= length ? bytes.endIndex : start - 1
  return (
    String(decoding: bytes[bytes.startIndex..<end], as: UTF8.self), Data(bytes[end...])
  )
}

/// Whether a character is of a word as a name is read: a letter or a digit of any script, `_` or `-`.
func isOfAWord(_ character: Character) -> Bool {
  character.isLetter || character.isNumber || character == "_" || character == "-"
}

/// The lines a patch adds, each with its file and line. The patch is read as bytes, split at each LF: a line of a CRLF
/// file keeps its CR, which is of no word, and one that begins with a mark that joins the character before it still
/// begins with `+`. A file's header (`--- a/…`, `+++ b/…`) comes only between its `diff` line and its first `@@` line,
/// so an added line that begins with `++` (`+++…`) is read as a line. A path git quotes (a letter outside ASCII, a
/// quote, a tab) is read back as git has it. Each file's lines are given, whatever it holds: a name in a file git
/// shows as no text is published all the same.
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

/// The bytes at the start of a file that git reads for a zero, as it takes a file that holds one there for no text.
private let textProbe = 8000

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
