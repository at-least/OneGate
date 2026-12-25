import Foundation

/// The version that a manifest's first line or a version-specific manifest's name gives, a number left out as 0.
typealias SwiftVersionNumbers = (Int, Int, Int)

/// Refuses each `Package.resolved` with a `Package.swift` beside it that SwiftPM does not go by: one whose `originHash`
/// is not the hash of the manifest SwiftPM reads there, or that has none SwiftPM reads. SwiftPM then says nothing, and a
/// build whose build folder does not hold the packages resolves anew and asks each one's address, which refuses a
/// container with no key. One that SwiftPM cannot read, at which it stops, is refused with the words to put it back.
///
/// One with no `Package.swift` beside it is an Xcode project's or workspace's, whose `originHash` is of no manifest. Either
/// file may be a link, as SwiftPM reads through it. One that git-crypt keeps encrypted here is refused with the words to
/// unlock it, as a command that makes a file anew would put another in place of one that may be right.
///
/// `reader` is the Swift the file is held to, the one that builds the steps. Where that is not known yet, a file that is
/// of any manifest there stands.
func refusePinsOfAnotherManifest(
  repository: String, frozen: Set<String>, readBy reader: ReaderOfAManifest = .theSwiftThatRuns
) throws {
  let (read, locked) = try pinsBesideAManifest(repository: repository, frozen: frozen)
  let stale = try read.compactMap { try stalePins($0, repository: repository, readBy: reader) }
  var refused = locked.map {
    "\($0): it cannot be read, and SwiftPM stops at it, as git-crypt encrypts it and this checkout is locked: unlock it by "
      + "git-crypt unlock, or git-crypt unlock <the key's file> where its key is in a file, and do not delete it, as what "
      + "it holds is not known to be wrong"
  }
  if !stale.isEmpty { refused.append(saidOf(stale)) }
  if !refused.isEmpty { throw Refused(refused.joined(separator: "\n")) }
}

/// Whose choice among a package's manifests a `Package.resolved` is held to.
enum ReaderOfAManifest {
  /// The one on the PATH, which builds the steps where the gate runs them itself.
  case theSwiftThatRuns
  /// One whose version is not known here, as before the image of a whole run on Linux is built.
  case oneNotKnownHere

  /// The manifests in `folder` that it may read, the one alone where it is known which.
  fileprivate func manifests(in folder: String) throws -> [String] {
    switch self {
    case .theSwiftThatRuns: [try manifestSwiftPMReads(in: folder)]
    case .oneNotKnownHere: ["Package.swift"] + (try manifestsOfAVersion(in: folder)).map(\.name)
    }
  }

  /// As a refusal names it.
  fileprivate func said() throws -> String {
    switch self {
    case .theSwiftThatRuns:
      let version = try versionOfTheSwiftThatRuns()
      return "Swift \(version.0).\(version.1).\(version.2),"
    case .oneNotKnownHere:
      return
        "the Swift that builds the steps, in a full run on Linux that of the image of \(containerFile),"
    }
  }
}

/// The look before the container of a whole run, whose Swift may be another than this machine's. A package with a
/// `Package@swift-….swift` may have another manifest for each, so what is refused here is wrong whichever is read, and which
/// one the file is to be of is left to the look at the standard in the container. That is said of each such file. No
/// version is read of `containerFile`, as a line of it may install another Swift over its image's, and then no file would
/// pass both looks.
func refusePinsOfNoManifest(
  repository: String, frozen: Set<String>, say: (Line) -> Void
) throws {
  try refusePinsOfAnotherManifest(
    repository: repository, frozen: frozen, readBy: .oneNotKnownHere)
  for pins in try pinsBesideAManifest(repository: repository, frozen: frozen).read {
    let package = folder(of: pins, in: repository)
    if try manifestsOfAVersion(in: package).isEmpty { continue }
    let its = try JSONDecoder().decode(
      FormAndHash.self, from: try bytes(ofFile: "\(repository)/\(pins)")
    ).originHash
    let manifest = try ReaderOfAManifest.oneNotKnownHere.manifests(in: package).first {
      try sha256(of: "\(package)/\($0)") == its
    }
    say(
      .passed(
        "gate: \(pins) is of \(manifest ?? "a manifest that changed meanwhile"): whether the container's Swift reads that "
          + "one is not known before its image is built, so the check of the standard in the container decides it"
      ))
  }
}

