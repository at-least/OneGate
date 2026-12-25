import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func manifest(takingWordsIn words: String, tools: String = "6.2", note: String = "")
  -> String
{
  """
  // swift-tools-version: \(tools)
  import PackageDescription

  let package = Package(
    name: "P", dependencies: [.package(url: "\(words)", from: "1.0.0")],
    targets: [.target(name: "P")])
  // \(note)

  """
}

/// A repository whose package in `folder` takes the first version of another repository, `words`, as SwiftPM resolved
/// it. `manifests` are the tools version of each manifest it has, by the manifest's name.
private func inAResolvedRepository(
  packageIn folder: String, manifests: [String: String] = ["Package.swift": "6.2"],
  _ work: (_ repository: String, _ words: String) throws -> Void
) throws {
  try inFolder { words in
    try write(
      [
        "Package.swift": """
        // swift-tools-version: 6.2
        import PackageDescription

        let package = Package(
          name: "words", products: [.library(name: "Words", targets: ["Words"])],
          targets: [.target(name: "Words")])

        """, "Sources/Words/a.swift": "public let one = 1\n",
      ], in: words)
    try git(["init", "--quiet"], in: words)
    try commit("first", in: words)
    try git(["tag", "1.0.0"], in: words)
    var files = ["Sources/P/a.swift": "let one = 1\n", ".gitignore": ".build/\n"]
    for (name, tools) in manifests {
      files[name] = manifest(takingWordsIn: words, tools: tools, note: name)
    }
    try inRepository(
      Dictionary(uniqueKeysWithValues: files.map { ("\(folder)/\($0)", $1) })
    ) { repository in
      _ = try answer(["swift", "package", "resolve"], in: "\(repository)/\(folder)")
      try commit("resolved", in: repository)
      try work(repository, words)
    }
  }
}

/// What the check says of `repository`, nil where it refuses nothing.
private func refusal(in repository: String, frozen: Set<String> = []) throws -> String? {
  do {
    try refusePinsOfAnotherManifest(repository: repository, frozen: frozen)
    return nil
  } catch let refused as Refused {
    return "\(refused)"
  }
}

private func pins(in folder: String) throws -> String {
  try String(contentsOfFile: "\(folder)/Package.resolved", encoding: .utf8)
}

/// Of either command: that of a file which cannot be read has deleted it by then, and the next look finds none to refuse.
private let againWhereItStopped = "If a command is stopped or fails on its way, run it again. "

/// Runs the command that the refusal of the one file `pins` prints, in the repository's root, as its reader would; but for
/// its last `leftOut` parts where it is to be stopped before them.
private func runTheMend(
  of pins: String, printedIn refusal: String, in repository: String, stoppedBefore leftOut: Int = 0
) throws {
  let line = try #require(refusal.split(separator: "\n").first { $0.hasPrefix("\(pins): ") })
  let command = try #require(line.firstMatch(of: /(?:if \[ -|rm -rf ).*/)).0
    .split(separator: " && ").dropLast(leftOut).joined(separator: " && ")
  _ = try answer(["sh", "-c", command], in: repository)
}

/// SwiftPM is asked itself, so a version of it that makes the hash otherwise, or whose `resolve` alone writes it anew,
/// fails here. The folder with a space holds that the command is typed as a shell reads it.
@Test(arguments: [
  (
    ".", "Package.resolved",
    "if [ -e Package.resolved ]; then rm -rf .build/mend; fi && swift package --package-path . --scratch-path .build/mend resolve && rm -f Package.resolved && swift package --package-path . --scratch-path .build/mend resolve && rm -rf .build/mend"
  ),
  (
    "a server", "a server/Package.resolved",
    "if [ -e 'a server/Package.resolved' ]; then rm -rf 'a server/.build/mend'; fi && swift package --package-path 'a server' --scratch-path 'a server/.build/mend' resolve && rm -f 'a server/Package.resolved' && swift package --package-path 'a server' --scratch-path 'a server/.build/mend' resolve && rm -rf 'a server/.build/mend'"
  ),
])
func pinsOfAnOlderManifestAreRefusedUntilTheCommandPrintedIsRun(
  folder: String, file: String, command: String
) throws {
  try inAResolvedRepository(packageIn: folder) { repository, words in
    let asResolved = try refusal(in: repository)
    #expect(asResolved == nil)

    let package = "\(repository)/\(folder)"
    let before = try sha256(of: "\(package)/Package.swift").prefix(12)
    try write(["Package.swift": manifest(takingWordsIn: words, note: "why")], in: package)
    let now = try sha256(of: "\(package)/Package.swift").prefix(12)
    let stale = try #require(try refusal(in: repository))
    #expect(
      stale.hasPrefix(
        "\(file): its originHash is \(before)…, and the SHA-256 of the Package.swift beside it is \(now)…: \(command)\n"
      ), "\(stale)")
    #expect(stale.contains("resolves anew and asks every package's address"), "\(stale)")
    #expect(stale.contains("any byte changed there is enough, a comment's too"), "\(stale)")
    #expect(stale.contains(againWhereItStopped), "\(stale)")
    #expect(
      stale.contains("stays that the manifest and the packages it takes still allow"), "\(stale)")

    _ = try answer(["swift", "package", "resolve"], in: package)
    let afterResolveAlone = try refusal(in: repository)
    #expect(afterResolveAlone == stale)

    try runTheMend(of: file, printedIn: stale, in: repository)
    let mended = try refusal(in: repository)
    #expect(mended == nil)
    #expect(try pins(in: package).contains("\"version\" : \"1.0.0\""))
  }
}

