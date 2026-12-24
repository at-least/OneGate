import Foundation

/// What a push would publish holds no key that gives access to a service (`kindsOfKeys`) and no file in plaintext that a
/// commit gives to git-crypt (`filesOfGitCrypt`), in any repository, as whoever may
/// read a repository, now or on the day it is opened, reads its history; and a public repository names none of its owner's
/// private ones: not in a file, a path or a commit's message. GitHub
/// gives the names at each run (`privateRepositories`), so no list of them is written anywhere. The private repository itself
/// says there which it had before (`PrivateRepository.formerNames`), each looked for as its name is, and whether they may
/// be said, by the topic `topicOfANameThatMayBeSaid`;
/// what a push would publish (each commit origin lacks, with its message, and what is not yet committed) is read for
/// both at once, and a key is refused before a name and wherever the names are not known, as it needs neither gh nor an
/// origin on GitHub. A name that stands in origin's tree already, in a file or a path, is taken as a word of the repository's own (a common word
/// that names a repository too). Where the names cannot be had, as on GitHub's machines, the check says
/// so and passes, and where origin's branch is not fetched it looks for neither and says that; a run in a container is looked at by the gate that starts it, on the machine. A commit's message is read by a run made after the commit and before its push, as a stack's on its
/// tip; one committed after the run and pushed at once is read by no run.
package func refuseKeysAndPrivateNames(
  repository: String, say: (Line) -> Void,
  privateRepositories listed: () throws -> [PrivateRepository] = privateRepositoriesGitHubGives
) throws {
  let began = ContinuousClock.now
  // asked for before the commits, so that each is read once for both; what they could not be had for is told once no
  // key is found
  let asked = Result {
    try namesSought(repository: repository, privateRepositories: listed)
  }
  try refuseIfInterrupted()
  let sought: Set<String> =
    if case .success(.sought(_, let names)) = asked { names.all } else { [] }
  guard let read = try keysAndPrivateNamesUnpublished(repository: repository, names: sought)
  else {
    return say(
      .passed(
        "gate: no key, no secret in plaintext and no private repository's name was looked for, as origin's branch is not fetched, so what a "
          + "push would publish is not known"))
  }
  guard read.ofGitCrypt.inPlaintext.isEmpty, read.keys.isEmpty else {
    throw Refused(
      refusal(ofKeysAt: read.keys, inPlaintext: read.ofGitCrypt.inPlaintext, mended: commitMended))
  }
  let holdsNoKey =
    "gate: what a push would publish\(saidOfBinary(read.binaryFiles))\(read.ofGitCrypt.said) \(saidThatNoKeyIsHeld)"
  func skipped(_ why: String) {
    say(.passed("\(holdsNoKey); no private repository's name was looked for, as \(why)"))
  }
  let (name, names): (String, NamesOfPrivateRepositories)
  switch try asked.get() {
  case .notNeeded(let why), .notKnown(let why): return skipped(why)
  case .offGitHub: return skipped(originOffGitHub)
  case .sought(let own, let sought): (name, names) = (own, sought)
  }
  guard read.found.isEmpty else {
    throw Refused(
      "\(read.found.joined(separator: "\n"))\n\(names.saidOfTheFormer(in: read.found))"
        + namedPrivately(name, mended: commitMended))
  }
  say(
    .passed(
      "\(holdsNoKey) and names \(names.saidThatNoneIsNamed)"
        + butFor(read.ordinary) + saidOfNamesThatMayBeSaid(names.mayBeSaid)
        + " (\(seconds(since: began))s)"))
}

