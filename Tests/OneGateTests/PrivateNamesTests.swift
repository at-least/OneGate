import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// A name stands as a word of its own, in any case: beside a path's slash, an apostrophe or a dot, and not inside a
/// longer word or a longer name joined by a hyphen.
@Test(
  arguments: [
    ("as kite's report says", ["kite"]), ("relativePath = \"../../kite/swift\";", ["kite"]),
    ("Kite[812:9931] [xpc]", ["kite"]), ("see kite.md and KITE", ["kite"]),
    ("kites and kiteboard", []), ("kite-pond and pond", ["kite-pond", "pond"]),
    ("--kite", ["kite"]), ("nothing here", []),
  ] as [(String, [String])])
func aPrivateNameIsFoundAsAWordOfItsOwn(text: String, found: [String]) {
  #expect(privateNamesIn(text, among: ["kite", "pond", "kite-pond"]) == found)
}

/// What a push would publish, each commit origin lacks with its message and the lines it adds, and what is not yet
/// committed, is read for the names; a name that stands in origin's tree already is a word of the repository's own.
@Test func aPrivateNameInWhatAPushWouldPublishIsFoundAndOneOriginHoldsIsNot() throws {
  try inRepository(["README.md": "a tool, with a lens\n"]) { folder in
    let origin = "\(folder)/../origin.git"
    try git(["clone", "--quiet", "--bare", folder, origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    let names: Set = ["kite", "pond", "lens", "reed"]
    let none = try #require(try privateNamesUnpublished(repository: folder, names: names))
    #expect(none.found == [])
    #expect(none.ordinary == ["lens"])

    try write(
      ["Tests/A.swift": "// one line\n// as kite's report says\n", "reed/B.swift": "// none\n"],
      in: folder)
    try commit("Read the lens of reed", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["README.md": "a tool, with a lens\nand Pond's way\n"], in: folder)
    try write(["notes/new.md": "of no name\n"], in: folder)
    try write(["kite/x.txt": "x\n"], in: folder)
    #expect(
      try privateNamesUnpublished(repository: folder, names: names)?.found == [
        "commit \(tip)'s message: reed", "commit \(tip), reed/B.swift, its path: reed",
        "commit \(tip), Tests/A.swift:2: kite",
        "README.md:2, not committed: pond", "kite/x.txt, not committed, its path: kite",
      ])

    try commit("Written", in: folder)
    try git(["push", "--quiet", "origin", "main"], in: folder)
    #expect(try privateNamesUnpublished(repository: folder, names: names)?.found == [])
  }
}

/// A repository with no origin publishes nothing a push could read.
@Test func aRepositoryWithNoOriginHasNothingUnpublishedToRead() throws {
  try inRepository(["README.md": "of kite\n"]) { folder in
    let found = try privateNamesUnpublished(repository: folder, names: ["kite"])
    #expect(found == nil)
  }
}

/// GitHub names a repository by its origin's URL, by ssh or https, with .git or without.
@Test(
  arguments: [
    ("git@github.com:owner/tool.git", "owner/tool"),
    ("https://github.com/owner/tool", "owner/tool"),
    ("https://github.com/owner/tool.git", "owner/tool"),
    ("ssh://git@github.com/owner/tool.git", "owner/tool"),
    ("git@gitlab.com:owner/tool.git", nil), ("/srv/tool.git", nil),
  ] as [(String, String?)])
func aGitHubRepositoryIsNamedByItsOrigin(url: String, name: String?) {
  #expect(gitHubName(ofOrigin: url) == name)
}

/// What the check said and what it refused, run on a repository whose origin is `url`, with `listed` as GitHub's
/// answer.
private func checked(
  origin url: String?, fetched: Bool = true, adding text: String = "of nothing\n",
  listed: @escaping () throws -> [String] = { ["owner/kite", "other/reed"] }
) throws -> (said: [Line], refused: String?) {
  try inRepository(["README.md": "a tool, with reed\n"]) { folder in
    if let url { try git(["remote", "add", "origin", url], in: folder) }
    if fetched { try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder) }
    try write(["notes.md": text], in: folder)
    var said: [Line] = []
    do {
      try refuseNamesOfPrivateRepositories(
        repository: folder, say: { said.append($0) }, privateRepositories: listed)
      return (said, nil)
    } catch let refused as Refused {
      return (said, refused.description)
    }
  }
}