/// Each `Package.resolved` that is to be of the `Package.swift` beside it, and those of them that git-crypt keeps encrypted
/// here, of which nothing is known.
private func pinsBesideAManifest(
  repository: String, frozen: Set<String>
) throws -> (read: [String], locked: [String]) {
  let looked = try files(under: ["."], endingIn: "Package.resolved", repository: repository)
    .filter {
      ($0 as NSString).lastPathComponent == "Package.resolved" && !frozen.contains($0)
        && !isInAFolderLeftOut($0, hiddenFoldersRead: true)
        && FileManager.default.fileExists(
          atPath: "\(folder(of: $0, in: repository))/Package.swift")
    }
  let locked = try looked.filter { try isLockedByGitCrypt("\(repository)/\($0)") }
  return (looked.filter { !locked.contains($0) }, locked)
}

/// A `Package.resolved` that SwiftPM does not go by.
private struct StalePins {
  let file: String
  /// What is wrong with it and what mends it.
  let line: String
  /// Whether what mends it keeps the versions it names.
  let keepsVersions: Bool
}

/// A line for each, with the command that mends it, and what is to be known of those commands.
private func saidOf(_ stale: [StalePins]) -> String {
  let ofTheVersionsKept =
    "SwiftPM goes by the versions of a Package.resolved only while its originHash is the SHA-256 of the "
    + "manifest's file, so any byte changed there is enough, a comment's too: with an older one or none every "
    + "build whose build folder does not hold the packages yet, as in a clone or a container, resolves anew "
    + "and asks every package's address for updates, so it fails with no network or key, and where the manifest no "
    + "longer allows a version there it takes another and says nothing. "
    + "The command that resolves twice mends it, whatever the build folder holds: each version stays that the manifest "
    + "and the packages it takes still allow, only what they no longer allow or newly ask for is resolved, and where "
    + "there is nothing to pin the file goes. "
  let ofTheCommands =
    (stale.contains(where: \.keepsVersions) ? ofTheVersionsKept : "")
    + "The commands are for the repository's root. If a command is stopped or fails on its way, run it again. Read "
    + "what changed in the file before it is committed, as a version may have moved, or the revision of one whose tag "
    + "was moved"
  return (stale.map(\.line) + [ofTheCommands]).joined(separator: "\n")
}

/// What the pins of a repository were before `one-gate format` moved it or laid it out, either of which may write a
/// manifest: the `Package.resolved` beside it is then of another one.
struct PinsBeforeALayout {
  private let repository: String
  private let frozen: Set<String>
  /// The SHA-256 of each manifest beside each, by the pins' file: one that another Swift reads, as a container's, is laid
  /// out too.
  private let manifests: [String: [String]]
  private let stale: Set<String>

  init(in repository: String, frozen: Set<String>) throws {
    (self.repository, self.frozen) = (repository, frozen)
    let read = try pinsBesideAManifest(repository: repository, frozen: frozen).read
    manifests = try Self.hashesOfTheManifests(beside: read, in: repository)
    stale = Set(
      try read.compactMap {
        try stalePins($0, repository: repository, readBy: .oneNotKnownHere)?.file
      })
  }

  private static func hashesOfTheManifests(
    beside pins: [String], in repository: String
  ) throws -> [String: [String]] {
    try Dictionary(
      uniqueKeysWithValues: pins.map { file in
        let package = folder(of: file, in: repository)
        return (
          file,
          try ReaderOfAManifest.oneNotKnownHere.manifests(in: package).map {
            try sha256(of: "\(package)/\($0)")
          }
        )
      })
  }

