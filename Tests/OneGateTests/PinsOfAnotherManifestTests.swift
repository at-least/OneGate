import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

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

/// Runs the command that the refusal of the one file `pins` prints, in the repository's root, as its reader would.
private func runTheMend(of pins: String, printedIn refusal: String, in repository: String) throws {
  let line = try #require(refusal.split(separator: "\n").first { $0.hasPrefix("\(pins): ") })
  let start = try #require(line.range(of: ": rm ")).lowerBound
  _ = try answer(["sh", "-c", String(line[start...].dropFirst(2))], in: repository)
}

/// SwiftPM is asked itself, so a version of it that makes the hash otherwise, or whose `resolve` alone writes it anew,
/// fails here. The folder with a space holds that the command is typed as a shell reads it.
@Test(arguments: [
  (".", "Package.resolved", "rm Package.resolved && swift package --package-path . resolve"),
  (
    "a server", "a server/Package.resolved",
    "rm 'a server/Package.resolved' && swift package --package-path 'a server' resolve"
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
    #expect(stale.contains("resolve alone leaves the old hash"), "\(stale)")
    #expect(stale.contains("A version of a range may be newer after it"), "\(stale)")

    _ = try answer(["swift", "package", "resolve"], in: package)
    let afterResolveAlone = try refusal(in: repository)
    #expect(afterResolveAlone == stale)

    try runTheMend(of: file, printedIn: stale, in: repository)
    let mended = try refusal(in: repository)
    #expect(mended == nil)
    #expect(try pins(in: package).contains("\"version\" : \"1.0.0\""))
  }
}

/// The forms SwiftPM wrote before the hash, and a file two branches' changes were left in, at which it stops.
@Test(arguments: [
  (#"{"pins": [], "version": 2}"#, "it has no originHash"),
  (#"{"object": {"pins": []}, "version": 1}"#, "it has no originHash"),
  ("<<<<<<< HEAD\n{}\n", "it cannot be read, and SwiftPM stops at it ("),
])
func pinsWithNoHashAreRefusedWithTheSameCommand(text: String, says: String) throws {
  try inAResolvedRepository(packageIn: "server") { repository, _ in
    try write(["server/Package.resolved": text], in: repository)
    let refused = try #require(try refusal(in: repository))
    #expect(refused.hasPrefix("server/Package.resolved: \(says)"), "\(refused)")
    try runTheMend(of: "server/Package.resolved", printedIn: refused, in: repository)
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
          + "5.9, then rm Package.resolved && "), "\(refused)")
    try write(["Package.swift": manifest(takingWordsIn: words, tools: "5.10")], in: repository)
    let raised = try #require(try refusal(in: repository))
    #expect(!raised.contains("raise the swift-tools-version"), "\(raised)")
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

/// Unlocked, the file is SwiftPM's as any other is, and the refusal prints nothing of it but the start of its hash.
@Test func pinsOfGitCryptsAreHeldToTheirManifestWhereTheyAreUnlocked() throws {
  try inRepository([
    ".gitattributes": "app/** filter=git-crypt diff=git-crypt\n",
    "app/Package.swift": "// swift-tools-version: 6.2\n",
    "app/Package.resolved": #"{"originHash": "00", "pins": [], "version": 3}"#,
  ]) { folder in
    let refused = try refusal(in: folder)
    #expect(
      refused?.hasPrefix("app/Package.resolved: its originHash is 00…, ") == true,
      "\(refused ?? "nothing is refused")")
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
    #expect(both.contains(": rm b/Package.resolved && swift package"), "\(both)")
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
        "…; it is a link, which the command makes a file of its own, and leaves the link's target as it is: rm "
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