/// A public repository on GitHub is refused a private one's name, of any owner GitHub gives, in what a push would
/// publish, and is told the names its own tree holds, which are not looked for.
@Test func aPublicRepositoryIsRefusedAPrivateOnesNameAndToldOfThoseItsTreeHolds() throws {
  let refused = try checked(
    origin: "git@github.com:owner/tool.git", adding: "as kite's report says\n")
  #expect(
    refused.refused
      == "notes.md:1, not committed: kite\neach place above names a private repository of the owner's, which owner/tool, a public one, must not: say "
      + "what it is in general words (an app, a user's report, a server); a message is reworded before the push, by "
      + "git commit --amend for HEAD's and git rebase's reword for an older one's")
  let passed = try checked(origin: "git@github.com:owner/tool.git")
  #expect(passed.refused == nil)
  guard case .passed(let line)? = passed.said.first, passed.said.count == 1 else {
    Issue.record("one passed line was wanted: \(passed.said)")
    return
  }
  #expect(
    line.hasPrefix(
      "gate: what a push would publish names none of the 2 private repositories GitHub gave, but for reed, taken as "
        + "words of the repository's own as origin's tree holds them"), "\(line)")
}

/// Where the names cannot be had or need not be looked for, the check says why and passes.
@Test(
  arguments: [
    ("/srv/tool.git", true, "origin is no repository on GitHub"),
    ("git@github.com:owner/kite.git", true, "owner/kite is private itself"),
    (
      "git@github.com:owner/tool.git", false,
      "origin's branch is not fetched, so what a push would publish is not known"
    ),
  ] as [(String, Bool, String)])
func theCheckSaysWhyItLookedForNoName(origin: String, fetched: Bool, why: String) throws {
  let result = try checked(origin: origin, fetched: fetched, adding: "of kite\n")
  #expect(result.refused == nil)
  #expect(result.said == [.passed("gate: no private repository's name was looked for, as \(why)")])
}

/// GitHub's machines' token lists no private repository: the check says what gh said and passes.
@Test func aListGitHubDoesNotGiveIsSaidAndPasses() throws {
  let result = try checked(origin: "git@github.com:owner/tool.git", adding: "of kite\n") {
    throw Refused("gh api ended with exit status 1: Resource not accessible by integration")
  }
  #expect(result.refused == nil)
  #expect(
    result.said == [
      .passed(
        "gate: no private repository's name was looked for, as GitHub did not give them: gh api ended with exit "
          + "status 1: Resource not accessible by integration")
    ])
}