/// What the build folder of whoever runs the mend holds: nothing, as in a clone; the versions of the file; newer ones, as
/// after work on another branch; or the file's with `b` taken by `swift package edit`.
private enum BuildFolder: CaseIterable {
  case none, ofTheFile, newer, edited
}

/// What a manifest asks of each package, by its path in the folder of them all: the lowest version, or `main`, the branch.
private typealias Asked = [String: String]

/// The packages, each a repository in `folder`, that the package in `repository` takes.
private struct PackagesTaken {
  let folder: String
  let repository: String

  /// Writes the manifest anew.
  func ask(_ asked: Asked, note: String = "changed") throws {
    try write(["Package.swift": text("P", taking: asked) + "// \(note)\n"], in: repository)
  }

  func text(_ name: String, taking others: Asked) -> String {
    let sorted = others.sorted { $0.key < $1.key }
    let packages = sorted.map {
      ".package(url: \"\(folder)/\($0)\", \($1 == "main" ? "branch" : "from"): \"\($1)\")"
    }
    let products = sorted.map { path, _ in
      let taken = (path as NSString).lastPathComponent
      return ".product(name: \"\(taken)\", package: \"\(taken)\")"
    }
    return """
      // swift-tools-version: 6.2
      import PackageDescription

      let package = Package(
        name: "\(name)", products: [.library(name: "\(name)", targets: ["\(name)"])],
        dependencies: [\(packages.joined(separator: ", "))],
        targets: [.target(name: "\(name)", dependencies: [\(products.joined(separator: ", "))])])

      """
  }

  func release(_ version: String, of name: String) throws {
    try write(["Sources/\(name)/a.swift": "// \(version)\n"], in: "\(folder)/\(name)")
    try commit(version, in: "\(folder)/\(name)")
    try git(["tag", version], in: "\(folder)/\(name)")
  }
}

/// Runs `work` in a repository whose package takes `a` and `b`, resolved at 1.0.0 when there was no other version, and
/// `b` takes `under`, which the manifest does not name, and `moving` by its branch. Each, and `c`, has a 1.1.0 and a 2.0.0
/// since, and the 2.0.0 of `b` asks for that of `under`. `other/b` is `b` at another address.
private func inARepositoryWithNewerVersions(
  _ held: BuildFolder,
  _ work: (_ repository: String, _ packages: PackagesTaken) throws -> Void
) throws {
  try inFolder { folder in
    try inRepository(["Sources/P/a.swift": "", ".gitignore": ".build/\n"]) { repository in
      let packages = PackagesTaken(folder: folder, repository: repository)
      let names = ["a", "b", "c", "moving", "under"]
      func manifest(of name: String, askingFor version: String) throws {
        let others = name == "b" ? ["under": version] : [:]
        try write(["\(name)/Package.swift": packages.text(name, taking: others)], in: folder)
      }
      for name in names {
        try manifest(of: name, askingFor: "1.0.0")
        try git(["init", "--quiet", "--initial-branch=main"], in: "\(folder)/\(name)")
        try packages.release("1.0.0", of: name)
      }
      try packages.ask(["a": "1.0.0", "b": "1.0.0", "moving": "main"], note: "first")
      _ = try answer(["swift", "package", "resolve"], in: repository)
      let resolved = try pins(in: repository)
      for name in names {
        try packages.release("1.1.0", of: name)
        try manifest(of: name, askingFor: "2.0.0")
        try packages.release("2.0.0", of: name)
      }
      try git(["clone", "--quiet", "\(folder)/b", "\(folder)/other/b"], in: folder)
      switch held {
      case .none: try FileManager.default.removeItem(atPath: "\(repository)/.build")
      case .ofTheFile: break
      case .newer:
        _ = try answer(["swift", "package", "update"], in: repository)
        try #require(try versions(in: repository) == theNewest)
        try write(["Package.resolved": resolved], in: repository)
      case .edited: _ = try answer(["swift", "package", "edit", "b"], in: repository)
      }
      try work(repository, packages)
    }
  }
}

private let asResolved = ["a": "1.0.0", "b": "1.0.0", "moving": "1.0.0", "under": "1.0.0"]
private let theNewest = ["a": "1.1.0", "b": "1.1.0", "moving": "2.0.0", "under": "1.1.0"]

/// The version of each package that the file in `folder` names, of a branch's the one its commit is tagged by.
private func versions(in folder: String) throws -> [String: String] {
  struct File: Decodable {
    struct Pin: Decodable {
      struct State: Decodable {
        let revision: String
        let version: String?
      }
      let identity: String
      let location: String
      let state: State
    }
    let pins: [Pin]
  }
  let file = try JSONDecoder().decode(File.self, from: Data(pins(in: folder).utf8))
  return Dictionary(
    uniqueKeysWithValues: try file.pins.map { pin in
      let tag = try gitAnswer(["tag", "--points-at", pin.state.revision], in: pin.location)
      return (
        pin.identity, pin.state.version ?? tag.trimmingCharacters(in: .whitespacesAndNewlines)
      )
    })
}

/// A manifest's change, by what it asks of each package, and what the file holds after the mend.
private struct ChangeOfAManifest: CustomTestStringConvertible {
  let testDescription: String
  let asked: Asked
  let after: [String: String]
}

