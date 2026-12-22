import Foundation

/// A public repository names none of its owner's private ones: not in a file, a path or a commit's message. GitHub
/// gives the names at each run (`privateRepositories`), so no list of them is written anywhere, and says which of them
/// may be said, by the topic `topicOfANameThatMayBeSaid` of the private repository itself;
/// what a push would publish (each commit origin lacks, with its message, and what is not yet committed) is read for
/// them, and a name that stands in origin's tree already, in a file or a path, is taken as a word of the repository's own (a common word
/// that names a repository too). Where they cannot be had, as on GitHub's machines, the check says
/// so and passes; a run in a container is looked at by the gate that starts it, on the machine. A commit's message is read by a run made after the commit and before its push, as a stack's on its
/// tip; one committed after the run and pushed at once is read by no run.
package func refuseNamesOfPrivateRepositories(
  repository: String, say: (Line) -> Void,
  privateRepositories listed: () throws -> [PrivateRepository] = privateRepositoriesGitHubGives
) throws {
  let began = ContinuousClock.now
  func skipped(_ why: String) {
    say(.passed("gate: no private repository's name was looked for, as \(why)"))
  }
  let (name, names, open): (String, Set<String>, [String])
  switch try namesSought(repository: repository, privateRepositories: listed) {
  case .notNeeded(let why), .notKnown(let why): return skipped(why)
  case .offGitHub: return skipped(originOffGitHub)
  case .sought(let own, let sought, let mayBeSaid): (name, names, open) = (own, sought, mayBeSaid)
  }
  guard let (found, ordinary) = try privateNamesUnpublished(repository: repository, names: names)
  else {
    return skipped("origin's branch is not fetched, so what a push would publish is not known")
  }
  guard found.isEmpty else {
    throw Refused(
      "\(found.joined(separator: "\n"))\n\(namedPrivately(name, mended: commitMended))")
  }
  say(
    .passed(
      "gate: what a push would publish names none of the \(names.count) private repositories GitHub gave"
        + butFor(ordinary) + saidOfOpenNames(open) + " (\(seconds(since: began))s)"))
}

/// `onegate private-names`, run inside the repository the words go to, which reads them as `onegate test`
/// reads a commit's message: `--commit <commit>` one commit as a push publishes it (its message, the paths it adds and
/// the lines it adds), for a hook before each push;
/// `--text <file>` the text of a file (`textToRead` says how), for a text about to be published where the repository's
/// readers see it, as an issue; and with `--replaced-by <words>` after it that text is printed with each name written
/// as the words, alone on standard output, and one line of JSON on standard error says how many places of each name
/// were (`textWithPrivateNamesReplaced`), which ends with 0 whether or not one was. The repository is a checkout, a
/// mirror of origin (`git clone --mirror`, bare), whose HEAD stands for origin's branch, or a bare repository with
/// origin's branch fetched into origin/… (`originsBranch`). It needs git and gh alone, so a repository with no
/// `onegate.json` is read too. It ends with 0 where no name is found or none need be looked for (origin is a private
/// repository, or, for a message, no repository on GitHub), saying which; `privateNameFound` naming each name found at
/// its line, as `<file>:<line>: <name>` or `commit <short>'s message:<line>: <name>`; `notJudged` where GitHub gives no
/// list or origin's branch is not fetched, saying why (a worktree of a mirror, which has no origin/…, is told what to
/// run instead, and a mirror whose HEAD names no commit how to name origin's branch); 1 for any other refusal (other
/// words, no such commit, no regular file, a file of no text, no checkout or mirror, and a text whose repository's
/// origin is no repository on GitHub, as a clone of a mirror's is: the mirror's folder); and 128 and the signal's
/// number where a signal ended it, which its last line tells. Each ending is one line, with how long it took.
package func privateNamesMain(
  _ words: [String], in folder: String = ".", say: (Line) -> Void,
  print: (_ text: String) throws -> Void = {
    try FileHandle.standardOutput.write(contentsOf: Data($0.utf8))
  },
  privateRepositories listed: () throws -> [PrivateRepository] = privateRepositoriesGitHubGives
) -> Int32 {
  let began = ContinuousClock.now
  // a signal ends it with 128 and the signal's number, whatever the work answered, as a gate's command does: a git
  // or a gh it ended would otherwise read as no origin on GitHub, a pass, or as no list, not judged
  return saidWhenSignalled(say: say) {
    do {
      let isToReplace = words.count == 4 && words[0] == "--text" && words[2] == "--replaced-by"
      guard isToReplace || (words.count == 2 && ["--commit", "--text"].contains(words[0])) else {
        throw Refused(
          "takes --commit <commit> or --text <file> [--replaced-by <words>], and was given \(words) "
            + "(\(seconds(since: began))s)")
      }
      let goesTo =
        words[0] == "--commit" ? "the commit's repository" : "the repository the text goes to"
      let repository = try repositoryRead(in: folder, goesTo: goesTo, began: began)
      if isToReplace {
        let (text, said) = try textWithPrivateNamesReplaced(
          of: words[1], by: words[3], in: folder, repository: repository,
          privateRepositories: listed)
        try print(text)
        // on standard error, as the text stands alone on the other
        say(.failed(said))
      } else if words[0] == "--commit" {
        try refusePrivateNamesInTheCommit(
          of: words[1], repository: repository, say: say, privateRepositories: listed)
      } else {
        try refusePrivateNamesInTheText(
          of: words[1], in: folder, repository: repository, say: say, privateRepositories: listed)
      }
      return 0
    } catch {
      if let status = interruptedStatus { return status }
      say(.failed("onegate private-names: \(error)"))
      return error is NotJudged ? notJudged : error is PrivateNameFound ? privateNameFound : 1
    }
  }
}