/// `one-gate private-names`, run inside the repository the words go to, which reads them as `one-gate test`
/// reads a commit, for keys (`kindsOfKeys`) in every repository, and in a commit for files of git-crypt's in plaintext
/// (`filesOfGitCrypt`), and for private repositories' names in a public one:
/// `--commit <commit>` one commit as a push publishes it (its message, the paths it adds and
/// the lines it adds), for a hook before each push;
/// `--text <file>` the text of a file (`textToRead` says how), for a text about to be published where the repository's
/// readers see it, as an issue; and with `--replaced-by <words>` after it that text is printed with each key and each name written
/// as the words, alone on standard output, and one line of JSON on standard error says how many places of each name and
/// how many keys of each kind were (`textWithKeysAndPrivateNamesReplaced`), which ends with 0 whether or not one was. The repository is a checkout, a
/// mirror of origin (`git clone --mirror`, bare), whose HEAD stands for origin's branch, or a bare repository with
/// origin's branch fetched into origin/… (`originsBranch`). It needs git and gh alone, so a repository with no
/// `one-gate.json` is read too. It ends with 0 where no key is found and no name is or none need be looked for (origin is a private
/// repository, or, for a commit, no repository on GitHub), saying which; `keyFound` where a key is found, before any name is
/// looked for, telling each place and the kind of the key there and nothing of the key itself, as `<file>:<line>: an Anthropic key`;
/// it says so of a commit origin holds already too, whose key is revoked with its maker, as no rewording takes it back,
/// and it ends so too where a file of git-crypt's is in plaintext, telling its commit and its path;
/// `privateNameFound` naming each name found at
/// its line, as `<file>:<line>: <name>` or `commit <short>'s message:<line>: <name>`; `notJudged` where no key is found and GitHub gives no
/// list or origin's branch is not fetched, saying why (a worktree of a mirror, which has no origin/…, is told what to
/// run instead, and a mirror whose HEAD names no commit how to name origin's branch); 1 for any other refusal (other
/// words, a private repository's description that `formerNames` refuses, no such commit, no regular file, a file of no text, no checkout or mirror, and a text whose repository's
/// origin is no repository on GitHub, as a clone of a mirror's is: the mirror's folder); and 128 and the signal's
/// number where a signal ended it, which its last line tells. Each ending is one line, with how long it took; a key in
/// it, as in a path or a word it was given, is told by its kind by the `say` of Entry.swift.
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
          "takes --commit <commit> or --text <file> [--replaced-by <words>], and was given \(words)"
        )
      }
      let goesTo =
        words[0] == "--commit" ? "the commit's repository" : textsRepository
      let repository = try repositoryRead(in: folder, goesTo: goesTo)
      if isToReplace {
        let (text, said) = try textWithKeysAndPrivateNamesReplaced(
          of: words[1], by: words[3], in: folder, repository: repository,
          privateRepositories: listed)
        try print(text)
        // on standard error, as the text stands alone on the other
        say(.failed(try said.asJSON(took: seconds(since: began))))
      } else {
        let passed =
          words[0] == "--commit"
          ? try refuseKeysAndPrivateNamesInTheCommit(
            of: words[1], repository: repository, privateRepositories: listed)
          : try refuseKeysAndPrivateNamesInTheText(
            of: words[1], in: folder, repository: repository, privateRepositories: listed)
        say(.passed("one-gate private-names: \(passed) (\(seconds(since: began))s)"))
      }
      return 0
    } catch {
      if let status = interruptedStatus { return status }
      say(.failed("one-gate private-names: \(error) (\(seconds(since: began))s)"))
      return switch error {
      case is NotJudged: notJudged
      case is KeyFound: keyFound
      case is PrivateNameFound: privateNameFound
      default: 1
      }
    }
  }
}

private func placeToRunIt(goesTo: String) -> String {
  "run one-gate private-names inside the checkout of \(goesTo), or a mirror of it (git clone --mirror)"
}

/// The repository that holds `folder`: a checkout's top folder, or a bare one's own.
private func repositoryRead(in folder: String, goesTo: String) throws -> String {
  let place = placeToRunIt(goesTo: goesTo)
  let (end, answered, errors) = try attemptWithErrorsApart(
    git(["rev-parse", "--is-bare-repository", "--absolute-git-dir"]), in: folder)
  let lines = end == .exited(0) ? answered.split(separator: "\n") : []
  guard lines.count == 2 else {
    throw Refused(
      "no git repository holds \(folder): \(place) (git rev-parse ended with \(end): \(errors))")
  }
  guard lines[0] == "true" else {
    let (end, top, errors) = try attemptWithErrorsApart(
      git(["rev-parse", "--show-toplevel"]), in: folder)
    guard end == .exited(0) else {
      throw Refused(
        "\(folder) is in no checkout's work tree: \(place) (git rev-parse --show-toplevel ended with \(end): "
          + "\(errors))")
    }
    return top
  }
  return String(lines[1])
}

/// A bare repository is a mirror, whose branches are origin's, or has origin's branch fetched into origin/…
/// (`originsBranch`): one with neither is refused, as what origin holds is not known there.
private func refuseABareRepositoryThatDoesNotSayWhatOriginHolds(
  _ repository: String, goesTo: String
) throws {
  let isBare = try answer(git(["rev-parse", "--is-bare-repository"]), in: repository) == "true"
  guard try !isBare || isMirror(repository) || fetchedOriginBranch(in: repository) != nil else {
    throw Refused(
      "\(repository) is a bare repository but no mirror of origin, and origin's branch is not fetched into it, so "
        + "what origin holds is not known: fetch it there (git config remote.origin.fetch "
        + "'+refs/heads/*:refs/remotes/origin/*', then git fetch origin), or \(placeToRunIt(goesTo: goesTo))"
    )
  }
}

/// One commit read as a push publishes it, as `privateNamesMain` says (`textsAdded`).
func refuseKeysAndPrivateNamesInTheCommit(
  of commit: String, repository: String,
  privateRepositories listed: () throws -> [PrivateRepository] = privateRepositoriesGitHubGives
) throws -> String {
  let asked = "whether \(commit) is a commit"
  guard let full = try commitNamed(commit, whichTells: asked, in: repository) else {
    throw Refused("--commit takes a commit, and \(commit) names none here")
  }
  let short = try answer(git(["rev-parse", "--short", full]), in: repository)
  let (texts, binary) = try textsAdded(by: full, short: short, repository: repository)
  let keys = placesOfKeys(in: texts)
  let ofGitCrypt = try filesOfGitCrypt(committedBy: [full], repository: repository)
  let isPublished = try !keys.isEmpty && originHolds(full, in: repository)
  // a commit read in a repository off GitHub is published nowhere a public repository on GitHub is
  return try refuseKeysAndPrivateNames(
    at: "commit \(short)", read: saidOfBinary(binary.count) + ofGitCrypt.said,
    goesTo: "the commit's repository",
    mended: commitMended, offGitHub: nil, repository: repository, privateRepositories: listed,
    placesOfKeys: keys, inPlaintext: ofGitCrypt.inPlaintext,
    mendedOfAKey: isPublished ? nil : commitMended
  ) { sought in
    texts.flatMap { read in
      guard case .message = read.at else { return placesOfPrivateNames(in: [read], among: sought) }
      return privateNamesByLine(in: read.text, among: sought).map {
        "\(read.at.said):\($0.line): \($0.name)"
      }
    }
  }
}