private let changesOfAManifest = [
  ChangeOfAManifest(
    testDescription: "a comment changed", asked: ["a": "1.0.0", "b": "1.0.0", "moving": "main"],
    after: asResolved),
  ChangeOfAManifest(
    testDescription: "a range that no longer allows the version",
    asked: ["a": "2.0.0", "b": "1.0.0", "moving": "main"],
    after: ["a": "2.0.0", "b": "1.0.0", "moving": "1.0.0", "under": "1.0.0"]),
  ChangeOfAManifest(
    testDescription: "a package added",
    asked: ["a": "1.0.0", "b": "1.0.0", "c": "1.0.0", "moving": "main"],
    after: ["a": "1.0.0", "b": "1.0.0", "c": "1.1.0", "moving": "1.0.0", "under": "1.0.0"]),
  ChangeOfAManifest(
    testDescription: "a package removed", asked: ["b": "1.0.0", "moving": "main"],
    after: ["b": "1.0.0", "moving": "1.0.0", "under": "1.0.0"]),
  ChangeOfAManifest(
    testDescription: "a package whose new version asks for a newer one of another",
    asked: ["a": "1.0.0", "b": "2.0.0", "moving": "main"],
    after: ["a": "1.0.0", "b": "2.0.0", "moving": "1.0.0", "under": "2.0.0"]),
]

/// Newer versions within each range wait at the packages' addresses, and nobody who mends a hash asked for them.
@Test(arguments: changesOfAManifest, BuildFolder.allCases)
private func theMendMovesNoVersionTheManifestAllows(
  change: ChangeOfAManifest, held: BuildFolder
) throws {
  try inARepositoryWithNewerVersions(held) { repository, packages in
    try packages.ask(change.asked)
    let stale = try #require(try refusal(in: repository))
    try runTheMend(of: "Package.resolved", printedIn: stale, in: repository)
    let mended = try refusal(in: repository)
    #expect(mended == nil)
    #expect(try versions(in: repository) == change.after)
    #expect(!FileManager.default.fileExists(atPath: "\(repository)/.build/mend"))

    let once = try pins(in: repository)
    try runTheMend(of: "Package.resolved", printedIn: stale, in: repository)
    #expect(try pins(in: repository) == once)
  }
}

/// The manifests of mends one after another, the last of them held to the same in a fresh clone.
private struct MendsInARow: CustomTestStringConvertible {
  let testDescription: String
  let before: [Asked]
  let last: Asked
  /// Of `c`, tagged before the last.
  var released: String?
  let after: [String: String]
}

private let mendsInARow = [
  MendsInARow(
    testDescription: "a package that moved to another address",
    before: [["a": "1.0.0", "b": "1.0.0", "moving": "main"]],
    last: ["a": "1.0.0", "other/b": "1.0.0", "moving": "main"], after: asResolved),
  MendsInARow(
    testDescription: "a package left out and taken again, with a newer version since",
    before: [["a": "1.0.0", "c": "1.0.0"], ["a": "1.0.0"]], last: ["a": "1.0.0", "c": "1.0.0"],
    released: "1.2.0", after: ["a": "1.0.0", "c": "1.2.0"]),
]

/// What a mend leaves in its build folder, had nobody emptied it, changes the pins before SwiftPM resolves by them. The
/// mends before are whole ones, or are stopped before they remove that folder.
@Test(arguments: mendsInARow, [0, 1])
private func aMendAfterOthersHasTheResultOfOneInAFreshClone(
  mends: MendsInARow, stoppedBefore leftOut: Int
) throws {
  try inARepositoryWithNewerVersions(.none) { repository, packages in
    func mend(_ folder: String, stoppedBefore leftOut: Int = 0) throws {
      let stale = try #require(try refusal(in: folder))
      try runTheMend(
        of: "Package.resolved", printedIn: stale, in: folder, stoppedBefore: leftOut)
    }
    for asked in mends.before {
      try packages.ask(asked)
      try mend(repository, stoppedBefore: leftOut)
    }
    if let version = mends.released { try packages.release(version, of: "c") }
    try packages.ask(mends.last)
    try commit("changed", in: repository)
    let clone = "\(packages.folder)/clone"
    try git(["clone", "--quiet", repository, clone], in: repository)
    try mend(repository)
    try mend(clone)
    #expect(try versions(in: clone) == mends.after)
    #expect(try versions(in: repository) == mends.after)
  }
}

/// Between its `rm` and its second resolve the build folder of the mend alone holds the versions.
@Test func aMendStoppedWithTheFileGoneKeepsTheVersionsWhenItIsRunAgain() throws {
  try inARepositoryWithNewerVersions(.none) { repository, packages in
    try packages.ask(["a": "1.0.0", "b": "1.0.0", "moving": "main"])
    let stale = try #require(try refusal(in: repository))
    try runTheMend(of: "Package.resolved", printedIn: stale, in: repository, stoppedBefore: 2)
    try #require(!FileManager.default.fileExists(atPath: "\(repository)/Package.resolved"))
    try runTheMend(of: "Package.resolved", printedIn: stale, in: repository)
    #expect(try versions(in: repository) == asResolved)
    let mended = try refusal(in: repository)
    #expect(mended == nil)
  }
}

/// The refusal says so, as the file then changes in more than its hash. This is of a package at a local address: for a
/// remote one SwiftPM compares the revision with the one this machine recorded for the version, and refuses another.
@Test func aVersionWhoseTagWasMovedStaysWithTheTagsNewRevision() throws {
  try inARepositoryWithNewerVersions(.none) { repository, packages in
    let a = "\(packages.folder)/a"
    let moved = try gitAnswer(["rev-parse", "HEAD"], in: a)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    try #require(try !pins(in: repository).contains(moved))
    try git(["tag", "--force", "1.0.0", moved], in: a)
    try packages.ask(["a": "1.0.0", "b": "1.0.0", "moving": "main"])
    let stale = try #require(try refusal(in: repository))
    #expect(stale.contains("or the revision of one whose tag was moved"), "\(stale)")
    try runTheMend(of: "Package.resolved", printedIn: stale, in: repository)
    #expect(try versions(in: repository) == asResolved)
    #expect(try pins(in: repository).contains(moved))
  }
}