/// The repository that holds `folder`: a checkout's top folder, a mirror's own (bare), whose branches are origin's, or a
/// bare repository's own with origin's branch fetched into origin/… (`originsBranch`). A bare one with neither is
/// refused: what origin holds is not known there.
private func repositoryRead(in folder: String, goesTo: String, began: ContinuousClock.Instant)
  throws -> String
{
  let place =
    "run onegate private-names inside the checkout of \(goesTo), or a mirror of it (git clone --mirror)"
  let (end, said) = try attempt(
    git(["rev-parse", "--is-bare-repository", "--absolute-git-dir"]), in: folder)
  let lines = end == .exited(0) ? said.split(separator: "\n") : []
  guard lines.count == 2 else {
    throw Refused(
      "no git repository holds \(folder): \(place) (git rev-parse ended with \(end): \(said)) "
        + "(\(seconds(since: began))s)")
  }
  guard lines[0] == "true" else {
    let (end, top) = try attempt(git(["rev-parse", "--show-toplevel"]), in: folder)
    guard end == .exited(0) else {
      throw Refused(
        "\(folder) is in no checkout's work tree: \(place) (git rev-parse --show-toplevel ended with \(end): "
          + "\(top)) (\(seconds(since: began))s)")
    }
    return top
  }
  let repository = String(lines[1])
  guard try isMirror(repository) || fetchedOriginBranch(in: repository) != nil else {
    throw Refused(
      "\(repository) is a bare repository but no mirror of origin, and origin's branch is not fetched into it, so "
        + "what origin holds is not known: fetch it there (git config remote.origin.fetch "
        + "'+refs/heads/*:refs/remotes/origin/*', then git fetch origin), or \(place) (\(seconds(since: began))s)"
    )
  }
  return repository
}

/// One commit read for the names as a push publishes it, as `privateNamesMain` says: its message by line, then the
/// paths and lines it adds (`placesAdded`).
func refusePrivateNamesInTheCommit(
  of commit: String, repository: String, say: (Line) -> Void,
  privateRepositories listed: () throws -> [PrivateRepository] = privateRepositoriesGitHubGives
) throws {
  let began = ContinuousClock.now
  let (end, _) = try attempt(
    git(["rev-parse", "--verify", "--quiet", "\(commit)^{commit}"]), in: repository)
  guard end == .exited(0) else {
    throw Refused(
      "--commit takes a commit, and \(commit) names none here (\(seconds(since: began))s)")
  }
  let full = try answer(git(["rev-parse", "\(commit)^{commit}"]), in: repository)
  let short = try answer(git(["rev-parse", "--short", full]), in: repository)
  let message = try answer(git(["log", "-1", "--format=%B", full]), in: repository)
  // a commit read in a repository off GitHub is published nowhere a public repository on GitHub is
  try refusePrivateNames(
    at: "commit \(short)", read: "", mended: commitMended, offGitHub: nil, repository: repository,
    began: began, say: say, privateRepositories: listed
  ) { sought in
    privateNamesByLine(in: message, among: sought).map {
      "commit \(short)'s message:\($0.line): \($0.name)"
    } + (try placesAdded(by: full, short: short, among: sought, repository: repository))
  }
}