/// A text that is published, whole or a line of it, and where it stands.
struct PublishedText {
  enum Place: Equatable {
    /// A commit's message, whole; the commit by its short id.
    case message(of: String)
    /// The path of a file that is added, by a commit or, where none is given, by what is not committed yet.
    case path(String, commit: String?)
    /// A line that is added to a file.
    case line(Int, file: String, commit: String?)

    /// As a refusal names it.
    var said: String {
      switch self {
      case .message(let commit): "commit \(commit)'s message"
      case .path(let path, let commit?): "commit \(commit), \(path), its path"
      case .path(let path, nil): "\(path), not committed, its path"
      case .line(let line, let file, let commit?): "commit \(commit), \(file):\(line)"
      case .line(let line, let file, nil): "\(file):\(line), not committed"
      }
    }
  }
  let at: Place
  let text: String
}

/// What is published, and the files among it that git takes for binary, whose lines are in none of the texts: each by the
/// line git begins its patch with.
private typealias TextsRead = (texts: [PublishedText], binary: Set<String>)

/// What one commit publishes: its message, the paths of the files it adds, then the lines it adds, a merge's to every
/// parent.
private func textsAdded(by commit: String, short: String, repository: String) throws
  -> TextsRead
{
  let message = try answer(git(["log", "-1", "--format=%B", commit]), in: repository)
  let paths = try answer(
    git(["show", "--format="] + addedPathsWords + mergeWords + [commit]), in: repository)
  let (lines, binary) = try added(
    in: answer(git(["show", "--format="] + patchWords + mergeWords + [commit]), in: repository))
  return (
    [PublishedText(at: .message(of: short), text: message)]
      + texts(paths: paths, lines: lines, commit: short), binary
  )
}

/// Whether origin holds a commit already, by what this repository has of origin: its branches as origin/… or
/// `backgroundsMain` has them, or in a mirror the branches and tags alone, as a program that pushes from one keeps what it
/// is about to push at a ref of its own.
private func originHolds(_ commit: String, in repository: String) throws -> Bool {
  let ofOrigin =
    try isMirror(repository)
    ? ["refs/heads", "refs/tags"] : ["refs/remotes/origin", backgroundsMain]
  return try !answer(
    git(["for-each-ref", "--count=1", "--contains", commit, "--format=%(refname)"] + ofOrigin),
    in: repository
  ).isEmpty
}

/// How many files were read by their path alone, said behind what was read, and nothing where none was.
private func saidOfBinary(_ files: Int) -> String {
  files == 0
    ? ""
    : " (but for the lines of \(files) file\(files == 1 ? "" : "s"), not read as git takes "
      + "\(files == 1 ? "it" : "them") for binary)"
}

/// `paths` as git gives them, each ended by a zero.
private func texts(
  paths: String, lines: [(file: String, at: Int, text: String)], commit: String?
) -> [PublishedText] {
  paths.split(separator: "\0").map {
    PublishedText(at: .path(String($0), commit: commit), text: String($0))
  } + lines.map { PublishedText(at: .line($0.at, file: $0.file, commit: commit), text: $0.text) }
}

/// Each place of `names` in the texts, as `<place>: <name>`.
private func placesOfPrivateNames(in texts: [PublishedText], among names: Set<String>) -> [String] {
  // of none, as in a private repository, no text is walked
  if names.isEmpty { return [] }
  return texts.flatMap { read in
    privateNamesIn(read.text, among: names).map { "\(read.at.said): \($0)" }
  }
}

/// Each place of a key in the texts, as `<place>: <kind>`, a message's with the line. The lines added to one file are
/// read as one text, as the body of a private key stands on the line after its first.
private func placesOfKeys(in texts: [PublishedText]) -> [String] {
  var places: [String] = []
  var rest = texts[...]
  while let first = rest.first {
    var together = rest.prefix(1)
    if case .line(_, let file, let commit) = first.at {
      together = rest.prefix {
        guard case .line(_, let itsFile, let itsCommit) = $0.at else { return false }
        return (itsFile, itsCommit) == (file, commit)
      }
    }
    rest = rest[together.endIndex...]
    for (line, kind) in keysOfLines(together.map(\.text)) {
      let read = together[together.startIndex + line.text]
      let at =
        if case .message = read.at { "\(read.at.said):\(line.inIt)" } else { read.at.said }
      places.append("\(at): \(kind)")
    }
  }
  return places
}

/// The repository a text is read for, as the words that name a place to run it in call it.
let textsRepository = "the repository the text goes to"

/// What to do where origin, of the repository a text is read for, is not on GitHub.
let offGitHubFix =
  "run one-gate private-names --text inside the checkout of the repository the text goes to, or a mirror of it (git clone "
  + "--mirror), whose origin is its address on GitHub: a clone of a mirror has the mirror's folder for its origin"

