import Foundation

/// The file this program was started from, by the name it was started by, as a run that goes on for hours looks at it again:
/// a new version is installed beside the old one and the name, a link, given to it, so the file the process runs from stays
/// as it was.
struct ProgramOfARun {
  /// The path that was named, with its links.
  let path: String
  private let hash: String
  private var identity: Identity?

  /// What of a file changes where another takes its place, so that its bytes are read again only then.
  private struct Identity: Equatable {
    let volume: Int?
    let file: Int?
    let size: Int?
    let written: Date?

    /// nil where no file is at `path`, past its links. One that cannot be looked at is an error, as nil would tell its
    /// reader that the program is gone.
    init?(_ path: String) throws(NotRead) {
      let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
      guard let given = try attributesIfThere(at: resolved) else { return nil }
      volume = (given[.systemNumber] as? NSNumber)?.intValue
      file = (given[.systemFileNumber] as? NSNumber)?.intValue
      size = (given[.size] as? NSNumber)?.intValue
      written = given[.modificationDate] as? Date
    }
  }

  /// `name` is the first word the program was started with, which a shell looks up on the PATH where it holds no /; one that
  /// leads to another file than the process runs from, as a program that starts another may give any, is not gone by.
  init(startedAs name: String) throws {
    let own = try ownProgram()
    let named = name.contains("/") ? name : (try? programOnPath(name)) ?? own
    let isOwn = URL(fileURLWithPath: named).resolvingSymlinksInPath().path == own
    path = isOwn ? URL(fileURLWithPath: named).path : own
    identity = try Identity(path)
    hash = try sha256(of: own)
  }

  /// Why the program at its path is another version than this one, or nil: other bytes than when the run began, or no file.
  mutating func whyReplaced() throws -> String? {
    guard let now = try Identity(path) else {
      return "there is no \(path) any more, the program this run was started by"
    }
    if now == identity { return nil }
    guard try sha256(of: URL(fileURLWithPath: path).resolvingSymlinksInPath().path) == hash else {
      return "\(path), the program this run was started by, is another version now"
    }
    identity = now
    return nil
  }
}