/// Where each of `names` stands in what one commit adds, as `<place>: <name>`: the paths of the files it adds, then the
/// lines it adds, a merge's to every parent.
private func placesAdded(
  by commit: String, short: String, among names: Set<String>, repository: String
) throws -> [String] {
  var places: [String] = []
  let paths = try answer(
    git(["show", "--format="] + addedPathsWords + mergeWords + [commit]), in: repository)
  for path in paths.split(separator: "\0").map(String.init) {
    places += privateNamesIn(path, among: names).map { "commit \(short), \(path), its path: \($0)" }
  }
  let patch = try answer(
    git(["show", "--format="] + patchWords + mergeWords + [commit]), in: repository)
  places += try added(in: patch).flatMap { line in
    privateNamesIn(line.text, among: names).map {
      "commit \(short), \(line.file):\(line.at): \($0)"
    }
  }
  return places
}

/// What to do where origin, of the repository a text is read for, is not on GitHub.
let offGitHubFix =
  "run onegate private-names --text inside the checkout of the repository the text goes to, or a mirror of it (git clone "
  + "--mirror), whose origin is its address on GitHub: a clone of a mirror has the mirror's folder for its origin"

/// A file's text read for the names, as `privateNamesMain` says; `file` is absolute or from `folder`. Each line names
/// the file with the bytes read of it, so a file written in part is seen to be.
private func refusePrivateNamesInTheText(
  of file: String, in folder: String, repository: String, say: (Line) -> Void,
  privateRepositories listed: () throws -> [PrivateRepository]
) throws {
  let began = ContinuousClock.now
  let (text, bytes) = try textToRead(of: file, in: folder, began: began)
  try refusePrivateNames(
    at: file, read: " (\(bytes.count) bytes)",
    mended: "a text is reworded before it is published, and read again",
    offGitHub: offGitHubFix,
    repository: repository, began: began, say: say, privateRepositories: listed
  ) { sought in
    privateNamesByLine(in: text, among: sought).map { "\(file):\($0.line): \($0.name)" }
  }
}

/// textToRead: the text of a file as `--text` reads it, and how many bytes it holds: a regular file, or a link to
/// one, read whole as bytes, each byte that is no UTF-8 read as U+FFFD, which is of no word, so a name beside one is still found, as a
/// commit's message and a patch's lines are read. A file that holds a zero byte anywhere is refused, as text in UTF-16
/// or UTF-32 writes a zero between a name's letters, so no name would be found in it.
func textToRead(of file: String, in folder: String, began: ContinuousClock.Instant) throws
  -> (text: String, bytes: Data)
{
  let path = URL(fileURLWithPath: file.hasPrefix("/") ? file : "\(folder)/\(file)").standardized
    .path
  func refused(_ what: String) -> Refused {
    Refused(
      "--text takes a regular file that holds the text, and \(path) \(what): give the text's file, by its path from "
        + "the folder it runs in or from /, and run it again (\(seconds(since: began))s)")
  }
  // of the file a link names, where FileManager's attributes are the link's own
  var held = stat()
  guard unsafe stat(path, &held) == 0 else {
    let error = errno
    guard error == ENOENT else {
      throw refused(unsafe "cannot be looked at (\(String(cString: strerror(error))))")
    }
    let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
    throw refused(target.map { "is a link to \($0), which leads to no file" } ?? "does not exist")
  }
  let type = held.st_mode & S_IFMT
  guard type == S_IFREG else {
    throw refused(
      type == S_IFDIR ? "is a folder" : "is no regular file (a pipe, a device, a socket)")
  }
  let bytes: Data
  do {
    bytes = try Data(contentsOf: URL(fileURLWithPath: path))
  } catch {
    throw refused("cannot be read (\(error.localizedDescription))")
  }
  if let zero = bytes.firstIndex(of: 0) {
    throw Refused(
      "\(path) holds a zero byte at byte \(zero - bytes.startIndex), so it is read as no text (UTF-16 or UTF-32 "
        + "writes a zero between a name's letters): write the text in UTF-8 and run it again "
        + "(\(seconds(since: began))s)")
  }
  return (String(decoding: bytes, as: UTF8.self), bytes)
}