/// A path is read as git has it, whatever the user's git prints: one reached by a rename, one git quotes (a letter
/// outside ASCII, a space), and one with diff.noprefix or diff.mnemonicPrefix set.
@Test func aPathIsReadThroughARenameAQuoteAndTheUsersPrefixes() throws {
  try inRepository(["README.md": "a tool\n", "notes.md": "of nothing\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["config", "diff.noprefix", "true"], in: folder)
    try git(["config", "diff.mnemonicPrefix", "true"], in: folder)
    try git(["mv", "notes.md", "kite.md"], in: folder)
    try write(["新 reed.md": "of nothing\nof pond\n"], in: folder)
    try commit("Moved", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try git(["mv", "README.md", "lens.md"], in: folder)
    let found = try privateNamesUnpublished(
      repository: folder, names: ["kite", "reed", "pond", "lens"])
    #expect(
      found?.found == [
        "commit \(tip), kite.md, its path: kite", "commit \(tip), 新 reed.md, its path: reed",
        "commit \(tip), 新 reed.md:2: pond", "lens.md, not committed, its path: lens",
      ])
  }
}

/// A file changed where origin's tree holds the name in a path publishes no new name: only the path of a file a
/// commit adds is read, and a name a path of origin's tree holds is a word of the repository's own.
@Test func aFileChangedInAFolderOriginsTreeNamesIsNotRefused() throws {
  try inRepository(["Sources/Kite/A.swift": "let a = 1\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(
      ["Sources/Kite/A.swift": "let a = 2\n", "Sources/Kite/B.swift": "let b = 1\n"], in: folder)
    try commit("Changed", in: folder)
    let found = try privateNamesUnpublished(repository: folder, names: ["kite"])
    #expect(found?.found == [])
    #expect(found?.ordinary == ["kite"])
  }
}

/// An untracked file is read a part at a time and only as a file: one that is not text holds no words, and a link is
/// read for its path alone, never followed, as one to a pipe would hold the run for good (git lists no pipe itself).
@Test func anUntrackedFileIsReadAsAFileAndAPipeIsNotOpened() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["a.txt": "one\ntwo\nof kite\n", "b.bin": "of pond\n\u{0}of pond\n"], in: folder)
    try run(["mkfifo", "\(folder)/pipe"])
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/reed.link", withDestinationPath: "\(folder)/pipe")
    // git publishes a link's own text, its target's path, and not what the target holds
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/b.link", withDestinationPath: "a.txt")
    let found = try privateNamesUnpublished(
      repository: folder, names: ["kite", "pond", "reed"])
    #expect(
      found?.found == [
        "a.txt:3, not committed: kite", "reed.link, not committed, its path: reed",
      ])
  }
}

/// dotfiles, a common word GitHub may give as a repository's name, is never looked for.
@Test func theCommonWordThatNamesAPrivateRepositoryIsNotLookedFor() throws {
  let result = try checked(origin: "git@github.com:owner/tool.git", adding: "of the dotfiles\n") {
    ["owner/dotfiles", "owner/kite"]
  }
  #expect(result.refused == nil)
  guard case .passed(let line)? = result.said.first, result.said.count == 1 else {
    Issue.record("one passed line was wanted: \(result.said)")
    return
  }
  #expect(
    line.hasPrefix(
      "gate: what a push would publish names none of the 1 private repositories GitHub gave ("),
    "\(line)")
}

/// What `onegate-private-names --message` said and refused of HEAD's message, and whether it judged.
private func messageChecked(
  _ message: String, origin url: String = "git@github.com:owner/tool.git", fetched: Bool = true,
  listed: @escaping () throws -> [String] = { ["owner/kite", "owner/dotfiles", "other/reed"] }
) throws -> (said: [Line], refused: String?, judged: Bool, commit: String) {
  try inRepository(["README.md": "a tool, with reed\n"]) { folder in
    try git(["remote", "add", "origin", url], in: folder)
    if fetched { try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder) }
    try write(["a.md": "a\n"], in: folder)
    try commit(message, in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    var said: [Line] = []
    do {
      try refusePrivateNamesInTheMessage(
        of: "HEAD", repository: folder, say: { said.append($0) }, privateRepositories: listed)
      return (said, nil, true, tip)
    } catch let found as PrivateNameFound {
      return (said, found.description, true, tip)
    } catch let notJudged as NotJudged {
      return (said, notJudged.description, false, tip)
    }
  }
}

/// One commit's message is read as gate test reads it, for a hook right after the commit: a name is refused, one
/// origin's tree holds and the common word are not, and where nothing need be looked for it passes saying why.
@Test func aCommitsMessageIsRefusedAPrivateRepositorysName() throws {
  let refused = try messageChecked("As kite's report says")
  #expect(refused.judged)
  #expect(
    refused.refused?.hasPrefix(
      "commit \(refused.commit)'s message: kite\neach place above names a private repository of the owner's, "
        + "which owner/tool, a public one, must not") == true, "\(refused)")
  let passed = try messageChecked("Read reed and the dotfiles")
  #expect(passed.refused == nil)
  guard case .passed(let line)? = passed.said.first else {
    Issue.record("a passed line was wanted: \(passed.said)")
    return
  }
  #expect(
    line.contains(
      "'s message names none of the 2 private repositories GitHub gave, but for reed, taken as words of the "
        + "repository's own as origin's tree holds them: one that names the private repository there is mended in "
        + "the tree"), "\(line)")
  let elsewhere = try messageChecked("As kite says", origin: "/srv/tool.git")
  #expect(elsewhere.refused == nil)
  #expect(elsewhere.said.count == 1)
}

