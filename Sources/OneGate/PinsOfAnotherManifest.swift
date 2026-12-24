import Foundation

/// The version that a manifest's first line or a version-specific manifest's name gives, a number left out as 0.
typealias SwiftVersionNumbers = (Int, Int, Int)

/// Refuses each `Package.resolved` with a `Package.swift` beside it that SwiftPM does not go by: one whose `originHash`
/// is not the hash of the manifest SwiftPM reads there, or that has none. SwiftPM then says nothing, and a build whose
/// build folder does not hold the packages resolves anew and asks each one's address, which refuses a container with no
/// key.
///
/// One with no `Package.swift` beside it is an Xcode project's or workspace's, whose `originHash` is of no manifest. Either
/// file may be a link, as SwiftPM reads through it. One that git-crypt keeps encrypted here is refused with the words to
/// unlock it, as a command that makes a file anew would put another in place of one that may be right.
func refusePinsOfAnotherManifest(repository: String, frozen: Set<String>) throws {
  let looked = try files(under: ["."], endingIn: "Package.resolved", repository: repository)
    .filter {
      ($0 as NSString).lastPathComponent == "Package.resolved" && !frozen.contains($0)
        && !isInAFolderLeftOut($0, hiddenFoldersRead: true)
        && FileManager.default.fileExists(
          atPath: "\(folder(of: $0, in: repository))/Package.swift")
    }
  let locked = try looked.filter { try isLockedByGitCrypt("\(repository)/\($0)") }
  let stale = try looked.filter { !locked.contains($0) }
    .compactMap { try whyItsPinsAreNotGoneBy($0, repository: repository) }
  var refused = locked.map {
    "\($0): it cannot be read, and SwiftPM stops at it, as git-crypt encrypts it and this checkout is locked: unlock it by "
      + "git-crypt unlock, or git-crypt unlock <the key's file> where its key is in a file, and do not delete it, as what "
      + "it holds is not known to be wrong"
  }
  if !stale.isEmpty {
    let ofTheVersionsKept =
      stale.contains(where: \.keepsVersions)
      ? ". The command that resolves twice has the same result whatever the build folder holds: the hash is the "
        + "manifest's as it is then, each version in the file stays where the manifest still allows it, and only what the "
        + "manifest no longer allows or newly asks for is resolved. The first resolve takes the file's versions into a "
        + "build folder of the command's own, .build/mend of the package, and the second writes the file from there, as "
        + "swift package resolve alone leaves the old hash where the versions stay"
      : ""
    refused.append(
      "\(stale.map(\.line).joined(separator: "\n"))\nSwiftPM writes the SHA-256 of the manifest a Package.resolved was "
        + "made from into it as originHash, and goes by its versions only while that is the manifest's own, a comment's "
        + "change included: with each such file every build whose build folder does not hold the packages yet, as in a "
        + "clone or a container, resolves anew and asks every package's address for updates, so it fails with no network "
        + "or key, and where the manifest no longer allows a version there it takes another and says nothing. Run each "
        + "command in the repository's root" + ofTheVersionsKept)
  }
  if !refused.isEmpty { throw Refused(refused.joined(separator: "\n")) }
}

private func folder(of pins: String, in repository: String) -> String {
  let folder = (pins as NSString).deletingLastPathComponent
  return folder.isEmpty ? repository : "\(repository)/\(folder)"
}

/// Each file git-crypt encrypts begins with these bytes.
private func isLockedByGitCrypt(_ file: String) throws -> Bool {
  try bytes(ofFile: file).starts(with: Data("\0GITCRYPT\0".utf8))
}