/// The mending of what a push would publish, as its refusal tells it: no commit pushed may name it, a later one that
/// takes the name out publishing the earlier still.
private let commitMended =
  "a file not yet committed is reworded before its commit, and a commit before the push, by git commit --amend for "
  + "HEAD and git rebase's edit or reword for an older one"

/// What is looked for in the words of a public repository, or why nothing is.
enum PrivateNamesLookedFor {
  case nothing(why: String)
  /// `ordinary` are those origin's tree holds, taken as words of the repository's own, and `open` those that may be
  /// said; `sought` holds neither.
  case names(repository: String, sought: Set<String>, ordinary: [String], open: [String])
}

/// `place` names the words for what is thrown, and `offGitHub` is nil where a repository whose origin is off GitHub has
/// nothing looked for, else the fix of its refusal. Throws `NotJudged` where the names, or the words origin's tree holds,
/// are not known.
func privateNamesLookedFor(
  in place: String, offGitHub: String?, repository: String,
  privateRepositories listed: () throws -> [PrivateRepository]
) throws -> PrivateNamesLookedFor {
  let (name, names, open): (String, Set<String>, [String])
  switch try namesSought(repository: repository, privateRepositories: listed) {
  case .notNeeded(let why): return .nothing(why: why)
  case .offGitHub(let url):
    guard let fix = offGitHub else { return .nothing(why: originOffGitHub) }
    throw Refused(
      "no private repository's name was looked for in \(place), as origin "
        + (url.map { "(\($0)) is no repository on GitHub" } ?? "is not set") + ": \(fix)")
  case .notKnown(let why):
    throw NotJudged(
      description: "no private repository's name was looked for in \(place), as \(why)")
  case .sought(let own, let sought, let mayBeSaid): (name, names, open) = (own, sought, mayBeSaid)
  }
  guard let published = try originsBranch(in: repository) else {
    if try isMirror(repository) {
      let head =
        try answerWhereItPasses(git(["symbolic-ref", "--quiet", "HEAD"]), in: repository)
        ?? "detached at \(answer(git(["rev-parse", "HEAD"]), in: repository))"
      throw NotJudged(
        description:
          "no private repository's name was looked for in \(place), as the mirror \(repository) names no commit by "
          + "its HEAD (\(head)), which stands for origin's branch, so the words its tree holds are not known: once "
          + "origin has a branch, git fetch there, then git symbolic-ref HEAD refs/heads/<origin's branch>"
      )
    }
    if let mirror = try mirrorOfTheWorktree(repository) {
      throw NotJudged(
        description:
          "no private repository's name was looked for in \(place), as it is run in a worktree of the mirror "
          + "\(mirror), which has no origin/… for origin's branch: run it in a clone of the mirror whose origin is "
          + "set to its address on GitHub (git clone --shared --no-checkout \(mirror) <folder>, then git -C <folder> "
          + "remote set-url origin git@github.com:\(name).git), or in the mirror itself")
    }
    throw NotJudged(
      description:
        "no private repository's name was looked for in \(place), as origin's branch is not fetched, so the "
        + "words its tree holds are not known")
  }
  let ordinary = try wordsStanding(in: published, among: names, repository: repository)
  return .names(
    repository: name, sought: names.subtracting(ordinary), ordinary: ordinary.sorted(), open: open)
}

/// `text` read for the names, as `privateNamesMain` says: `place` names it, `read` says how much was read of it (the
/// bytes of a file), a name found is told as `<place>:<line>: <name>`, as a compiler tells a place, and `mended` is how
/// it is reworded.
private func refusePrivateNames(
  at named: String, read: String, mended: String, offGitHub: String?,
  repository: String, began: ContinuousClock.Instant, say: (Line) -> Void,
  privateRepositories listed: () throws -> [PrivateRepository],
  placesOf: (Set<String>) throws -> [String]
) throws {
  func took() -> String { " (\(seconds(since: began))s)" }
  let place = named + read
  let looked: PrivateNamesLookedFor
  do {
    looked = try privateNamesLookedFor(
      in: place, offGitHub: offGitHub, repository: repository, privateRepositories: listed)
  } catch let refused as Refused {
    throw Refused(refused.description + took())
  } catch let notJudged as NotJudged {
    throw NotJudged(description: notJudged.description + took())
  }
  switch looked {
  case .nothing(let why):
    say(
      .passed(
        "onegate private-names: no private repository's name was looked for in \(place), as \(why)"
          + took()))
  case .names(let name, let sought, let ordinary, let open):
    let found = try placesOf(sought)
    guard found.isEmpty else {
      throw PrivateNameFound(
        description: found.joined(separator: "\n") + "\n" + namedPrivately(name, mended: mended)
          + took())
    }
    say(
      .passed(
        "onegate private-names: \(place) names none of the \(sought.count + ordinary.count) private repositories "
          + "GitHub gave" + butFor(ordinary) + saidOfOpenNames(open) + took()))
  }
}