/// Where GitHub gives no list, or origin's branch is not fetched, the message is not judged, which its exit status
/// tells apart from a pass.
@Test func aMessageIsNotJudgedWhereTheNamesOrOriginsWordsAreNotKnown() throws {
  let noList = try messageChecked("As kite says") {
    throw Refused("gh: Requires authentication (HTTP 401)")
  }
  #expect(!noList.judged)
  #expect(
    noList.refused?.contains(
      "'s message, as GitHub did not give them: gh: Requires authentication (HTTP 401)") == true,
    "\(noList)")
  let notFetched = try messageChecked("As kite says", fetched: false)
  #expect(!notFetched.judged)
  #expect(
    notFetched.refused?.contains(
      "as origin's branch is not fetched, so the words its tree holds are not known") == true)
}

/// An untracked file gone by the time it is read (an editor's swap file) publishes nothing; one is read a part at a
/// time, its lines given one by one and a line longer than a part in pieces cut between words, so neither a line nor
/// the file is held whole.
@Test func anUntrackedFileIsReadInPartsAndOneGoneIsPassedOver() throws {
  try inFolder { folder in
    var lines: [(Int, String)] = []
    try linesPublished(of: "\(folder)/gone", part: 4) { lines.append(($0, $1)) }
    #expect(lines.isEmpty)
    try Data("of kite\nab kite-pond cd\nlast".utf8).write(to: URL(fileURLWithPath: "\(folder)/a"))
    try linesPublished(of: "\(folder)/a", part: 4) { lines.append(($0, $1)) }
    let found = lines.flatMap { line in
      privateNamesIn(line.1, among: ["kite", "kite-pond", "last"]).map { "\(line.0): \($0)" }
    }
    #expect(found == ["1: kite", "2: kite-pond", "3: last"])
    #expect(lines.filter { $0.0 == 2 }.count > 1, "\(lines)")
  }
}

/// `onegate-private-names --message <commit>` ends as the hook reads it, run from any folder of a checkout: 0 where
/// nothing is found or none need be looked for, 65 for a name found, 1 for other words or no commit, and 69 where
/// GitHub gave no list or origin's branch is not fetched, each said in one `Line` ending with its time.
@Test func onegatePrivateNamesEndsWithAStatusForEachOutcome() throws {
  try inRepository(["README.md": "a tool\n", "docs/a.md": "a\n"]) { folder in
    try git(["remote", "add", "origin", "git@github.com:owner/tool.git"], in: folder)
    try write(["a.md": "a\n"], in: folder)
    try commit("As kite says", in: folder)
    try write(["b.md": "b\n"], in: folder)
    try commit("Of nothing", in: folder)
    // each ending is one line, of the program's name, with how long it took
    func ending(
      _ words: [String], in place: String? = nil,
      listed: @escaping () throws -> [String] = { ["owner/kite"] }
    ) -> Int32 {
      var said: [Line] = []
      let end = privateNamesMain(
        words, in: place ?? "\(folder)/docs", say: { said.append($0) }, privateRepositories: listed)
      let texts = said.map { line in
        switch line {
        case .passed(let text), .failed(let text): text
        }
      }
      #expect(texts.count == 1, "one line: \(texts)")
      #expect(
        texts.allSatisfy { $0.hasPrefix("onegate-private-names: ") }, "the program's name: \(texts)"
      )
      #expect(
        texts.allSatisfy { $0.wholeMatch(of: /(?s).* \([0-9.]+s\)/) != nil }, "its time: \(texts)")
      return end
    }
    #expect(ending(["--message", "HEAD"]) == 69, "origin's branch is not fetched")
    try git(["update-ref", "refs/remotes/origin/main", "HEAD~2"], in: folder)
    #expect(ending(["--message", "HEAD~1"]) == 65, "a name found")
    #expect(ending(["--message", "HEAD"]) == 0, "none found")
    #expect(ending(["--message", "nowhere"]) == 1, "no commit")
    #expect(ending(["HEAD"]) == 1, "other words")
    #expect(try inFolder { ending(["--message", "HEAD"], in: $0) } == 1, "no checkout")
    let outside = try inFolder { nowhere in
      var said: [Line] = []
      _ = privateNamesMain(["--message", "HEAD"], in: nowhere, say: { said.append($0) })
      return said
    }
    #expect(
      "\(outside)".contains("run onegate-private-names inside the checkout of the commit"),
      "\(outside)")
    #expect(ending(["--message", "HEAD~1"]) { throw Refused("gh: no network") } == 69, "no list")
    #expect(
      ending(["--message", "HEAD~1"]) { ["owner/kite", "owner/tool"] } == 0, "private itself")
    try git(["remote", "set-url", "origin", "/srv/tool.git"], in: folder)
    #expect(ending(["--message", "HEAD~1"]) == 0, "origin is not on GitHub")
  }
}