/// A file's text read for keys and names, as `privateNamesMain` says; `file` is absolute or from `folder`. Each line names
/// the file with the bytes read of it, so a file written in part is seen to be.
private func refuseKeysAndPrivateNamesInTheText(
  of file: String, in folder: String, repository: String,
  privateRepositories listed: () throws -> [PrivateRepository]
) throws -> String {
  let (text, bytes) = try textToRead(of: file, in: folder)
  return try refuseKeysAndPrivateNames(
    at: file, read: " (\(bytes.count) bytes)", goesTo: textsRepository,
    mended: textMended,
    offGitHub: offGitHubFix,
    repository: repository, privateRepositories: listed,
    placesOfKeys: keysByLine(in: text).map { "\(file):\($0.line): \($0.kind)" },
    mendedOfAKey: textMended
  ) { sought in
    privateNamesByLine(in: text, among: sought).map { "\(file):\($0.line): \($0.name)" }
  }
}

/// textToRead: the text of a file as `--text` reads it, and its bytes: a regular file, or a link to
/// one, read whole as bytes, each byte that is no UTF-8 read as U+FFFD, which is of no word, so a name beside one is still found, as a
/// commit's message and a patch's lines are read. A file that holds a zero byte anywhere is refused, as text in UTF-16
/// or UTF-32 writes a zero between a name's letters, so no name would be found in it.
func textToRead(of file: String, in folder: String) throws -> (text: String, bytes: Data) {
  let path = URL(fileURLWithPath: file.hasPrefix("/") ? file : "\(folder)/\(file)").standardized
    .path
  func refused(_ what: String) -> Refused {
    Refused(
      "--text takes a regular file that holds the text, and \(path) \(what): give the text's file, by its path from "
        + "the folder it runs in or from /, and run it again")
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
        + "writes a zero between a name's letters): write the text in UTF-8 and run it again")
  }
  return (String(decoding: bytes, as: UTF8.self), bytes)
}

/// The mending of what a push would publish, as its refusal tells it: no commit pushed may name it, a later one that
/// takes the name out publishing the earlier still.
private let commitMended =
  "a file not yet committed is reworded before its commit, and a commit before the push, by git commit --amend for "
  + "HEAD and git rebase's edit or reword for an older one"

/// The mending of a text, as its refusal tells it.
private let textMended = "a text is reworded before it is published, and read again"

/// What is looked for in the words of a public repository, or why nothing is.
enum PrivateNamesLookedFor {
  case nothing(why: String)
  /// `ordinary` are those of `names` that origin's tree holds, taken as words of the repository's own and not looked for.
  case names(repository: String, names: NamesOfPrivateRepositories, ordinary: [String])
}

/// `place` names the words for what is thrown, and `offGitHub` is nil where a repository whose origin is off GitHub has
/// nothing looked for, else the fix of its refusal. Throws `NotJudged` where the names, or the words origin's tree holds,
/// are not known.
func privateNamesLookedFor(
  in place: String, goesTo: String, offGitHub: String?, repository: String,
  privateRepositories listed: () throws -> [PrivateRepository]
) throws -> PrivateNamesLookedFor {
  try refuseABareRepositoryThatDoesNotSayWhatOriginHolds(repository, goesTo: goesTo)
  let (name, names): (String, NamesOfPrivateRepositories)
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
  case .sought(let own, let sought): (name, names) = (own, sought)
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
  let ordinary = try wordsStanding(in: published, among: names.all, repository: repository)
  return .names(repository: name, names: names, ordinary: ordinary.sorted())
}

/// A commit or a text read for keys, then for the names, as `privateNamesMain` says: `named` names it, `read` says how much was read of it (the
/// bytes of a file, the files of a commit whose lines were not), a name found is told as `<place>:<line>: <name>`, as a compiler tells a place, and `mended` is how
/// it is reworded, `mendedOfAKey` too where it is read for a key, nil where origin holds it already. Given is what is said where none is found.
private func refuseKeysAndPrivateNames(
  at named: String, read: String, goesTo: String, mended: String, offGitHub: String?,
  repository: String, privateRepositories listed: () throws -> [PrivateRepository],
  placesOfKeys keys: [String], inPlaintext: [String] = [], mendedOfAKey: String?,
  placesOfNames: (Set<String>) throws -> [String]
) throws -> String {
  guard inPlaintext.isEmpty, keys.isEmpty else {
    throw KeyFound(
      description: refusal(ofKeysAt: keys, inPlaintext: inPlaintext, mended: mendedOfAKey))
  }
  let place = named + read
  let looked: PrivateNamesLookedFor
  do {
    looked = try privateNamesLookedFor(
      in: place, goesTo: goesTo, offGitHub: offGitHub, repository: repository,
      privateRepositories: listed)
  } catch let notJudged as NotJudged {
    throw NotJudged(description: "\(place) \(saidThatNoKeyIsHeld); \(notJudged)")
  } catch let refused as Refused {
    throw Refused("\(place) \(saidThatNoKeyIsHeld); \(refused)", end: refused.end)
  }
  switch looked {
  case .nothing(let why):
    return
      "\(place) \(saidThatNoKeyIsHeld); no private repository's name was looked for in it, as \(why)"
  case .names(let name, let names, let ordinary):
    let found = try placesOfNames(names.without(ordinary).all)
    guard found.isEmpty else {
      throw PrivateNameFound(
        description: found.joined(separator: "\n") + "\n" + names.saidOfTheFormer(in: found)
          + namedPrivately(name, mended: mended))
    }
    return
      "\(place) \(saidThatNoKeyIsHeld) and names \(names.saidThatNoneIsNamed)" + butFor(ordinary)
      + saidOfNamesThatMayBeSaid(names.mayBeSaid)
  }
}