/// `onegate private-names`' exit status when the words it reads name a private repository, apart from 1, any other
/// refusal (a word that names no commit, no file), so its caller reads no words: sysexits' EX_DATAERR.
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
  /// origin's URL, nil where it has none
  case offGitHub(String?)
  case notKnown(String)
  /// `open` are the names not looked for as they may be said
  case sought(repository: String, names: Set<String>, open: [String])
}

/// Throws where a signal ended what it asked: that is no answer that origin is elsewhere, which would pass.
private func namesSought(
  repository: String, privateRepositories listed: () throws -> [PrivateRepository]
)
  throws -> NamesSought
{
  guard let name = try originOnGitHub(of: repository) else {
    return .offGitHub(try configuredOrigin(of: repository))
  }
  let privateRepositories: [PrivateRepository]
  do {
    privateRepositories = try listed()
  } catch {
    try refuseIfInterrupted()
    return .notKnown("GitHub did not give them: \(error)")
  }
  if privateRepositories.contains(where: { $0.name.lowercased() == name.lowercased() }) {
    return .notNeeded("\(name) is private itself")
  }
  func words(whereOpen isOpen: Bool) -> Set<String> {
    Set(
      privateRepositories.filter { $0.nameMayBeSaid == isOpen }.compactMap {
        $0.name.split(separator: "/").last?.lowercased()
      }
    ).subtracting([commonWordNeverLookedFor])
  }
  // two owners' may share a name that one of them keeps
  let names = words(whereOpen: false)
  return .sought(
    repository: name, names: names, open: words(whereOpen: true).subtracting(names).sorted())
}

/// Why nothing is looked for in a repository off GitHub, where its words are passed.
private let originOffGitHub = "origin is no repository on GitHub"

private func namedPrivately(_ repository: String, mended: String) -> String {
  "each place above names a private repository of the owner's, which \(repository), a public one, must not: say "
    + "what it is in general words (an app, a user's report, a server); \(mended)"
}

func butFor(_ ordinary: [String]) -> String {
  ordinary.isEmpty
    ? ""
    : ", but for \(ordinary.joined(separator: " ")), taken as words of the repository's own as origin's tree "
      + "holds them: one that names the private repository there is mended in the tree"
}

func saidOfOpenNames(_ open: [String]) -> String {
  open.isEmpty
    ? ""
    : "; \(open.joined(separator: " ")) may be said, by the topic \(topicOfANameThatMayBeSaid) of the repository on GitHub"
}

/// The topic, on GitHub, of a private repository whose name may stand in a public one. Its owner alone sets it.
let topicOfANameThatMayBeSaid = "name-may-be-said"

package struct PrivateRepository: Sendable {
  /// `owner/name`
  let name: String
  let nameMayBeSaid: Bool

  package init(_ name: String, nameMayBeSaid: Bool) {
    self.name = name
    self.nameMayBeSaid = nameMayBeSaid
  }
}

