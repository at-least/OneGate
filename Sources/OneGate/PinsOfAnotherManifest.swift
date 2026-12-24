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
/// unlock it, as the command that makes a file anew would put another in place of one that may be right.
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
    refused.append(
      "\(stale.joined(separator: "\n"))\nSwiftPM writes the SHA-256 of the manifest a Package.resolved was made from "
        + "into it as originHash, and goes by its versions only while that is the manifest's own, a comment's change "
        + "included: with each such file every build whose build folder does not hold the packages yet, as in a clone or a "
        + "container, resolves anew and asks every package's address for updates, so it fails with no network or key, and "
        + "where the manifest no longer allows a version there it takes another and says nothing. Run the command its line gives in the repository's root: the file goes first, as swift "
        + "package resolve alone leaves the old hash where the versions stay. A version of a range may be newer after "
        + "it, so read what changed in the file before it is committed")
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

/// What is wrong with the file `pins` and the command that mends it, nil where SwiftPM goes by it.
private func whyItsPinsAreNotGoneBy(_ pins: String, repository: String) throws -> String? {
  let package = folder(of: pins, in: repository)
  let manifest = try manifestSwiftPMReads(in: package)
  let now = try sha256(of: "\(package)/\(manifest)")
  let found: String
  switch originHash(in: try bytes(ofFile: "\(repository)/\(pins)")) {
  case .hash(now): return nil
  case .hash(let hash):
    found =
      "its originHash is \(hash.prefix(12))…, and the SHA-256 of the \(manifest) beside it is \(now.prefix(12))…"
  case .missing:
    found =
      "it has no originHash, as SwiftPM wrote it in an older form, and the SHA-256 of the \(manifest) beside it is "
      + "\(now.prefix(12))…"
  case .notRead(let why):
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
  let isALink =
    (try? FileManager.default.destinationOfSymbolicLink(atPath: "\(repository)/\(pins)")) != nil
  let ofTheLink =
    isALink
    ? "; it is a link, which the command makes a file of its own, and leaves the link's target as it is"
    : ""
  let folder = (pins as NSString).deletingLastPathComponent
  let command =
    typedInAShell(["rm", pins]) + " && "
    + typedInAShell([
      "swift", "package", "--package-path", folder.isEmpty ? "." : folder, "resolve",
    ])
  return "\(pins): \(found)\(ofTheLink): \(raised)\(command)"
}

private enum OriginHash {
  case hash(String)
  case missing
  case notRead(String)
}

private func originHash(in pins: Data) -> OriginHash {
  struct Pins: Decodable { let originHash: String? }
  do {
    return try JSONDecoder().decode(Pins.self, from: pins).originHash.map(OriginHash.hash)
      ?? .missing
  } catch {
    return .notRead("\(error)")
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