/// What is said of each place of a key, and how it is mended, nil in a commit that origin holds already, which no
/// rewording takes back: nothing here is a word of a key.
/// Both where both are found, as what mends the one leaves the other.
private func refusal(ofKeysAt keys: [String], inPlaintext: [String], mended: String?) -> String {
  ((inPlaintext.isEmpty ? [] : [refusal(ofPlaintextAt: inPlaintext)])
    + (keys.isEmpty ? [] : [refusal(ofKeysAt: keys, mended: mended)])).joined(separator: "\n")
}

private func refusal(ofKeysAt places: [String], mended: String?) -> String {
  let notUndone = "is revoked with its maker"
  return places.joined(separator: "\n")
    + "\neach place above holds a key that gives access to a service, which whoever may "
    + "read the repository or the text, now or later, may use: "
    + (mended.map { "take it out before it is published: \($0)" }
      ?? "origin holds the commit already, so the key \(notUndone), as taking it out of the files or the history does "
      + "not undo that it was read")
    + "; a program is given its key by its environment, or from a file that git ignores or encrypts; a test puts a "
    + "made-up one together from two pieces as it runs, so that no whole one stands in its file; "
    + (mended == nil
      ? ""
      : "a key that was pushed before, or shown anywhere else, \(notUndone) too, as taking it out of the history does "
        + "not undo that it was read; ")
    + "private repositories' names are looked for once no key is found"
}

/// `one-gate private-names`' exit status when what it reads holds a key, or a commit a file of git-crypt's in plaintext, apart from `privateNameFound`, whose caller takes
/// the words after a place for a name to replace, and from every other status of OneGate's.
let keyFound: Int32 = 66

struct KeyFound: Error, CustomStringConvertible {
  let description: String
}

/// `one-gate private-names`' exit status when the words it reads name a private repository, apart from 1, any other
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
  case sought(repository: String, names: NamesOfPrivateRepositories)
}

/// Throws where a signal ended what it asked: that is no answer that origin is elsewhere, which would pass. Throws too
/// where a private repository's description is one that `formerNames` refuses, as a name meant there would pass.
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
  if let itself = try privateRepository(named: name, among: privateRepositories) {
    return .notNeeded(itself.said(of: name))
  }
  return .sought(repository: name, names: try .init(of: privateRepositories))
}

/// Why nothing is looked for in a repository off GitHub, where its words are passed.
private let originOffGitHub = "origin is no repository on GitHub"

private func namedPrivately(_ repository: String, mended: String) -> String {
  "each place above names a private repository of the owner's, which \(repository), a public one, must not: say "
    + "what it is in general words (an app, a user's report, a server); \(mended); a word that is said here as an "
    + "ordinary one may stand once the private repository's owner lets its name be said, which is the owner's to decide: "
    + "gh repo edit <owner>/<name> --add-topic \(topicOfANameThatMayBeSaid)"
}

func butFor(_ ordinary: [String]) -> String {
  ordinary.isEmpty
    ? ""
    : ", but for \(ordinary.joined(separator: " ")), taken as words of the repository's own as origin's tree "
      + "holds them: one that names the private repository there is mended in the tree"
}

func saidOfNamesThatMayBeSaid(_ names: [String]) -> String {
  names.isEmpty
    ? ""
    : "; not counted: \(names.joined(separator: " ")), which may be said, by the topic \(topicOfANameThatMayBeSaid) of "
      + "the repository on GitHub"
}

/// The topic, on GitHub, of a private repository whose names, now and before, may stand in a public one, for its owner to
/// decide.
let topicOfANameThatMayBeSaid = "name-may-be-said"

/// gh's exit status where a command needs a login and there is none, and for nothing else (`gh help exit-codes`).
private let ghIsNotSignedIn = End.exited(4)

/// Each private repository the user gh is logged in as can see, of every owner; a network that stalls ends it in
/// seconds, as each run asks it. That gh is not signed in is said in words of our own: gh's are advice, of several lines
/// for a workflow, which a run that goes on would seem to order. What else gh ends with is told by its words.
package func privateRepositoriesGitHubGives() throws -> [PrivateRepository] {
  guard (try? programOnPath("gh")) != nil else {
    throw Refused("this machine has no gh, which asks GitHub for them")
  }
  let listed: String
  do {
    listed = try answer(
      [
        "gh", "api", "--paginate", "user/repos?visibility=private&per_page=100", "--jq",
        ".[] | [.full_name, .description] + .topics | @tsv",
      ],
      stoppingAfter: 30)
  } catch let refused as Refused where refused.end == ghIsNotSignedIn {
    throw Refused("gh is not signed in here (gh auth status tells of it)", end: refused.end)
  }
  return listed.split(separator: "\n").map { privateRepository(listedAs: $0) }
}