/// Each private repository the user gh is logged in as can see, of every owner; a network that stalls ends it in
/// seconds, as each run asks it.
package func privateRepositoriesGitHubGives() throws -> [PrivateRepository] {
  guard (try? programOnPath("gh")) != nil else {
    throw Refused("this machine has no gh, which asks GitHub for them")
  }
  return try answer(
    [
      "gh", "api", "--paginate", "user/repos?visibility=private&per_page=100", "--jq",
      ".[] | [.full_name, ((.topics // []) | index(\"\(topicOfANameThatMayBeSaid)\") != null)] | @tsv",
    ],
    stoppingAfter: 30
  ).split(separator: "\n").map { line in
    let fields = line.split(separator: "\t")
    guard fields.count == 2, let nameMayBeSaid = Bool(String(fields[1])) else {
      throw Refused(
        "GitHub's list of them holds a line of no owner/name, tab, and true or false: \(line)")
    }
    return PrivateRepository(String(fields[0]), nameMayBeSaid: nameMayBeSaid)
  }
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
    places += try placesAdded(by: commit, short: short, among: sought, repository: repository)
  }
  let head = try headOrNoFile(of: repository)
  let uncommittedPaths = try answer(
    git(["diff"] + addedPathsWords + [head]), in: repository)
  for path in uncommittedPaths.split(separator: "\0").map(String.init) {
    places += found(path, at: "\(path), not committed, its path")
  }
  let uncommitted = try answer(
    git(["diff"] + patchWords + [head]), in: repository)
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

/// Where `onegate test-main` fetches origin's main in a clone, leaving origin/main to the agents to move: what it holds
/// is origin's though origin/main lags.
package let backgroundsMain = "refs/onegate/background"

/// The commits a push would publish, the oldest first: each of HEAD's that no branch of origin holds, as origin/… or
/// `backgroundsMain` has it; every one where origin has no branch yet, and none before the first commit. Nil where
/// `publishedBranch` is.
func unpublishedCommits(repository: String) throws -> [String]? {
  guard try publishedBranch(of: repository) != nil else { return nil }
  guard try headOrNoFile(of: repository) == "HEAD" else { return [] }
  let (fetched, _) = try attempt(
    git(["rev-parse", "--verify", "--quiet", backgroundsMain]), in: repository)
  return try answer(
    git(
      ["rev-list", "--reverse", "HEAD", "--not", "--remotes=origin"]
        + (fetched == .exited(0) ? [backgroundsMain] : [])),
    in: repository
  ).split(separator: "\n").map(String.init)
}

/// The tree that holds no file, which git knows in every repository.
private let emptyTree = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"

/// What the files not yet committed are held against: HEAD, or `emptyTree` in a repository whose first commit is not
/// made yet.
func headOrNoFile(of repository: String) throws -> String {
  let (end, _) = try attempt(
    git(["rev-parse", "--verify", "--quiet", "HEAD^{commit}"]), in: repository)
  return end == .exited(0) ? "HEAD" : emptyTree
}

/// origin's branch that the push goes to: its HEAD's, else main. Where none is fetched origin is asked: one with no
/// branch, as a repository just made has, holds `emptyTree`, as the first push publishes all there is. Nil where it has
/// a branch, which is not fetched, or does not answer.
func publishedBranch(of repository: String) throws -> String? {
  if let fetched = try fetchedOriginBranch(in: repository) { return fetched }
  do {
    let branches = try answer(
      git(["ls-remote", "--heads", "origin"]), in: repository, stoppingAfter: networkBound)
    return branches.isEmpty ? emptyTree : nil
  } catch let refused as Refused where refused.end != nil {
    // no origin, no network or no right to read it
    return nil
  }
}

/// origin's branch as fetched into origin/…, its HEAD or its main; nil where neither is.
private func fetchedOriginBranch(in repository: String) throws -> String? {
  for ref in ["refs/remotes/origin/HEAD", "refs/remotes/origin/main"] {
    let (end, _) = try attempt(git(["rev-parse", "--verify", "--quiet", ref]), in: repository)
    if end == .exited(0) { return ref }
  }
  return nil
}

/// origin's branch as `onegate private-names` reads its words: in a mirror of origin (`isMirror`), which has no
/// origin/…, HEAD, as its fetch (+refs/*:refs/*) sets each branch to origin's; in a checkout `publishedBranch`.
private func originsBranch(in repository: String) throws -> String? {
  guard try isMirror(repository) else { return try publishedBranch(of: repository) }
  let (end, _) = try attempt(
    git(["rev-parse", "--verify", "--quiet", "HEAD^{commit}"]), in: repository)
  return end == .exited(0) ? "HEAD" : nil
}