/// SwiftPM reads the hash of form 3 alone, and so resolves anew by a file of form 2 that holds the right one.
@Test(arguments: [2, 3, 4])
func theManifestsHashIsGoneByFromForm3On(form: Int) throws {
  let package = "// swift-tools-version: 6.2\n"
  try inRepository(["Package.swift": package]) { folder in
    let hash = try sha256(of: "\(folder)/Package.swift")
    try write(
      ["Package.resolved": #"{"originHash": "\#(hash)", "pins": [], "version": \#(form)}"#],
      in: folder)
    let refused = try refusal(in: folder)
    #expect(
      refused?.hasPrefix("Package.resolved: it has no originHash that SwiftPM reads, ")
        == (form == 2 ? true : nil), "\(refused ?? "nothing is refused")")
  }
}

/// As a merge leaves them, with a manifest that both sides had: SwiftPM stops at the file, whatever its hash.
@Test func twoPinsOfOnePackageDoNotPassByTheManifestsHash() throws {
  try inRepository(["Package.swift": "// swift-tools-version: 6.2\n"]) { folder in
    let hash = try sha256(of: "\(folder)/Package.swift")
    try write(["Package.resolved": file(pins: pin(), pin(), hash: hash)], in: folder)
    let refused = try refusal(in: folder)
    #expect(
      refused?.hasPrefix("Package.resolved: it cannot be read, and SwiftPM stops at it (") == true,
      "\(refused ?? "nothing is refused")")
    #expect(refused?.contains("two pins have the identity a") == true)
    try write(["Package.resolved": file(pins: pin(), hash: hash)], in: folder)
    let whole = try refusal(in: folder)
    #expect(whole == nil)
  }
}

/// The hash is found when the command runs, so one printed before a later change of the manifest is still right.
@Test func theMendPrintedBeforeAnotherChangeOfTheManifestIsStillRight() throws {
  try inARepositoryWithNewerVersions(.none) { repository, packages in
    try packages.ask(["a": "1.0.0"])
    let stale = try #require(try refusal(in: repository))
    try packages.ask(["a": "2.0.0", "b": "1.0.0"])
    try runTheMend(of: "Package.resolved", printedIn: stale, in: repository)
    let mended = try refusal(in: repository)
    #expect(mended == nil)
    #expect(try versions(in: repository) == ["a": "2.0.0", "b": "1.0.0", "under": "1.0.0"])
  }
}

/// A file with the manifest's hash and versions it does not allow would pass the next look.
@Test func aMendThatCannotResolveLeavesTheFileAsItWas() throws {
  try inARepositoryWithNewerVersions(.ofTheFile) { repository, packages in
    try packages.ask(["a": "9.0.0", "b": "1.0.0"])
    let before = try pins(in: repository)
    let stale = try #require(try refusal(in: repository))
    #expect(throws: Refused.self) {
      try runTheMend(of: "Package.resolved", printedIn: stale, in: repository)
    }
    #expect(try pins(in: repository) == before)
  }
}

/// The forms SwiftPM wrote before the hash, whose versions it reads and the mend keeps.
@Test(arguments: [1, 2], BuildFolder.allCases)
private func pinsOfAFormWithNoHashKeepTheirVersions(form: Int, held: BuildFolder) throws {
  try inARepositoryWithNewerVersions(held) { repository, _ in
    let file = try #require(
      try JSONSerialization.jsonObject(with: Data(pins(in: repository).utf8)) as? [String: Any])
    let itsPins = try #require(file["pins"] as? [[String: Any]])
    let older: [String: Any] =
      form == 2
      ? ["pins": itsPins, "version": 2]
      : [
        "object": [
          "pins": itsPins.map {
            ["package": $0["identity"], "repositoryURL": $0["location"], "state": $0["state"]]
          }
        ], "version": 1,
      ]
    let text = String(decoding: try JSONSerialization.data(withJSONObject: older), as: UTF8.self)
    try write(["Package.resolved": text], in: repository)
    let refused = try #require(try refusal(in: repository))
    #expect(refused.hasPrefix("Package.resolved: it has no originHash"), "\(refused)")
    try runTheMend(of: "Package.resolved", printedIn: refused, in: repository)
    let mended = try refusal(in: repository)
    #expect(mended == nil)
    #expect(try versions(in: repository) == asResolved)
  }
}

/// A file SwiftPM stops at: no version in it is known to be right, so the command takes the newest of each, and not what
/// the build folder happens to hold.
@Test(arguments: BuildFolder.allCases)
private func pinsThatCannotBeReadAreMendedByTheNewestVersions(held: BuildFolder) throws {
  try inARepositoryWithNewerVersions(held) { repository, packages in
    // a mend that was stopped leaves the older versions in the build folder of its own
    try packages.ask(["a": "1.0.0", "b": "1.0.0", "moving": "main"])
    let stale = try #require(try refusal(in: repository))
    try runTheMend(of: "Package.resolved", printedIn: stale, in: repository, stoppedBefore: 1)
    // as two branches' changes leave it
    try write(["Package.resolved": "<<<<<<< HEAD\n{}\n"], in: repository)
    let refused = try #require(try refusal(in: repository))
    #expect(
      refused.hasPrefix("Package.resolved: it cannot be read, and SwiftPM stops at it ("),
      "\(refused)")
    #expect(
      refused.contains(
        ": put back the text of a commit in which it can be read, and look again: git log --oneline -- Package.resolved "
          + "names the commits, and git checkout <commit> -- Package.resolved puts back one's. Only where no commit has a "
          + "text that can be read, take the newest version of each package that the manifest allows: rm -rf .build/mend "
          + "Package.resolved && "
      ),
      "\(refused)")
    #expect(!refused.contains("resolves twice"), "\(refused)")
    #expect(!refused.contains("resolves anew"), "\(refused)")
    #expect(refused.contains(againWhereItStopped), "\(refused)")
    try runTheMend(of: "Package.resolved", printedIn: refused, in: repository)
    let mended = try refusal(in: repository)
    #expect(mended == nil)
    #expect(try versions(in: repository) == theNewest)
  }
}