  /// Says, where a manifest was written since, which pins are stale for that and which were before, each with the command
  /// that mends it, and answers whether it said any.
  func sayWhichAreStaleNow(say: (Line) -> Void) throws -> Bool {
    let read = try pinsBesideAManifest(repository: repository, frozen: frozen).read
    let now = try Self.hashesOfTheManifests(beside: read, in: repository)
    if now == manifests { return false }
    let staleNow = try read.compactMap {
      try stalePins($0, repository: repository, readBy: .oneNotKnownHere)
    }
    let made = staleNow.filter { !stale.contains($0.file) }
    let before = staleNow.filter { stale.contains($0.file) }
    if !made.isEmpty {
      say(
        .passed(
          "gate: the manifest beside each of these changed during this run, by one-gate format or by another's save, so its "
            + "pins are of another manifest now, which one-gate test refuses: run the command of each:\n\(saidOf(made))"
        ))
    }
    if !before.isEmpty {
      say(
        .passed(
          "gate: SwiftPM did not go by these before this run either, so that is not of one-gate format, and one-gate test "
            + "refuses each: run the command of each:\n\(saidOf(before))"))
    }
    return !staleNow.isEmpty
  }
}

private func folder(of pins: String, in repository: String) -> String {
  let folder = folderHolding(pins)
  return folder.isEmpty ? repository : "\(repository)/\(folder)"
}

/// Each file git-crypt encrypts begins with these bytes.
private func isLockedByGitCrypt(_ file: String) throws -> Bool {
  try bytes(ofFile: file).starts(with: Data("\0GITCRYPT\0".utf8))
}

/// The file `pins` with what is wrong with it; nil where SwiftPM goes by it, as `reader` runs it.
private func stalePins(
  _ pins: String, repository: String, readBy reader: ReaderOfAManifest = .theSwiftThatRuns
) throws -> StalePins? {
  let package = folder(of: pins, in: repository)
  let manifests = try reader.manifests(in: package).map {
    (name: $0, hash: try sha256(of: "\(package)/\($0)"))
  }
  let text = try bytes(ofFile: "\(repository)/\(pins)")
  // a newer SwiftPM's form, whose pins are not known here, passes by its hash alone
  if let its = try? JSONDecoder().decode(FormAndHash.self, from: text), its.version > 3,
    manifests.contains(where: { $0.hash == its.originHash })
  {
    return nil
  }
  let read = originHash(in: text)
  if case .hash(let its) = read, manifests.contains(where: { $0.hash == its }) { return nil }
  // SwiftPM writes the form a manifest's tools version had, and the one with the hash came after 5.9
  let old = try manifests.map {
    (name: $0.name, tools: try toolsVersion(ofManifest: "\(package)/\($0.name)"))
  }.filter { $0.tools <= (5, 9, 0) }
  let names = old.map(\.name).joined(separator: " or ")
  let raised =
    old.isEmpty
    ? ""
    : (old.count == manifests.count ? "" : "where that Swift reads \(names), ")
      + "raise the swift-tools-version of \(names) to 5.10 or later first, as SwiftPM writes no originHash for "
      + old.map { "\($0.tools.0).\($0.tools.1)" }.joined(separator: " or ") + ", then "
  let by =
    try manifestsOfAVersion(in: package).isEmpty
    ? ""
    : "by \(try reader.said()) as another version may read another manifest here and write the hash of that (a file is of "
      + "one manifest alone: where a machine that runs the gate and the image of \(containerFile) have two versions that "
      + "read different ones, give both the same version), "
  let linkedTo = try? FileManager.default.destinationOfSymbolicLink(
    atPath: "\(repository)/\(pins)")
  let ofTheManifest =
    "and "
    + manifests.map { "the SHA-256 of the \($0.name) beside it is \($0.hash.prefix(12))…" }
    .joined(separator: ", ")
  let found: String
  switch read {
  case .notRead(let error):
    let why =
      try isASecretOfGitCrypts(pins, repository: repository)
      ? "the reason is not shown, as git-crypt encrypts the file and the reason may hold a value of a pin"
      : error
    let mend = wordsForPinsThatCannotBeRead(pins, linkedTo: linkedTo, first: raised + by)
    return StalePins(
      file: pins,
      line: "\(pins): it cannot be read, and SwiftPM stops at it (\(why)): \(mend)",
      keepsVersions: false
    )
  case .hash(let hash): found = "its originHash is \(hash.prefix(12))…, \(ofTheManifest)"
  case .missing:
    found =
      "it has no originHash that SwiftPM reads, which only version 3 of the form has, \(ofTheManifest)"
  }
  let ofTheLink =
    linkedTo == nil
    ? ""
    : "; it is a link, which the command makes a file of its own, and leaves the link's target as it is"
  let command = commandKeepingTheVersions(of: pins, isALink: linkedTo != nil)
  return StalePins(
    file: pins,
    line:
      "\(pins): \(found)\(ofTheLink): \(raised)\(by)\((raised + by).isEmpty ? "" : "run: ")\(command)",
    keepsVersions: true
  )
}