/// What is wrong with the file `pins` and what mends it, and whether that keeps the file's versions; nil where SwiftPM
/// goes by it.
private func whyItsPinsAreNotGoneBy(
  _ pins: String, repository: String
) throws -> (line: String, keepsVersions: Bool)? {
  let package = folder(of: pins, in: repository)
  let manifest = try manifestSwiftPMReads(in: package)
  let now = try sha256(of: "\(package)/\(manifest)")
  let text = try bytes(ofFile: "\(repository)/\(pins)")
  // before its form is looked at, so that a newer SwiftPM's form passes
  if (try? JSONDecoder().decode(OriginHashAlone.self, from: text))?.originHash == now { return nil }
  let found: String
  var canBeRead = true
  switch originHash(in: text) {
  case .hash(let hash):
    found =
      "its originHash is \(hash.prefix(12))…, and the SHA-256 of the \(manifest) beside it is \(now.prefix(12))…"
  case .missing:
    found =
      "it has no originHash, as SwiftPM wrote it in an older form, and the SHA-256 of the \(manifest) beside it is "
      + "\(now.prefix(12))…"
  case .notRead(let why):
    canBeRead = false
    found =
      "it cannot be read, and SwiftPM stops at it (\(why)), and the SHA-256 of the \(manifest) beside it is \(now.prefix(12))…"
  }
  let version = try toolsVersion(ofManifest: "\(package)/\(manifest)")
  // SwiftPM writes the form a manifest's tools version had, and the one with the hash came after 5.9
  let raised =
    version > (5, 9, 0)
    ? ""
    : "raise the swift-tools-version of \(manifest) to 5.10 or later first, as SwiftPM writes no originHash for "
      + "\(version.0).\(version.1), then "
  let linkedTo = try? FileManager.default.destinationOfSymbolicLink(
    atPath: "\(repository)/\(pins)")
  let ofTheLink =
    linkedTo == nil
    ? ""
    : "; it is a link, which the command makes a file of its own, and leaves the link's target as it is"
  let mend =
    canBeRead
    ? commandKeepingTheVersions(of: pins, isALink: linkedTo != nil)
    : wordsForPinsThatCannotBeRead(pins, linkedTo: linkedTo)
  return (line: "\(pins): \(found)\(ofTheLink): \(raised)\(mend)", keepsVersions: canBeRead)
}

/// The first resolve goes by the file's versions and leaves them checked out in the build folder. With the file gone the
/// second finds nothing to choose and writes what is checked out, in the form with the hash and with no package that is
/// no longer taken. Where the first fails, the file's text stays as it was. `rm -f`, as SwiftPM itself deletes the file
/// of a package that takes no other any more.
///
/// SwiftPM writes through a link where a version changes, so a link is made a file first: `mv` puts it in the link's
/// place. The command asks whether it is one still, as by a second run it is a file, or gone.
private func commandKeepingTheVersions(of pins: String, isALink: Bool) -> String {
  let resolve = typedInAShell(swiftPackage(of: pins) + ["resolve"])
  let own = "\(pins).own"
  let madeAFile =
    "if [ -L \(typedInAShell([pins])) ]; then \(typedInAShell(["cp", "-L", pins, own])) && "
    + "\(typedInAShell(["mv", "-f", own, pins])); fi"
  return ((isALink ? [madeAFile] : []) + [resolve, typedInAShell(["rm", "-f", pins]), resolve])
    .joined(separator: " && ")
}

/// The command takes `update` and not `resolve`, which with no file keeps the versions its build folder happens to hold.
private func wordsForPinsThatCannotBeRead(_ pins: String, linkedTo: String?) -> String {
  let folder = (pins as NSString).deletingLastPathComponent
  let held =
    linkedTo.map { $0.hasPrefix("/") || folder.isEmpty ? $0 : "\(folder)/\($0)" } ?? pins
  return "put back the text of a commit in which it can be read, and look again: "
    + typedInAShell(["git", "log", "--oneline", "--", held]) + " names the commits, and "
    + "git checkout <commit> -- \(typedInAShell([held])) puts back one's; where there is none, take the newest version "
    + "of each package that the manifest allows by \(typedInAShell(["rm", "-f", pins])) && "
    + typedInAShell(swiftPackage(of: pins) + ["update"])
}

/// In a build folder of the mend's own, as the package's may hold what changes the result: `swift package edit` leaves a
/// package there that SwiftPM then keeps out of the file.
private func swiftPackage(of pins: String) -> [String] {
  let folder = (pins as NSString).deletingLastPathComponent
  return [
    "swift", "package", "--package-path", folder.isEmpty ? "." : folder,
    "--scratch-path", folder.isEmpty ? ".build/mend" : "\(folder)/.build/mend",
  ]
}

private enum OriginHash {
  case hash(String)
  case missing
  case notRead(String)
}

private struct OriginHashAlone: Decodable { let originHash: String? }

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
      struct State: Decodable { let revision: String }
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
    switch form {
    case 1: _ = try file.decode(OfTheFirstForm.self, forKey: .object)
    case 2, 3: _ = try file.decode([Pin].self, forKey: .pins)
    default:
      throw DecodingError.dataCorruptedError(
        forKey: .version, in: file, debugDescription: "SwiftPM has no form \(form)")
    }
    originHash = form == 3 ? try file.decodeIfPresent(String.self, forKey: .originHash) : nil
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
  var ofAVersion: [(version: SwiftVersionNumbers, name: String)] = []
  for name in try FileManager.default.contentsOfDirectory(atPath: folder).sorted() {
    guard let match = name.wholeMatch(of: /Package@swift-(\d+(?:\.\d+){0,2})\.swift/) else {
      continue
    }
    ofAVersion.append((version: numbers(of: match.1), name: name))
  }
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