private let revision = String(repeating: "0", count: 40)

private func pin(
  identity: String = "a", kind: String = "localSourceControl", location: String = "/a",
  state: String = #"{"revision": "\#(revision)", "version": "1.0.0"}"#
) -> String {
  #"{"identity": "\#(identity)", "kind": "\#(kind)", "location": "\#(location)", "state": \#(state)}"#
}

private func file(pins: String..., hash: String = "00") -> String {
  #"{"originHash": "\#(hash)", "pins": [\#(pins.joined(separator: ", "))], "version": 3}"#
}

private func fileOfForm1(_ pins: (address: String, version: String)...) -> String {
  let all = pins.map {
    #"{"repositoryURL": "\#($0)", "state": {"revision": "\#(revision)", "version": "\#($1)"}}"#
  }
  return #"{"object": {"pins": [\#(all.joined(separator: ", "))]}, "version": 1}"#
}

/// SwiftPM stops at each, so a command that resolves by the file would never mend it. It is asked itself, with a manifest
/// that takes nothing, so that nothing but the file can stop it.
@Test(arguments: [
  "{}", #"{"originHash": "00", "version": 3}"#, #"{"originHash": "00", "pins": [], "version": 4}"#,
  #"{"pins": [], "version": 1}"#,
  file(pins: #"{"identity": "a", "location": "/a", "state": {"revision": "\#(revision)"}}"#),
  file(pins: pin(), pin(identity: "A", location: "/other/a")),
  file(pins: pin(state: "{}")),
  file(pins: pin(state: #"{"branch": "main"}"#)),
  file(pins: pin(state: #"{"revision": "\#(revision)", "version": "1.0"}"#)),
  file(pins: pin(state: #"{"revision": "\#(revision)", "version": "1.0.99999999999999999999"}"#)),
  file(pins: pin(location: "../a")),
  fileOfForm1(("https://example.com/a.git", "1.0.0"), ("https://example.com/other/A/", "1.0.0")),
  fileOfForm1(("https://example.com/a", "v1.0.0")),
])
func pinsOfNoFormOfSwiftPMsCannotBeRead(text: String) throws {
  try inRepositoryWithPinsAndNoPackageTaken(text) { refused, resolved, said in
    #expect(!resolved)
    #expect(
      refused?.hasPrefix("Package.resolved: it cannot be read, and SwiftPM stops at it (") == true,
      "\(refused ?? "nothing is refused")")
    #expect(said.contains("Package.resolved file is corrupted or malformed"), "\(said)")
  }
}

/// Each is one of those above without its fault.
@Test(arguments: [
  file(pins: pin(), pin(identity: "b", location: "/b")),
  file(pins: pin(state: #"{"branch": "main", "revision": "\#(revision)"}"#)),
  file(pins: pin(state: #"{"revision": "\#(revision)", "version": "1.0.0-beta.1+a-b"}"#)),
  file(pins: pin(kind: "remoteSourceControl", location: "git@example.com:o/a.git")),
  fileOfForm1(("https://example.com/a.git", "1.0.0"), ("../b", "1.0.0")),
])
func pinsThatSwiftPMReadsAreNotSaidToBeUnreadable(text: String) throws {
  try inRepositoryWithPinsAndNoPackageTaken(text) { refused, resolved, said in
    #expect(resolved, "\(said)")
    #expect(
      refused?.contains("; then rm -rf .build/mend; fi && swift package") == true,
      "\(refused ?? "nothing is refused")")
  }
}

/// Gives what the check refuses of a file that holds `text`, whether SwiftPM resolves by it, and what it says.
private func inRepositoryWithPinsAndNoPackageTaken(
  _ text: String, _ work: (_ refused: String?, _ resolved: Bool, _ said: String) throws -> Void
) throws {
  let manifest = """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(name: "P", targets: [.target(name: "P")])

    """
  try inRepository([
    "Package.swift": manifest, "Sources/P/a.swift": "", "Package.resolved": text,
    ".gitignore": ".build/\n",
  ]) { folder in
    let refused = try refusal(in: folder)
    let said = try answer(
      ["sh", "-c", "swift package resolve 2>&1; echo \"ended with $?\""], in: folder)
    try work(refused, said.split(separator: "\n").last == "ended with 0", said)
  }
}

/// Putting back the link itself would leave the text that cannot be read where it is. The first command so writes the
/// link's target, and the last one leaves it.
@Test func pinsThatCannotBeReadThroughALinkArePutBackWhereTheLinkLeads() throws {
  let manifest =
    "// swift-tools-version: 6.2\nimport PackageDescription\nlet package = Package(name: \"P\")\n"
  try inRepository(["app/Package.swift": manifest, "shared/held": "<<<<<<< HEAD\n"]) { folder in
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/app/Package.resolved", withDestinationPath: "../shared/held")
    let refused = try #require(try refusal(in: folder))
    #expect(
      refused.contains(
        "git checkout <commit> -- app/../shared/held puts back one's, in the target of the link that "
          + "app/Package.resolved is. Only where"), "\(refused)")
    #expect(
      refused.contains(
        "that the manifest allows, in a file that takes the link's place and leaves its target as it is: rm -rf "
      ),
      "\(refused)")
    #expect(!refused.contains("which the command makes a file of its own"), "\(refused)")
    try runTheMend(of: "app/Package.resolved", printedIn: refused, in: folder)
    #expect(
      try String(contentsOfFile: "\(folder)/shared/held", encoding: .utf8) == "<<<<<<< HEAD\n")
    let mended = try refusal(in: folder)
    #expect(mended == nil)
  }
}

/// SwiftPM deletes the file itself where nothing is left to pin.
@Test func theMendOfAPackageThatTakesNoOtherAnyMoreLeavesNoFile() throws {
  try inARepositoryWithNewerVersions(.none) { repository, packages in
    try packages.ask([:])
    let stale = try #require(try refusal(in: repository))
    try runTheMend(of: "Package.resolved", printedIn: stale, in: repository)
    #expect(!FileManager.default.fileExists(atPath: "\(repository)/Package.resolved"))
    let mended = try refusal(in: repository)
    #expect(mended == nil)
  }
}

/// SwiftPM writes the older form for such a manifest however often the file is made anew, so the command alone would
/// send its reader round.
@Test func aManifestSwiftPMWritesNoHashForIsToBeRaisedFirst() throws {
  try inAResolvedRepository(packageIn: ".", manifests: ["Package.swift": "5.9"]) {
    repository, words in
    #expect(try !pins(in: repository).contains("originHash"))
    let refused = try #require(try refusal(in: repository))
    #expect(
      refused.contains(
        ": raise the swift-tools-version of Package.swift to 5.10 or later first, as SwiftPM writes no originHash for "
          + "5.9, then run: if [ -e Package.resolved ]; then "), "\(refused)")
    let resolved = try pins(in: repository)
    try write(["Package.resolved": "<<<<<<< HEAD\n"], in: repository)
    let unreadable = try #require(try refusal(in: repository))
    #expect(
      unreadable.contains(
        "Only where no commit has a text that can be read, raise the swift-tools-version of Package.swift to 5.10 or "
          + "later first, as SwiftPM writes no originHash for 5.9, then take the newest version"),
      "\(unreadable)")
    try write(["Package.resolved": resolved], in: repository)
    try write(["Package.swift": manifest(takingWordsIn: words, tools: "5.10")], in: repository)
    let raised = try #require(try refusal(in: repository))
    #expect(!raised.contains("raise the swift-tools-version"), "\(raised)")
    #expect(!raised.contains("run: "), "\(raised)")
    try runTheMend(of: "Package.resolved", printedIn: raised, in: repository)
    let mended = try refusal(in: repository)
    #expect(mended == nil)
  }
}

/// An Xcode project's or workspace's has no manifest beside it, a `testdata` folder holds what a test reads as it is, a
/// frozen file no mend may change, and what git ignores is no file of the repository's.
@Test func pinsOfNoManifestOfTheRepositorysOwnArePassedOver() throws {
  let stale = #"{"originHash": "00", "pins": [], "version": 3}"#
  let package = "// swift-tools-version: 6.2\n"
  try inRepository([
    "App.xcworkspace/xcshareddata/swiftpm/Package.resolved": stale,
    "app/App.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved": stale,
    "testdata/Consumer/Package.swift": package, "testdata/Consumer/Package.resolved": stale,
    "held/Package.swift": package, "held/Package.resolved": stale,
    "library/Package.swift": package, "library/.gitignore": "Package.resolved\n",
    "named/Package.swift": package, "named/OldPackage.resolved": stale,
  ]) { folder in
    try write(["library/Package.resolved": stale], in: folder)
    let passed = try refusal(in: folder, frozen: ["held/Package.resolved"])
    #expect(passed == nil)
    // one not added yet is refused as one git holds is, and each file is named
    try write(["named/Package.resolved": stale], in: folder)
    let refused = try #require(try refusal(in: folder))
    #expect(
      refused.split(separator: "\n").dropLast().map { $0.prefix { $0 != ":" } } == [
        "held/Package.resolved", "named/Package.resolved",
      ])
  }
}

/// An agent's or a workflow's package stands in one, and SwiftPM goes by its pins as by any other's.
@Test func pinsOfAnotherManifestInAHiddenFolderAreRefused() throws {
  try inRepository([
    ".github/tool/Package.swift": "// swift-tools-version: 6.2\n",
    ".github/tool/Package.resolved": #"{"originHash": "00", "pins": [], "version": 3}"#,
  ]) { folder in
    let refused = try refusal(in: folder)
    #expect(
      refused?.hasPrefix(".github/tool/Package.resolved: its originHash is 00…, ") == true,
      "\(refused ?? "nothing is refused")")
  }
}

/// Unlocked, the file is SwiftPM's as any other is, and the refusal prints nothing of it but the start of its hash: of a
/// pin SwiftPM stops at neither what is wrong nor its values, whether the file is git-crypt's or the one a link leads to.
@Test func pinsOfGitCryptsAreHeldToTheirManifestWhereTheyAreUnlocked() throws {
  let package = "// swift-tools-version: 6.2\n"
  let broken = file(pins: pin(identity: "a-secret", kind: "a-secret", location: "a-secret"))
  try inRepository([
    ".gitattributes": "app/** filter=git-crypt diff=git-crypt\n",
    "app/Package.swift": package, "app/Package.resolved": file(pins: pin(identity: "a-secret")),
    "linked/Package.swift": package,
  ]) { folder in
    let stale = try #require(try refusal(in: folder))
    #expect(stale.hasPrefix("app/Package.resolved: its originHash is 00…, "), "\(stale)")
    #expect(!stale.contains("a-secret"), "\(stale)")

    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/linked/Package.resolved", withDestinationPath: "../app/Package.resolved")
    try write(["app/Package.resolved": broken], in: folder)
    let refused = try #require(try refusal(in: folder))
    for file in ["app/Package.resolved", "linked/Package.resolved"] {
      #expect(
        refused.contains(
          "\(file): it cannot be read, and SwiftPM stops at it (the reason is not shown, as git-crypt encrypts the file "
            + "and the reason may hold a value of a pin): put back the text"), "\(refused)")
    }
    #expect(!refused.contains("a-secret"), "\(refused)")

    // of a file that is no secret the reason is told
    try write([".gitattributes": ""], in: folder)
    let told = try #require(try refusal(in: folder))
    #expect(told.contains("a-secret"), "\(told)")
  }
}

/// What a locked checkout holds may be right once it is unlocked, so nothing tells its reader to delete it, while another
/// file keeps its command.
@Test func pinsThatGitCryptKeepsLockedAreToBeUnlockedAndNotDeleted() throws {
  let package = "// swift-tools-version: 6.2\n"
  let encrypted = "\0GITCRYPT\0 as git-crypt begins each file it encrypts"
  try inRepository([
    ".gitattributes": "app/Package.resolved filter=git-crypt diff=git-crypt\n",
    "app/Package.swift": package, "app/Package.resolved": encrypted,
    "App.xcworkspace/xcshareddata/swiftpm/Package.resolved": encrypted,
  ]) { folder in
    let locked =
      "app/Package.resolved: it cannot be read, and SwiftPM stops at it, as git-crypt encrypts it and this checkout is "
      + "locked: unlock it by git-crypt unlock, or git-crypt unlock <the key's file> where its key is in a file, and do "
      + "not delete it, as what it holds is not known to be wrong"
    let alone = try refusal(in: folder)
    #expect(alone == locked)
    let stale = #"{"originHash": "00", "pins": [], "version": 3}"#
    try write(["b/Package.swift": package, "b/Package.resolved": stale], in: folder)
    let both = try #require(try refusal(in: folder))
    #expect(both.hasPrefix("\(locked)\nb/Package.resolved: its originHash is 00…, "), "\(both)")
    #expect(
      both.contains(": if [ -e b/Package.resolved ]; then rm -rf b/.build/mend; fi && "),
      "\(both)")
  }
}