/// The mirror a worktree is of (`git worktree add` in a mirror): its config is the mirror's, which says
/// remote.origin.mirror, and it has no origin/…; nil for any other repository. The mirror itself, whose config is the
/// same, is not asked about.
private func mirrorOfTheWorktree(_ repository: String) throws -> String? {
  let (end, mirror) = try attempt(
    git(["config", "--type=bool", "--get", "remote.origin.mirror"]), in: repository)
  guard end == .exited(0), mirror == "true" else { return nil }
  return try answer(
    git(["rev-parse", "--path-format=absolute", "--git-common-dir"]), in: repository)
}

/// Whether a repository is a mirror of origin, as `git clone --mirror` makes one: bare, so no commit is made in it,
/// and fetched with origin's refs as its own (remote.origin.mirror). A checkout so set is none, as its branches hold
/// its own commits.
private func isMirror(_ repository: String) throws -> Bool {
  let (bare, isBare) = try attempt(git(["rev-parse", "--is-bare-repository"]), in: repository)
  guard bare == .exited(0), isBare == "true" else { return false }
  let (end, mirror) = try attempt(
    git(["config", "--type=bool", "--get", "remote.origin.mirror"]), in: repository)
  return end == .exited(0) && mirror == "true"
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
/// runs over letters, digits, `_` and `-`, so a name inside a longer word or a longer hyphened name is not it. A name
/// that holds a dot, as GitHub allows (`kite.js`, `.github`), is words joined by dots: a run of words and dots is read
/// for each of its words and each stretch of them joined by its dots, of as many words as a name holds, so `kite.md`
/// holds `kite` and `kite.json` no `kite.js`.
func privateNamesIn(_ text: String, among names: Set<String>) -> [String] {
  var found: [String] = []
  for (name, _) in placesOfPrivateNames(in: text, among: names) where !found.contains(name) {
    found.append(name)
  }
  return found
}

/// Each place where `privateNamesIn` finds one. Two may share a word, as those of `kite` and of `kite.js`.
func placesOfPrivateNames(in text: String, among names: Set<String>) -> [(
  name: String, range: Range<String.Index>
)] {
  var found: [(name: String, range: Range<String.Index>)] = []
  let mostWords = 1 + (names.map { $0.count(where: { $0 == "." }) }.max() ?? 0)
  func isOfARun(_ character: Character) -> Bool { isOfAWord(character) || character == "." }
  func withoutHyphensAtItsEnds(_ word: Substring) -> Substring {
    let begun = word.drop(while: { $0 == "-" })
    guard let last = begun.lastIndex(where: { $0 != "-" }) else { return begun }
    return begun[...last]
  }
  // a run at a time, never a list of all the words: a text of 40 MB split into one held 370 MB
  var rest = text[...]
  while let start = rest.firstIndex(where: isOfARun) {
    let end = rest[start...].firstIndex(where: { !isOfARun($0) }) ?? rest.endIndex
    let words = rest[start..<end].split(separator: ".", omittingEmptySubsequences: false)
      .map(withoutHyphensAtItsEnds)
    for first in words.indices {
      for last in first..<min(first + mostWords, words.endIndex) {
        let name = words[first...last].joined(separator: ".").lowercased()
        if names.contains(name) {
          found.append((name, words[first].startIndex..<words[last].endIndex))
        }
      }
    }
    rest = rest[end...]
  }
  return found
}

/// Each of `names` that each line of `text` holds, as `privateNamesIn` reads a line, with the line's number from 1, in
/// the order they stand: a line ends at each newline (LF, CRLF, CR), as an editor counts them.
func privateNamesByLine(in text: String, among names: Set<String>) -> [(line: Int, name: String)] {
  var found: [(line: Int, name: String)] = []
  var (rest, line) = (text[...], 1)
  while !rest.isEmpty {
    let end = rest.firstIndex(where: \.isNewline) ?? rest.endIndex
    found += privateNamesIn(String(rest[..<end]), among: names).map { (line, $0) }
    rest = end == rest.endIndex ? "" : rest[rest.index(after: end)...]
    line += 1
  }
  return found
}

/// `owner/name` of a GitHub origin, by ssh or https, with a user (a token) or a port in it; nil for any other host.
func gitHubName(ofOrigin url: String) -> String? {
  let path = url.wholeMatch(
    of:
      /(?:git@github\.com:|(?:https|ssh):\/\/(?:[^@\/]+@)?github\.com(?::[0-9]+)?\/)(.+?)(?:\.git)?\/?/
  )
  return path.map { String($0.1) }
}