/// Whether git-crypt encrypts the file `pins`, or the one it leads to where it is a link, as git gives a link itself to
/// no filter.
private func isASecretOfGitCrypts(_ pins: String, repository: String) throws -> Bool {
  let root = URL(fileURLWithPath: repository).resolvingSymlinksInPath().path + "/"
  let held = URL(fileURLWithPath: "\(repository)/\(pins)").resolvingSymlinksInPath().path
  guard held.hasPrefix(root) else { return false }
  return try !secretsOfGitCrypt(
    among: [String(held.dropFirst(root.count))], repository: repository
  ).isEmpty
}

/// The first resolve goes by the file's versions and leaves them checked out in the build folder. With the file gone the
/// second finds nothing to choose and writes what is checked out, in the form with the hash and with no package that is
/// no longer taken. `swift package resolve` alone leaves the old hash where the versions stay. Where the first fails, the
/// file's text stays as it was. `rm -f`, as SwiftPM itself deletes the file of a package that takes no other any more.
///
/// What an earlier run left in the build folder goes first, as SwiftPM changes the pins by it before it resolves. Only
/// where the file is gone does it stay: that run was stopped after its `rm`, and the folder alone holds the versions.
///
/// SwiftPM writes through a link where a version changes, so a link is made a file first: `mv` puts it in the link's
/// place. The command asks whether it is one still, as by a second run it is a file, or gone.
private func commandKeepingTheVersions(of pins: String, isALink: Bool) -> String {
  let file = typedInAShell([pins])
  let own = "\(pins).own"
  let madeAFile =
    "if [ -L \(file) ]; then \(typedInAShell(["cp", "-L", pins, own])) && "
    + "\(typedInAShell(["mv", "-f", own, pins])); fi"
  let emptied = typedInAShell(["rm", "-rf", buildFolderOfTheMend(of: pins)])
  return
    ((isALink ? [madeAFile] : []) + [
      "if [ -e \(file) ]; then \(emptied); fi", resolve(pins), typedInAShell(["rm", "-f", pins]),
      resolve(pins), emptied,
    ]).joined(separator: " && ")
}

/// With neither the file nor a build folder SwiftPM takes the newest version of each package. `first` is what goes before
/// the command.
private func wordsForPinsThatCannotBeRead(
  _ pins: String, linkedTo: String?, first: String
) -> String {
  let folder = folderHolding(pins)
  let held =
    linkedTo.map { $0.hasPrefix("/") || folder.isEmpty ? $0 : "\(folder)/\($0)" } ?? pins
  let mend = buildFolderOfTheMend(of: pins)
  let command = [
    typedInAShell(["rm", "-rf", mend, pins]), resolve(pins), typedInAShell(["rm", "-rf", mend]),
  ].joined(separator: " && ")
  return "put back the text of a commit in which it can be read, and look again: "
    + typedInAShell(["git", "log", "--oneline", "--", held]) + " names the commits, and "
    + "git checkout <commit> -- \(typedInAShell([held])) puts back one's"
    + (linkedTo == nil ? "" : ", in the target of the link that \(pins) is")
    + ". Only where no commit has a text that can be read, \(first)take the newest version of each package that the "
    + "manifest allows"
    + (linkedTo == nil
      ? "" : ", in a file that takes the link's place and leaves its target as it is")
    + ": \(command)"
}