/// SwiftPM reads through both, so the command that is printed ends the refusal only where its hash is of the same text.
@Test func pinsAndAManifestThatAreLinksAreReadThroughThem() throws {
  try inAResolvedRepository(packageIn: "app") { repository, words in
    for name in ["Package.resolved", "Package.swift"] {
      try FileManager.default.createDirectory(
        atPath: "\(repository)/shared", withIntermediateDirectories: true)
      try FileManager.default.moveItem(
        atPath: "\(repository)/app/\(name)", toPath: "\(repository)/shared/\(name).held")
      try FileManager.default.createSymbolicLink(
        atPath: "\(repository)/app/\(name)", withDestinationPath: "../shared/\(name).held")
    }
    let asResolved = try refusal(in: repository)
    #expect(asResolved == nil)
    try write(
      ["shared/Package.swift.held": manifest(takingWordsIn: words, note: "why")], in: repository)
    let stale = try #require(try refusal(in: repository))
    #expect(stale.hasPrefix("app/Package.resolved: its originHash is "), "\(stale)")
    #expect(
      stale.contains(
        "…; it is a link, which the command makes a file of its own, and leaves the link's target as it is: if [ -L app/Package.resolved ]; then "
      ),
      "\(stale)")
    let target = "\(repository)/shared/Package.resolved.held"
    let before = try sha256(of: target)
    try runTheMend(of: "app/Package.resolved", printedIn: stale, in: repository)
    let mended = try refusal(in: repository)
    #expect(mended == nil)
    let after = try sha256(of: target)
    #expect(after == before)
    let made = try FileManager.default.attributesOfItem(
      atPath: "\(repository)/app/Package.resolved")
    #expect(made[.type] as? FileAttributeType == .typeRegular)
  }
}