/// A line longer than a part is cut at any character that ends a word, inside ASCII or out of it; a word longer than
/// GitHub's longest repository name is no name, so it is passed over and never held whole, nor read as a name it ends
/// with.
@Test func aLongLineIsCutBetweenWordsOfAnyScriptAndALongWordIsPassedOver() throws {
  try inFolder { folder in
    let long = String(repeating: "x", count: 300)
    let text = "ab\u{3000}kite\u{3000}cd\n\(long)kite \(long) pond\n"
    try Data(text.utf8).write(to: URL(fileURLWithPath: "\(folder)/a"))
    var lines: [(Int, String)] = []
    try linesPublished(of: "\(folder)/a", part: 4) { lines.append(($0, $1)) }
    let found = lines.flatMap { line in
      privateNamesIn(line.1, among: ["kite", "pond"]).map { "\(line.0): \($0)" }
    }
    #expect(found == ["1: kite", "2: pond"])
    #expect(lines.filter { $0.0 == 1 }.count > 1, "\(lines)")
    #expect(lines.allSatisfy { $0.1.utf8.count <= 110 }, "\(lines.map { ($0.0, $0.1.utf8.count) })")
  }
}

/// A name another name extends across a dot (kite, kite.js) is still found as a word of origin's tree where the
/// longer one runs on into a longer word: a single alternation with git grep -w took the longer at kite.json, found
/// it no word, and left the line.
@Test func aNameAnotherExtendsIsFoundInOriginsTree() throws {
  try inRepository(["README.md": "Reads kite.json at start.\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    let found = try privateNamesUnpublished(repository: folder, names: ["kite", "kite.js"])
    #expect(found?.ordinary == ["kite"])
  }
}

/// An added line that begins with `++` is a line of the file, not a file's header: a patch shows it as `+++…`, and it
/// is read for the names, with its file and its number, as are the lines after it.
@Test func anAddedLineThatBeginsWithPlusesIsReadAsALine() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["a.md": "one\n++ kite\nof pond\n"], in: folder)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["README.md": "a tool\n++ reed\n"], in: folder)
    let found = try privateNamesUnpublished(repository: folder, names: ["kite", "pond", "reed"])
    #expect(
      found?.found == [
        "commit \(tip), a.md:2: kite", "commit \(tip), a.md:3: pond",
        "README.md:2, not committed: reed",
      ])
  }
}

/// The path of a file added with no line, empty or not text, is read as any added file's: git's patch gives it no
/// `+++` header.
@Test func thePathOfAnAddedFileOfNoLineIsRead() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["kite.md": "", "docs/pond.png": "\u{0}\u{1}"], in: folder)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["reed.md": ""], in: folder)
    try git(["add", "reed.md"], in: folder)
    let found = try privateNamesUnpublished(repository: folder, names: ["kite", "pond", "reed"])
    #expect(
      found?.found == [
        "commit \(tip), docs/pond.png, its path: pond", "commit \(tip), kite.md, its path: kite",
        "reed.md, not committed, its path: reed",
      ])
  }
}