private func resolve(_ pins: String) -> String {
  let folder = folderHolding(pins)
  return typedInAShell([
    "swift", "package", "--package-path", folder.isEmpty ? "." : folder,
    "--scratch-path", buildFolderOfTheMend(of: pins), "resolve",
  ])
}

/// One of the mend's own, as the package's may hold what changes the result: `swift package edit` leaves a package there
/// that SwiftPM then keeps out of the file.
private func buildFolderOfTheMend(of pins: String) -> String {
  let folder = folderHolding(pins)
  return folder.isEmpty ? ".build/mend" : "\(folder)/.build/mend"
}

private enum OriginHash {
  case hash(String)
  case missing
  case notRead(String)
}

private struct FormAndHash: Decodable {
  let version: Int
  let originHash: String?
}

private func originHash(in pins: Data) -> OriginHash {
  do {
    return try JSONDecoder().decode(PinsSwiftPMReads.self, from: pins).originHash
      .map(OriginHash.hash) ?? .missing
  } catch {
    return .notRead("\(error)")
  }
}

/// What `ResolvedPackagesStorage` of SwiftPM 6.4.3 asks of a file's three forms; at any other it stops.
private struct PinsSwiftPMReads: Decodable {
  let originHash: String?

  private enum Key: CodingKey { case version, object, pins, originHash }
  private struct OfTheFirstForm: Decodable {
    struct Pin: Decodable {
      struct State: Decodable {
        let version: String?
        let revision: String
      }
      let repositoryURL: String
      let state: State
    }
    let pins: [Pin]
  }
  private struct Pin: Decodable {
    enum Kind: String, Decodable { case localSourceControl, remoteSourceControl, registry }
    struct State: Decodable { let version, branch, revision: String? }
    let identity: String
    let kind: Kind
    let location: String
    let state: State
  }

  init(from decoder: any Decoder) throws {
    let file = try decoder.container(keyedBy: Key.self)
    let form = try file.decode(Int.self, forKey: .version)
    func stops(at key: Key, _ why: String) -> DecodingError {
      .dataCorruptedError(forKey: key, in: file, debugDescription: why)
    }
    let key: Key
    let pins: [(identity: String, version: String?)]
    switch form {
    case 1:
      key = .object
      pins = try file.decode(OfTheFirstForm.self, forKey: key).pins.map {
        (identity(ofThePackageAt: $0.repositoryURL), $0.state.version)
      }
    case 2, 3:
      key = .pins
      pins = try file.decode([Pin].self, forKey: key).map { pin in
        // a branch is one only with its revision
        if pin.state.version == nil, pin.state.revision == nil {
          throw stops(at: key, "the pin of \(pin.identity) has neither a version nor a revision")
        }
        if pin.kind == .localSourceControl, !pin.location.hasPrefix("/") {
          throw stops(
            at: key, "the location of \(pin.identity), \(pin.location), is no path from the root")
        }
        return (pin.identity, pin.state.version)
      }
    default: throw stops(at: .version, "SwiftPM has no form \(form)")
    }
    var seen: Set<String> = []
    for (identity, version) in pins {
      if !seen.insert(identity.lowercased()).inserted {
        throw stops(
          at: key,
          "two pins have the identity \(identity)"
            + (form == 1 ? ", the last part of their addresses" : ""))
      }
      if let version, !isAVersion(version) {
        throw stops(
          at: key,
          "the version of \(identity) is \(version), and SwiftPM reads three numbers, as 1.0.0")
      }
    }
    originHash = form == 3 ? try file.decodeIfPresent(String.self, forKey: .originHash) : nil
  }
}

/// As `PackageIdentityParser` of SwiftPM reads it of an address: its last part with no `.git`.
private func identity(ofThePackageAt address: String) -> String {
  let last =
    (address.hasSuffix("/") ? address.dropLast() : address[...])
    .split(separator: "/", omittingEmptySubsequences: false).last ?? ""
  return String(last.hasSuffix(".git") ? last.dropLast(4) : last)
}