/// SwiftPM writes a version that moves through the link, into a file that another package may share. A package that takes
/// no other any more is left with no file, at which a second run of the command stops no more than at a file.
@Test(arguments: [
  ["a": "2.0.0", "b": "1.0.0", "moving": "main"], [:],
])
func theMendOfALinkLeavesItsTargetAsItIsWhereAVersionMovesToo(asked: [String: String]) throws {
  try inARepositoryWithNewerVersions(.none) { repository, packages in
    let file = "\(repository)/Package.resolved"
    let target = "\(repository)/shared.held"
    try FileManager.default.moveItem(atPath: file, toPath: target)
    try FileManager.default.createSymbolicLink(atPath: file, withDestinationPath: "shared.held")
    let before = try sha256(of: target)
    try packages.ask(asked)
    let stale = try #require(try refusal(in: repository))
    for _ in 1...2 {
      try runTheMend(of: "Package.resolved", printedIn: stale, in: repository)
      let mended = try refusal(in: repository)
      #expect(mended == nil)
      #expect(try sha256(of: target) == before)
      #expect(!FileManager.default.fileExists(atPath: "\(file).own"))
      let made = try? FileManager.default.attributesOfItem(atPath: file)
      #expect(made?[.type] as? FileAttributeType == (asked.isEmpty ? nil : .typeRegular))
    }
    if !asked.isEmpty {
      #expect(
        try versions(in: repository)
          == ["a": "2.0.0", "b": "1.0.0", "moving": "1.0.0", "under": "1.0.0"])
    }
  }
}