/// A long line of bytes that are no UTF-8 (a file in Latin-1) is read as text with each such byte replaced, and cut
/// between words as any long line: those bytes never move the cut.
@Test func aLongLineOfBytesThatAreNoUTF8IsReadAndCut() throws {
  try inFolder { folder in
    let bytes =
      Data([0xE9, 0xE9, 0xE9, 0xE9, 0xE9]) + Data(" kite caf".utf8) + Data([0xE9])
      + Data(" pond\n".utf8)
    try bytes.write(to: URL(fileURLWithPath: "\(folder)/a"))
    var lines: [(Int, String)] = []
    try linesPublished(of: "\(folder)/a", part: 4) { lines.append(($0, $1)) }
    let found = lines.flatMap { line in
      privateNamesIn(line.1, among: ["kite", "pond"]).map { "\(line.0): \($0)" }
    }
    #expect(found == ["1: kite", "1: pond"])
  }
}

/// A file whose lines end with CRLF is read line by line as any other, and the file after it keeps its own place.
@Test func aFileOfCRLFLinesIsReadLineByLine() throws {
  // git keeps the CRs, whatever core.autocrlf the user has
  try inRepository([".gitattributes": "*.txt -text\n", "a.txt": "one\r\ntwo\r\n", "b.txt": "one\n"])
  {
    folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["a.txt": "one\r\nof kite\r\n", "b.txt": "one\nof pond\n"], in: folder)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["a.txt": "of reed\r\nof kite\r\n"], in: folder)
    let found = try privateNamesUnpublished(repository: folder, names: ["kite", "pond", "reed"])
    #expect(
      found?.found == [
        "commit \(tip), a.txt:2: kite", "commit \(tip), b.txt:2: pond",
        "a.txt:1, not committed: reed",
      ])
  }
}

/// An added line that begins with a mark joined to the character before it is read as any other.
@Test func anAddedLineThatBeginsWithAJoiningMarkIsRead() throws {
  try inRepository(["README.md": "a tool\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(["README.md": "a tool\n\u{301}kite\nof pond\n"], in: folder)
    let found = try privateNamesUnpublished(repository: folder, names: ["kite", "pond"])
    #expect(
      found?.found == ["README.md:2, not committed: kite", "README.md:3, not committed: pond"])
  }
}

/// Every line a commit or a change adds is read, whatever git shows of its file: one `.gitattributes` calls binary,
/// one with a zero past its first 8000 bytes and one with a zero in them alike, as each is published all the same; a
/// file whose bytes on disk are not what git commits (UTF-16 by working-tree-encoding) is read as git commits it.
@Test func everyLineAddedIsReadWhateverGitShowsOfItsFile() throws {
  let late = String(repeating: "x", count: 9000) + "\u{0}\n"
  try inRepository([
    "README.md": "a tool\n",
    ".gitattributes": "*.dat binary\n*.log -diff\n*.u16 working-tree-encoding=UTF-16LE\n",
    "e.bin": "\u{0}\none\n",
  ]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try write(
      [
        "a.dat": "of kite\n", "b.log": "of pond\n", "c.bin": "\u{0}of reed\n",
        "d.txt": late + "of lens\n",
        "e.bin": "\u{0}\none\nof reed\n",
      ], in: folder)
    try commit("Written", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try write(["d.txt": late + "of lens\nof kite\n"], in: folder)
    // UTF-16 on disk, which git commits as UTF-8
    let utf16 = try #require("of pond\n".data(using: .utf16LittleEndian))
    try utf16.write(to: URL(fileURLWithPath: "\(folder)/f.u16"))
    try git(["add", "f.u16"], in: folder)
    try (utf16 + #require("of lens\n".data(using: .utf16LittleEndian))).write(
      to: URL(fileURLWithPath: "\(folder)/f.u16"))
    let found = try privateNamesUnpublished(
      repository: folder, names: ["kite", "pond", "reed", "lens"])
    #expect(
      found?.found == [
        "commit \(tip), a.dat:1: kite", "commit \(tip), b.log:1: pond",
        "commit \(tip), c.bin:1: reed",
        "commit \(tip), d.txt:2: lens", "commit \(tip), e.bin:3: reed",
        "d.txt:3, not committed: kite",
        "f.u16:1, not committed: pond", "f.u16:2, not committed: lens",
      ])
  }
}