/// A line of jq's `@tsv`: the name, the description, empty where it is null, then each topic.
func privateRepository(listedAs line: Substring) -> PrivateRepository {
  let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
  // @tsv writes these four as a backslash and a letter
  let written: [Character: String] = ["t": "\t", "n": "\n", "r": "\r", "\\": "\\"]
  let description = (fields.dropFirst().first ?? "").replacing(/\\([tnr\\])/) {
    written[$0.output.1.first ?? "\\"] ?? ""
  }
  return PrivateRepository(
    fields[0], description: description,
    nameMayBeSaid: fields.dropFirst(2).contains(topicOfANameThatMayBeSaid))
}

/// What `keysAndPrivateNamesUnpublished` found.
struct FoundUnpublished {
  /// Each place of a key, as `<place>: <kind>`.
  var keys: [String] = []
  /// The files that the commits give to git-crypt.
  var ofGitCrypt = FilesOfGitCrypt()
  /// Each place of a name, as `<place>: <name>`.
  var found: [String] = []
  /// Those of the names that origin's tree holds, which are not looked for.
  let ordinary: [String]
  /// How many files were read by their path alone, as git takes them for binary; one that several commits change is one.
  var binaryFiles = 0
}

/// The keys, and each of `names`, in what a push to origin would publish: in each commit origin lacks, its message, the
/// paths of the files it adds and the lines it adds, then in what is not yet committed. Each is read from git once, and
/// one commit is held at a time, as a first push publishes a whole history. Nil where origin has no branch of HEAD's
/// history fetched.
func keysAndPrivateNamesUnpublished(repository: String, names: Set<String>) throws
  -> FoundUnpublished?
{
  guard let published = try publishedBranch(of: repository),
    let commits = try unpublishedCommits(repository: repository)
  else { return nil }
  let ordinary = try wordsStanding(in: published, among: names, repository: repository)
  let sought = names.subtracting(ordinary)
  var all = FoundUnpublished(ordinary: ordinary.sorted())
  all.ofGitCrypt = try filesOfGitCrypt(committedBy: commits, repository: repository)
  var binary: Set<String> = []
  func look(in read: TextsRead) {
    all.keys += placesOfKeys(in: read.texts)
    all.found += placesOfPrivateNames(in: read.texts, among: sought)
    binary.formUnion(read.binary)
  }
  for commit in commits {
    let short = try answer(git(["rev-parse", "--short", commit]), in: repository)
    look(in: try textsAdded(by: commit, short: short, repository: repository))
  }
  let head = try headOrNoFile(of: repository)
  let paths = try answer(git(["diff"] + addedPathsWords + [head]), in: repository)
  let changed = try added(in: answer(git(["diff"] + patchWords + [head]), in: repository))
  look(in: (texts(paths: paths, lines: changed.lines, commit: nil), changed.binary))
  let untracked = try untrackedPublished(in: repository)
  look(
    in: (
      texts(
        paths: untracked.paths.joined(separator: "\0"), lines: untracked.added.lines, commit: nil),
      untracked.added.binary
    ))
  all.binaryFiles = binary.count
  return all
}