/// SwiftPM's own hash tells which manifest it read, for the Swift installed: one of its first two numbers is read
/// whatever its tools version, one of an older Swift only where that is above `Package.swift`'s.
@Test(arguments: [
  (isOfThisSwift: true, tools: "6.2", isRead: true),
  (isOfThisSwift: false, tools: "6.2", isRead: false),
  (isOfThisSwift: false, tools: "6.3", isRead: true),
])
func theHashIsOfTheManifestSwiftPMReads(isOfThisSwift: Bool, tools: String, isRead: Bool) throws {
  // by its numbers, as a snapshot's version, `6.5-dev-<commit>`, is in no manifest's name
  let running = try versionOfTheSwift(printing: try answer(["swift", "--version"]))
  let this = "\(running.0).\(running.1)"
  let name = "Package@swift-\(isOfThisSwift ? this : "6.1").swift"
  try inAResolvedRepository(packageIn: ".", manifests: ["Package.swift": "6.2", name: tools]) {
    repository, words in
    let read = try manifestSwiftPMReads(in: repository)
    #expect(read == (isRead ? name : "Package.swift"))
    let asResolved = try refusal(in: repository)
    #expect(asResolved == nil)
    try write([read: manifest(takingWordsIn: words, tools: tools, note: "later")], in: repository)
    let refused = try #require(try refusal(in: repository))
    #expect(refused.contains("the SHA-256 of the \(read) beside it is"), "\(refused)")
  }
}

/// A layout writes a manifest that no Swift here reads, as one for the Swift of a container: the pins that were of it are
/// told as stale by that, though this machine's SwiftPM never went by them.
@Test func pinsOfAManifestForAnotherSwiftAreStaleOnceALayoutWroteIt() throws {
  let other = "Package@swift-99.0.swift"
  let tools = "// swift-tools-version: 6.2\n"
  try inRepository(["Package.swift": tools, other: "\(tools)// of 99\n"]) { folder in
    let hash = try sha256(of: "\(folder)/\(other)")
    try write(
      ["Package.resolved": #"{"originHash": "\#(hash)", "pins": [], "version": 3}"#], in: folder)
    let before = try PinsBeforeALayout(in: folder, frozen: [])
    var said: [Line] = []
    #expect(try !before.sayWhichAreStaleNow { said.append($0) })
    #expect(said.isEmpty, "\(said)")
    try write([other: "\(tools)// of 99, laid out\n"], in: folder)
    #expect(try before.sayWhichAreStaleNow { said.append($0) })
    #expect(said.count == 1, "\(said)")
    #expect(
      "\(said)".contains("the manifest beside each of these changed during this run"), "\(said)")
  }
}

/// As `ManifestLoader.findManifest` of SwiftPM chooses, for versions of Swift that are not installed.
@Test func theManifestOfAVersionIsChosenAsSwiftPMDoes() throws {
  func read(_ others: [String: String], regular: String = "6.0", by swift: SwiftVersionNumbers)
    throws -> String
  {
    try inFolder { folder in
      let tools = others.merging(["Package.swift": regular]) { $1 }
      try write(tools.mapValues { "// swift-tools-version:\($0)\n" }, in: folder)
      return try manifestSwiftPMReads(in: folder) { swift }
    }
  }
  let all = [
    "Package@swift-6.4.3.swift": "6.0", "Package@swift-6.4.swift": "6.0",
    "Package@swift-6.swift": "6.0",
  ]
  #expect(try read(all, by: (6, 4, 3)) == "Package@swift-6.4.3.swift")
  #expect(try read(all, by: (6, 4, 1)) == "Package@swift-6.4.swift")
  #expect(try read(all, by: (6, 3, 0)) == "Package@swift-6.swift")
  // the newest of an older Swift by number, not by name, and none of a newer one
  let older = ["Package@swift-6.9.swift": "6.9", "Package@swift-6.10.swift": "6.10"]
  #expect(try read(older, by: (6, 11, 0)) == "Package@swift-6.10.swift")
  #expect(try read(older, by: (6, 8, 0)) == "Package.swift")
  // Package.swift asks for a newer Swift than runs
  let below = ["Package@swift-6.1.swift": "6.1"]
  #expect(try read(below, regular: "6.4", by: (6, 3, 0)) == "Package@swift-6.1.swift")
  #expect(try read(below, regular: "6.4", by: (6, 5, 0)) == "Package.swift")
}

/// A snapshot's version stands with the commit it was built from, whose digits are no part of its number.
@Test func aSnapshotOfSwiftReadsTheManifestOfItsVersion() throws {
  let printed =
    "Swift version 6.5-dev (LLVM 2a9d3f1c7b5e480, Swift 8e1c2b4d6f0a1b2)\nTarget: x86_64-unknown-linux-gnu\n"
  let version = try versionOfTheSwift(printing: printed)
  #expect("\(version)" == "(6, 5, 0)")
  try inFolder { folder in
    let tools = "// swift-tools-version:6.2\n"
    try write(
      [
        "Package.swift": tools, "Package@swift-6.4.swift": tools, "Package@swift-6.5.swift": tools,
        "Package@swift-6.6.swift": tools,
      ], in: folder)
    let read = try manifestSwiftPMReads(in: folder) { try versionOfTheSwift(printing: printed) }
    #expect(read == "Package@swift-6.5.swift")
  }
}