/// A merge is read for what it adds to every parent, each line with its own place: a line or a file of one parent's
/// is read in that parent's own commit, where it is not yet published.
@Test func aMergeIsReadForWhatItAddsToEveryParent() throws {
  try inRepository(["a.md": "one\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "-b", "side"], in: folder)
    try write(["a.md": "one\ntwo\n"], in: folder)
    try commit("Side", in: folder)
    try git(["checkout", "--quiet", "main"], in: folder)
    try write(["a.md": "zero\none\n"], in: folder)
    try commit("Main", in: folder)
    try git(["merge", "--quiet", "--no-ff", "--no-commit", "side"], in: folder)
    try write(["a.md": "zero\none\ntwo\nof kite\n", "pond/e.md": ""], in: folder)
    try commit("Merged", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    let found = try privateNamesUnpublished(repository: folder, names: ["kite", "pond"])
    #expect(
      found?.found == ["commit \(tip), pond/e.md, its path: pond", "commit \(tip), a.md:4: kite"])
  }
}

/// A merge of a branch origin holds publishes nothing of that branch's: its lines and files are not read again in the
/// merge, as they would be in what the merge adds to its first parent.
@Test func aMergeOfABranchOriginHoldsIsNotReadForThatBranchsLines() throws {
  try inRepository(["a.md": "one\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "-b", "other"], in: folder)
    try write(["a.md": "one\nof kite\n", "reed/b.md": "x\n"], in: folder)
    try commit("Other", in: folder)
    try git(["update-ref", "refs/remotes/origin/other", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "main"], in: folder)
    try write(["a.md": "zero\none\n"], in: folder)
    try commit("Main", in: folder)
    try git(["merge", "--quiet", "--no-ff", "--no-edit", "other"], in: folder)
    let found = try privateNamesUnpublished(repository: folder, names: ["kite", "reed"])
    #expect(found?.found == [])
  }
}

/// A merge of three parents or more (an octopus) is read for what it adds to every parent, each line with its own
/// place, and each parent's lines once, in that parent's own commit.
@Test func anOctopusMergeIsReadForWhatItAddsToEveryParent() throws {
  try inRepository(["a.md": "one\ntwo\nthree\n"]) { folder in
    try git(["update-ref", "refs/remotes/origin/main", "HEAD"], in: folder)
    try git(["checkout", "--quiet", "-b", "first"], in: folder)
    try write(["a.md": "one kite\ntwo\nthree\n"], in: folder)
    try commit("First", in: folder)
    let first = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try git(["checkout", "--quiet", "main"], in: folder)
    try git(["checkout", "--quiet", "-b", "second"], in: folder)
    try write(["a.md": "one\ntwo\nthree\nof pond\n"], in: folder)
    try commit("Second", in: folder)
    let second = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    try git(["checkout", "--quiet", "main"], in: folder)
    try git(["merge", "--quiet", "--no-commit", "first", "second"], in: folder)
    try write(["a.md": "one kite\ntwo\nof lens\nthree\nof pond\n"], in: folder)
    try commit("Merged", in: folder)
    let tip = String(try gitAnswer(["rev-parse", "--short", "HEAD"], in: folder))
    let found = try privateNamesUnpublished(
      repository: folder, names: ["kite", "pond", "lens"])
    #expect(
      Set(found?.found ?? []) == [
        "commit \(first), a.md:1: kite", "commit \(second), a.md:4: pond",
        "commit \(tip), a.md:3: lens",
      ])
    #expect(found?.found.count == 3)
  }
}

/// A hunk header git would never write, with no `+<line>` to read, is refused, naming the header, rather than read with
/// the line numbers of the hunk before it.
@Test func aHunkHeaderWithNoLineToReadIsRefused() throws {
  let patch = "diff --git a/x.md b/x.md\n--- a/x.md\n+++ b/x.md\n@@ -1 @@\n+of kite\n"
  let refusal = #expect(throws: Refused.self) { try added(in: patch) }
  #expect(refusal?.description.contains("in x.md: @@ -1 @@;") == true)
}