/// What a push would publish of the files git does not track yet: each one's path, and the lines a patch gives of
/// them, as `added(in:)` reads a commit's. git itself shows them, as new files of a scratch
/// index of their own (`git add --intent-to-add`), so each is text or binary by `gitJudgesWhatIsText`, read through
/// its attributes (working-tree-encoding) as git would commit it, and found by its path's bytes, which may be no UTF-8.
/// A folder git lists with a / at its end is a repository of its own, whose path alone is read: git adds none that
/// has no commit. A file removed between git's listing and its adding (an editor's swap file) ends the check with
/// git's error naming it, and the check is run again.
private func untrackedPublished(in repository: String) throws -> (paths: [String], added: Added) {
  try inFolder { scratch in
    let (listed, index) = ("\(scratch)/listed", "\(scratch)/index")
    try write(
      whatIsPrintedBy: git(["ls-files", "-z", "--others", "--exclude-standard"]), to: listed,
      in: repository)
    let paths = try Data(contentsOf: URL(fileURLWithPath: listed)).split(separator: 0)
    let named = paths.map { String(decoding: $0, as: UTF8.self) }
    let files = paths.filter { $0.last != UInt8(ascii: "/") }
    guard !files.isEmpty else { return (named, ([], [])) }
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

/// Where `one-gate test-main` fetches origin's main in a clone, leaving origin/main to the agents to move: what it holds
/// is origin's though origin/main lags.
package let backgroundsMain = "refs/one-gate/background"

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

/// The tree that holds no file, which git knows in every repository, by the id it has in this one: that of SHA-256 ids has
/// another than that of SHA-1's.
func emptyTree(in repository: String) throws -> String {
  try answer(git(["hash-object", "-t", "tree", "/dev/null"]), in: repository)
    .trimmingCharacters(in: .newlines)
}

/// What the files not yet committed are held against: HEAD, or `emptyTree` in a repository whose first commit is not
/// made yet. The ref alone is asked for and no object: a commit git cannot read is HEAD all the same, and the command that
/// is given it refuses it by git's own words.
func headOrNoFile(of repository: String) throws -> String {
  try holds("HEAD", in: repository, asking: "whether \(repository) has a commit yet")
    ? "HEAD" : emptyTree(in: repository)
}

/// Whether a repository has the ref, or the one it links to, as HEAD does to a branch: false where that one is not there,
/// and refused where git cannot tell, as `question` is not known then. `git rev-parse` ends with 1 and without a word for a
/// ref that is not there and also for one it cannot read (a file emptied by a full disk, or that it may not open), so
/// whether it is there is asked by itself: `git show-ref --exists` ends with 2 for one that is not, and for that alone. It
/// is asked of the ref that is meant (`refMeant`), as a link to one that is gone is there itself.
private func holds(_ ref: String, in repository: String, asking question: String) throws -> Bool {
  func notKnown(asOf unread: String, _ why: Refused) -> Refused {
    Refused("\(question) is not known, as git cannot read \(unread): \(why)", end: why.end)
  }
  let commit = try answerWhereItPasses(
    git(["rev-parse", "--verify", "--quiet", ref]), in: repository,
    refused: { if $0.end != .exited(1) { throw notKnown(asOf: ref, $0) } })
  if commit != nil { return true }
  let meant = try refMeant(by: ref, in: repository)
  let unread = meant == ref ? ref : "\(meant), to which \(ref) links"
  let exists = git(["show-ref", "--exists", meant])
  let isThere = try answerWhereItPasses(
    exists, in: repository,
    refused: { refused in
      if refused.end == .exited(129) {
        throw Refused(
          "\(question) is not known, as git show-ref --exists is of git 2.43 or later, and "
            + "\(try answer(git(["--version"]), in: repository)) answered: install git 2.43 or later here"
        )
      }
      if refused.end != .exited(2) { throw notKnown(asOf: unread, refused) }
    })
  if isThere == nil { return false }
  throw notKnown(
    asOf: unread,
    Refused("\(named(exists)) ends with 0, as it is there, and git gives no commit of it"))
}

/// The ref that `ref` links to, or itself where it is no link. git follows a link to its last ref where it can read that,
/// even one that is not there; of one to a ref it cannot read it names the first alone.
private func refMeant(by ref: String, in repository: String) throws -> String {
  for options in [["--quiet"], ["--no-recurse"]] {
    let meant = try answerWhereItPasses(git(["symbolic-ref"] + options + [ref]), in: repository)
    if let meant, !meant.isEmpty { return meant }
  }
  return ref
}

/// origin's branch that the push goes to: its HEAD's, else main. Where none is fetched origin is asked: one with no
/// branch, as a repository just made has, holds `emptyTree`, as the first push publishes all there is. Nil where it has
/// a branch, which is not fetched, or does not answer.
func publishedBranch(of repository: String) throws -> String? {
  if let fetched = try fetchedOriginBranch(in: repository) { return fetched }
  do {
    let branches = try answer(
      git(["ls-remote", "--heads", "origin"]), in: repository, stoppingAfter: networkBound)
    return branches.isEmpty ? try emptyTree(in: repository) : nil
  } catch let refused as Refused where refused.end != nil {
    // no origin, no network or no right to read it
    return nil
  }
}

/// origin's branch as fetched into origin/…, its HEAD or its main; nil where neither is, as where its HEAD links to a
/// branch that is gone. One that git cannot read is refused: a push from there publishes what no look then read.
private func fetchedOriginBranch(in repository: String) throws -> String? {
  for ref in ["refs/remotes/origin/HEAD", "refs/remotes/origin/main"] {
    let question = "whether origin's branch is fetched into \(repository)"
    if try holds(ref, in: repository, asking: question) { return ref }
  }
  return nil
}

/// origin's branch as `one-gate private-names` reads its words: in a mirror of origin (`isMirror`), which has no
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
  guard try isSetToMirrorOrigin(repository) else { return nil }
  return try answer(
    git(["rev-parse", "--path-format=absolute", "--git-common-dir"]), in: repository)
}

/// Whether a repository is a mirror of origin, as `git clone --mirror` makes one: bare, so no commit is made in it,
/// and fetched with origin's refs as its own (remote.origin.mirror). A checkout so set is none, as its branches hold
/// its own commits.
private func isMirror(_ repository: String) throws -> Bool {
  let isBare = try answerWhereItPasses(
    git(["rev-parse", "--is-bare-repository"]), in: repository)
  return try isBare == "true" && isSetToMirrorOrigin(repository)
}

/// What the repository's config says in remote.origin.mirror.
private func isSetToMirrorOrigin(_ repository: String) throws -> Bool {
  try answerWhereItPasses(
    git(["config", "--type=bool", "--get", "remote.origin.mirror"]), in: repository) == "true"
}

/// Those of `names` that stand as words in the tree of `ref`, in a file or a path: in what git prints of the tree alone,
/// as what it warns of may hold a name too, in a folder's path. Refused where git cannot search the tree, as which names
/// are the repository's own words is not known then.
private func wordsStanding(in ref: String, among names: Set<String>, repository: String) throws
  -> Set<String>
{
  guard !names.isEmpty else { return [] }
  // one alternation, not a pattern a name: git grep -i -F with 46 patterns took 39 s over a tree an alternation reads
  // in under half of one. Without -w, as -w with an alternation tries the longest name at a place alone (kite.js at
  // kite.json) and leaves the line; the lines hold every place a name may stand, and privateNamesIn reads the word
  let alternation = names.sorted().map { name in
    // by scalars, as grep reads the pattern
    name.unicodeScalars.map {
      "\\.[]()*+?{}|^$".unicodeScalars.contains($0) ? "\\\($0)" : "\($0)"
    }.joined()
  }.joined(separator: "|")
  func notSearched(_ refused: Refused) throws -> Refused {
    Refused(
      "which of the private names origin's branch holds already is not known, as \(ref) of \(repository) cannot be "
        + "searched: \(refused)\n\(try mendOfWhatIsLacking(in: repository))", end: refused.end)
  }
  // that each object of the tree is there, as git grep passes over a file whose object is not and ends as it does of the rest
  _ = try answerWhereItPasses(
    git(["rev-list", "--objects", "--no-walk", "--quiet", ref]), in: repository,
    refused: { throw try notSearched($0) })
  let lines = try answerWhereItPasses(
    git(["grep", "-I", "-h", "-i", "-E", "-e", "(\(alternation))", ref]), in: repository,
    refused: { refused in
      // 1 is where no line matches
      if refused.end != .exited(1) { throw try notSearched(refused) }
    })
  let paths = try answer(git(["ls-tree", "-r", "-z", "--name-only", ref]), in: repository)
    .replacingOccurrences(of: "\0", with: "\n")
  return Set(privateNamesIn(paths, among: names)).union(
    privateNamesIn(lines ?? "", among: names))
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

/// What `added(in:)` reads in a patch: the lines, and each file git takes for binary, by the line its part of the patch begins
/// with, but one that is deleted, which publishes nothing.
typealias Added = (
  lines: [(file: String, at: Int, text: String)], binary: Set<String>
)

/// The lines a patch adds, each with its file and line. The patch is read as bytes, split at each LF: a line of a CRLF
/// file keeps its CR, which is of no word, and one that begins with a mark that joins the character before it still
/// begins with `+`. A file's header (`--- a/…`, `+++ b/…`) comes only between its `diff` line and its first `@@` line,
/// so an added line that begins with `++` (`+++…`) is read as a line. A path git quotes (a letter outside ASCII, a
/// quote, a tab) is read back as git has it. A binary file gives no line (`gitJudgesWhatIsText`) and is named by itself.
///
/// A merge's combined diff marks each line with a column a parent, after a hunk header of one `@` more than the
/// parents (`@@@ -<old>,<count> -<old>,<count> +<new>,<count> @@@`): a line is added where every column is `+`, and is
/// the result's (counted for the next line's number) where no column is `-`; a line with `+` in some columns alone is
/// one of a parent's, read in that parent's own commit. A plain patch is the same with one column.
func added(in patch: String) throws -> Added {
  let (plus, space) = (UInt8(ascii: "+"), UInt8(ascii: " "))
  var file = ""
  var inHunk = false
  // one a parent: a combined diff's hunk header has one @ more than its parents
  var columns = 1
  var line = 0
  var lines: [(file: String, at: Int, text: String)] = []
  var binary: Set<String> = []
  var (header, isDeleted) = ("", false)
  for bytes in patch.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false) {
    if bytes.starts(with: "diff ".utf8) {
      (file, inHunk) = ("", false)
      (header, isDeleted) = (String(decoding: bytes, as: UTF8.self), false)
    } else if !inHunk, bytes.starts(with: "deleted file mode ".utf8) {
      isDeleted = true
    } else if !inHunk, !isDeleted, bytes.starts(with: "Binary files ".utf8) {
      // "Binary files a/x and b/x differ", and of a merge "Binary files differ"
      binary.insert(header)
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
        // what git writes after the header's own end is a line of the file, cut, which may be a part of a key
        let words = header.split(separator: " ", omittingEmptySubsequences: false)
        let end = words.dropFirst().firstIndex { $0.hasPrefix("@@") } ?? 0
        throw Refused(
          "the look for keys and private names read a hunk header with no +<line>,<count> it could read in \(file): "
            + "\(words[...end].joined(separator: " ")); this is a fault of OneGate's, as git writes one in each "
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
  return (lines, binary)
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

/// What a word that stands between hyphens is read as, `kite` in `--kite`.
private func withoutHyphensAtItsEnds(_ word: Substring) -> Substring {
  let begun = word.drop(while: { $0 == "-" })
  guard let last = begun.lastIndex(where: { $0 != "-" }) else { return begun }
  return begun[...last]
}

/// `name` as `placesOfPrivateNames` reads it where a text holds it, each of its words between dots without the hyphens at
/// its ends: looked for with them, `kite-` would be found nowhere. One of nothing but hyphens and dots stays as it is, and
/// is found nowhere, as what is left of it stands wherever two dots do.
func asReadInAText(_ name: some StringProtocol) -> String {
  let read = String(name).split(separator: ".", omittingEmptySubsequences: false)
    .map(withoutHyphensAtItsEnds).joined(separator: ".")
  return read.allSatisfy { $0 == "." } ? String(name) : read
}

/// Each place where `privateNamesIn` finds one. Two may share a word, as those of `kite` and of `kite.js`.
func placesOfPrivateNames(in text: String, among names: Set<String>) -> [(
  name: String, range: Range<String.Index>
)] {
  var found: [(name: String, range: Range<String.Index>)] = []
  let mostWords = 1 + (names.map { $0.count(where: { $0 == "." }) }.max() ?? 0)
  func isOfARun(_ character: Character) -> Bool { isOfAWord(character) || character == "." }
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
