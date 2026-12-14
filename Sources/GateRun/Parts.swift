/// A part of the gate, such as a server's or an SDK's. Its checks (format, build, rules) come first in `work`, and one that
/// fails ends the whole gate; its test steps come after them and every one runs, so one run shows every failure. Its
/// work throws only what `Steps` throws, so each check is named and timed. When a signal asks the gate to end, after
/// `cleanUpWhenInterrupted()`, the part unwinds (its `defer`s run) before the gate exits.
public struct Part: Sendable {
  let name: String
  /// What its last line says was clean.
  let holds: String
  let work: @Sendable (Steps) throws(PartStopped) -> Void

  public init(
    _ name: String, holds: String, work: @escaping @Sendable (Steps) throws(PartStopped) -> Void
  ) {
    self.name = name
    self.holds = holds
    self.work = work
  }
}

/// Why a part stopped: a check failed or was declared wrongly, or a signal asked the gate to end. Only `Steps` makes
/// one: a call that throws anything else in a part's work does not compile, and goes inside `steps.check`.
public struct PartStopped: Error, CustomStringConvertible {
  public let description: String
  /// The check or step it stopped at; nil when a signal stopped it.
  let at: String?

  fileprivate init(_ description: String, at: String?) {
    self.description = description
    self.at = at
  }
}

/// A line the gate says: what passed goes to standard output, what did not to standard error.
public enum Line: Equatable, Sendable {
  case passed(String)
  case failed(String)
}

/// The checks and the test steps of a part, each named with one word and saying how many seconds it took: a check that
/// fails ends the gate; a test step that fails is noted, and the next ones run.
public final class Steps {
  private let part: String
  /// The paths changed since main in a quick run; nil in a run of every step.
  private let changed: [String]?
  /// The repository's files, which each path a step reads must name.
  private let files: [String]
  private let say: (Line) -> Void
  fileprivate private(set) var failed: [String] = []
  fileprivate private(set) var skipped: [String] = []

  fileprivate init(
    of part: String, changed: [String]?, files: [String], say: @escaping (Line) -> Void
  ) {
    self.part = part
    self.changed = changed
    self.files = files
    self.say = say
  }

  /// Runs `work`, a check such as the layout or the build, and ends the gate when it throws.
  public func check(_ name: String, _ work: () throws -> Void) throws(PartStopped) {
    if let why = nameRefusal(name, of: "check") { throw PartStopped(why, at: name) }
    let began = ContinuousClock.now
    do {
      try refuseIfInterrupted()
      try work()
      try refuseIfInterrupted()
    } catch {
      if isInterrupted { throw PartStopped("\(error)", at: nil) }
      throw PartStopped("\(name) failed after \(seconds(since: began))s: \(error)", at: name)
    }
    say(.passed("\(part): \(name) passed (\(seconds(since: began))s)"))
  }

  /// Runs `work`. `reads` names the files and folders, from the repository's root, whose change it tests: a quick run
  /// skips the step when none of them changed, and one that names none is always run. It throws when a signal asked
  /// the gate to end, so the part unwinds, its `defer`s cleaning up what it made, and the gate ends after it; and when
  /// `reads` is empty or names no file of the repository, which ends the gate as a failing check does.
  public func step(_ name: String, reads: [String]? = nil, _ work: () throws -> Void)
    throws(PartStopped)
  {
    if let why = nameRefusal(name, of: "test step") { throw PartStopped(why, at: name) }
    if let reads {
      if reads.isEmpty {
        throw PartStopped(
          "the step \(name) declares that it reads no path: name the paths it reads, or leave reads out so that it "
            + "always runs", at: name)
      }
      for path in reads {
        if let why = pathRefusal(path, files, of: "the step \(name)") {
          throw PartStopped(why, at: name)
        }
      }
    }
    if let changed, let reads,
      !changed.contains(where: { path in reads.contains { isInside(path, folder: $0) } })
    {
      say(.passed("\(part): \(name) skipped: nothing it reads changed since main"))
      skipped.append("\(part)/\(name)")
      return
    }
    let began = ContinuousClock.now
    do {
      try refuseIfInterrupted()
      try work()
      try refuseIfInterrupted()
      say(.passed("\(part): \(name) passed (\(seconds(since: began))s)"))
    } catch {
      if isInterrupted { throw PartStopped("\(error)", at: nil) }
      say(.failed("\(part): \(name) failed after \(seconds(since: began))s: \(error)"))
      failed.append("\(part)/\(name)")
    }
  }
}

private func seconds(since began: ContinuousClock.Instant) -> Int64 {
  (ContinuousClock.now - began).components.seconds
}

/// Why a name of a part, a check or a test step is refused, or nil: one that is empty or holds a space or a slash. The
/// gate's lines list them with spaces between, a part's with its own after a slash, and the record the parts'.
func nameRefusal(_ name: String, of kind: String) -> String? {
  guard name.isEmpty || name.contains(where: { $0.isWhitespace || $0 == "/" }) else { return nil }
  return
    "the \(kind) name \"\(name)\" is empty or holds a space or a slash: name it with one word, as the gate's "
    + "lines list names with spaces between, a part's with its own after a slash"
}

/// Whether `path` is `folder` or inside it: `Sources` holds `Sources/a`, not `SourcesX`. By bytes, as git lists them: a
/// mark that combines with the slash before it makes no other folder.
func isInside(_ path: String, folder: String) -> Bool {
  var folder = Array(folder.utf8)
  while folder.last == UInt8(ascii: "/") { folder.removeLast() }
  let bytes = Array(path.utf8)
  return bytes == folder
    || (bytes.starts(with: folder) && bytes.dropFirst(folder.count).first == UInt8(ascii: "/"))
}

/// Why `path`, which `owner` reads, is refused, or nil: unless it is one of `files` or a folder of them, it names
/// nothing and would never be seen to change.
func pathRefusal(_ path: String, _ files: [String], of owner: String) -> String? {
  // ./a and /a name none: git lists every file from the root, with no prefix
  guard files.contains(where: { isInside($0, folder: path) }) else {
    return
      "\(owner) reads \(path), which names no file of the repository: name a file or folder from its root, "
      + "as git ls-files prints them"
  }
  return nil
}

/// Runs each part, its test steps all or, given the paths `changed`, those that read one. A part whose test steps
/// failed lets the next ones run; one that stopped at a check ends the run. Answers why the run failed, empty when it
/// passed, and the steps it skipped.
func runParts(
  _ parts: [Part], changed: [String]?, files: [String], say: @escaping (Line) -> Void
) -> (
  ends: [String], skipped: [String]
) {
  var failed: [String] = []
  var skipped: [String] = []
  var ends: [String] = []
  for part in parts {
    let steps = Steps(of: part.name, changed: changed, files: files, say: say)
    do {
      try part.work(steps)
    } catch {
      exitIfInterrupted()
      say(.failed("\(part.name): \(error)"))
      failed += steps.failed
      ends.append("stopped at \(part.name)/\(error.at ?? "")")
      break
    }
    // a signal after the part's last step, in a check or a defer, ends the gate before the next part
    exitIfInterrupted()
    failed += steps.failed
    skipped += steps.skipped
    if steps.failed.isEmpty {
      let skips = steps.skipped.isEmpty ? "" : ", skipping \(steps.skipped.joined(separator: " "))"
      say(.passed("\(part.name): \(part.holds) clean\(skips)"))
    }
  }
  if !failed.isEmpty {
    ends.append("failed at \(failed.joined(separator: " "))")
  }
  return (ends, skipped)
}