/// As `Version(versionString:)` of swift-tools-support-core parses one: three numbers that an `Int` holds, then what stands
/// behind a - and a +.
private func isAVersion(_ text: String) -> Bool {
  guard
    let match = text.wholeMatch(
      of: /([0-9]+)\.([0-9]+)\.([0-9]+)(?:-[0-9A-Za-z.\-]*)?(?:\+[0-9A-Za-z.\-]*)?/)
  else { return false }
  return [match.1, match.2, match.3].allSatisfy { Int($0) != nil }
}

/// The manifests of the package in `folder` that are for a version of Swift, `Package@swift-6.4.swift`, by their names.
private func manifestsOfAVersion(
  in folder: String
) throws -> [(version: SwiftVersionNumbers, name: String)] {
  try FileManager.default.contentsOfDirectory(atPath: folder).sorted().compactMap { name in
    name.wholeMatch(of: /Package@swift-(\d+(?:\.\d+){0,2})\.swift/).map {
      (version: numbers(of: $0.1), name: name)
    }
  }
}

/// The name of the manifest that SwiftPM reads of the package in `folder`, as `ManifestLoader.findManifest` of SwiftPM
/// 6.4.3 chooses it: the `Package@swift-….swift` of the Swift that runs, by its whole version, its first two numbers or
/// its first; else the newest one of an older Swift, where its tools version is above `Package.swift`'s or that asks for
/// a newer Swift; else `Package.swift`. `swift` is the version that runs, asked of it only where there is one to choose.
func manifestSwiftPMReads(
  in folder: String,
  swift: () throws -> SwiftVersionNumbers = versionOfTheSwiftThatRuns
) throws -> String {
  let regular = "Package.swift"
  let ofAVersion = try manifestsOfAVersion(in: folder)
  if ofAVersion.isEmpty { return regular }
  let running = try swift()
  for key in [
    "\(running.0).\(running.1).\(running.2)", "\(running.0).\(running.1)", "\(running.0)",
  ] {
    let name = "Package@swift-\(key).swift"
    if ofAVersion.contains(where: { $0.name == name }) { return name }
  }
  guard
    let newest = ofAVersion.filter({ $0.version <= running }).max(by: { $0.version < $1.version })
  else { return regular }
  let its = try toolsVersion(ofManifest: "\(folder)/\(newest.name)")
  let regulars = try toolsVersion(ofManifest: "\(folder)/\(regular)")
  return its > regulars || regulars > running ? newest.name : regular
}

private func versionOfTheSwiftThatRuns() throws -> SwiftVersionNumbers {
  try versionOfTheSwift(printing: try answer(["swift", "--version"]))
}

/// A snapshot, `6.5-dev-<commit>` as `swiftVersion` answers it, is 6.5.0, which its SwiftPM goes by.
func versionOfTheSwift(printing printed: String) throws -> SwiftVersionNumbers {
  guard let version = try swiftVersion(in: printed) else {
    throw Refused("swift --version printed no Swift version: \(printed)")
  }
  return numbers(of: version[...])
}

/// The version of a manifest's `// swift-tools-version:`, and 3.1, which SwiftPM takes, where there is none.
private func toolsVersion(ofManifest file: String) throws -> SwiftVersionNumbers {
  let text = String(decoding: try bytes(ofFile: file), as: UTF8.self)
  let first = text.drop(while: \.isWhitespace).prefix { !$0.isNewline }
  guard
    let match = first.prefixMatch(
      of: /\/\/\s*swift-tools-version:\s*(\d+(?:\.\d+){0,2})/.ignoresCase())
  else { return (3, 1, 0) }
  return numbers(of: match.1)
}

/// `6.4.3-dev` is 6.4.3.
private func numbers(of version: Substring) -> SwiftVersionNumbers {
  let all = version.split(separator: ".").prefix(3).map { Int($0.prefix(while: \.isNumber)) ?? 0 }
  let three = all + [0, 0, 0]
  return (three[0], three[1], three[2])
}
