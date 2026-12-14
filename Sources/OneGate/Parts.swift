import Foundation

/// A part of the gate, such as a server's or an SDK's. Its checks (format, build, rules) come first in `work`, and one that
/// fails ends the whole gate; its test steps come after them and every one runs, so one run shows every failure. Its
/// work throws only what `Steps` throws, so each check is named and timed, and states it, as Swift infers `any Error`
/// for a closure that tries: `Part("server") { (steps) throws(PartStopped) in ... }`. When a signal asks the gate to
/// end, the part unwinds (its `defer`s run), and no part runs after it.
public struct Part: Sendable {
  let name: String
  let work: @Sendable (Steps) throws(PartStopped) -> Void

  public init(_ name: String, work: @escaping @Sendable (Steps) throws(PartStopped) -> Void) {
    self.name = name
    self.work = work
  }
}

/// Why a part stopped: a check failed or was declared wrongly, its folder could not be made, or a signal asked the gate
/// to end. Only `Steps` makes one: a call that throws anything else in a part's work does not compile, and goes inside
/// `steps.check`.
public struct PartStopped: Error, CustomStringConvertible {
  public let description: String
  /// The check or step it stopped at, or `folder`; nil when a signal stopped it.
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
  /// The test steps the run runs.
  private let running: StepsRun
  /// The repository's files, which each path a step reads must name.
  private let files: [String]
  private let sayLine: (Line) -> Void
  private var ownFolder: String?
  fileprivate private(set) var failed: [String] = []
  fileprivate private(set) var skipped: [String] = []
  fileprivate private(set) var passed: [String] = []

  fileprivate init(
    of part: String, running: StepsRun, files: [String], say: @escaping (Line) -> Void
  ) {
    self.part = part
    self.running = running
    self.files = files
    self.sayLine = say
  }

  /// An empty folder of the part's own, the same on each ask: made at the first, and removed once the part's work has
  /// returned, its `defer`s run, whether it passed, stopped or a first signal ended it. One that cannot be made stops the
  /// part, or fails the check or the step that asked; one that cannot be removed fails the gate, and the next parts
  /// run.
  public var folder: String {
    get throws(PartStopped) {
      if let ownFolder { return ownFolder }
      let made = newFolder(for: part)
      do {
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
      } catch {
        throw PartStopped("the part's folder \(made.path) cannot be made: \(error)", at: "folder")
      }
      ownFolder = made.path
      return made.path
    }
  }

  /// Says `text` as a line of the part's own, passed, after the part's name as its other lines are.
  public func say(_ text: String) {
    sayLine(.passed("\(part): \(text)"))
  }

  /// Removes the part's folder, when it asked for one, and answers it when it cannot be removed.
  fileprivate func removeFolder() -> (folder: String, why: String)? {
    guard let ownFolder, FileManager.default.fileExists(atPath: ownFolder) else { return nil }
    do {
      try FileManager.default.removeItem(atPath: ownFolder)
      return nil
    } catch {
      return (ownFolder, "\(error)")
    }
  }

  /// Runs `work`, a check such as the layout or the build, and answers what it made; ends the gate when it throws.
  @discardableResult
  public func check<Made>(_ name: String, _ work: () throws -> Made) throws(PartStopped) -> Made {
    if let why = nameRefusal(name, of: "check") { throw PartStopped(why, at: name) }
    let began = ContinuousClock.now
    let made: Made
    do {
      try refuseIfInterrupted()
      made = try work()
      try refuseIfInterrupted()
    } catch {
      if isInterrupted { throw PartStopped("\(error)", at: nil) }
      throw PartStopped("\(name) failed after \(seconds(since: began))s: \(error)", at: name)
    }
    sayLine(.passed("\(part): \(name) passed (\(seconds(since: began))s)"))
    passed.append(name)
    return made
  }

  /// Runs `work`. `reads` names the files and folders, from the repository's root, whose change it tests: a quick run
  /// skips the step when none of them changed, and one that names none is always run. It throws when a signal asked
  /// the gate to end, so the part unwinds, its `defer`s cleaning up what it made, and the gate ends after it; and when
  /// `reads` is empty or names no file of the repository, which ends the gate as a failing check does. Answers what it
  /// made, or nil when it failed or was skipped.
  @discardableResult
  public func step<Made>(_ name: String, reads: [String]? = nil, _ work: () throws -> Made)
    throws(PartStopped) -> Made?
  {
    if let why = nameRefusal(name, of: "test step") { throw PartStopped(why, at: name) }
    if let reads {
      if reads.isEmpty {
        throw PartStopped(
          "the test step \(name) declares that it reads no path: name the paths it reads, or leave reads out so "
            + "that it always runs", at: name)
      }
      // one that names no file would never be seen to change; ./a and /a name none, as git lists every file from the
      // root, with no prefix
      for path in reads where !files.contains(where: { isInside($0, folder: path) }) {
        throw PartStopped(
          "the test step \(name) reads \(path), which names no file of the repository: name a file or folder "
            + "from its root, as git ls-files prints them", at: name)
      }
    }
    if case .quick(let changed) = running, let reads,
      !changed.contains(where: { path in reads.contains { isInside(path, folder: $0) } })
    {
      sayLine(.passed("\(part): \(name) skipped: nothing it reads changed since main"))
      skipped.append(name)
      return nil
    }
    let began = ContinuousClock.now
    do {
      try refuseIfInterrupted()
      let made = try work()
      try refuseIfInterrupted()
      sayLine(.passed("\(part): \(name) passed (\(seconds(since: began))s)"))
      passed.append(name)
      return made
    } catch {
      if isInterrupted { throw PartStopped("\(error)", at: nil) }
      sayLine(.failed("\(part): \(name) failed after \(seconds(since: began))s: \(error)"))
      failed.append("\(part)/\(name)")
      return nil
    }
  }
}

private func seconds(since began: ContinuousClock.Instant) -> Int64 {
  (ContinuousClock.now - began).components.seconds
}

/// Why a name of a part, a check or a test step is refused, or nil: one that is empty or holds a space or a slash. The
/// gate's lines list them with spaces between, a part's with its own after a slash, and the record the parts'.
func nameRefusal(_ name: String, of kind: String) -> String? {
  // by scalars: a mark that combines with a slash makes a Character no slash is equal to
  guard
    name.isEmpty || name.unicodeScalars.contains(where: { $0.properties.isWhitespace || $0 == "/" })
  else { return nil }
  return
    "the \(kind) name \"\(name)\" is empty or holds a space or a slash: join its words with -, as the gate's "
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

/// Which test steps a run runs: every one, or a quick run's, those that read a path of `changed`, the files changed
/// since main.
enum StepsRun: Sendable {
  case every
  case quick(changed: [String])
}

/// Runs each part, its test steps as `running` says. A part whose test steps
/// failed, or whose folder cannot be removed, lets the next ones run; one that stopped at a check, or after a signal
/// asked the gate to end, ends the run. Answers why the run failed, empty when it passed, and the steps it skipped;
/// refuses the run a signal ended, saying nothing of it but a folder it could not remove.
func runParts(
  _ parts: [Part], running: StepsRun, files: [String], say: @escaping (Line) -> Void
) throws(Refused) -> (
  ends: [String], skipped: [String]
) {
  var failed: [String] = []
  var skipped: [String] = []
  var left: [String] = []
  var ends: [String] = []
  for part in parts {
    let steps = Steps(of: part.name, running: running, files: files, say: say)
    var stopped: PartStopped?
    do {
      try part.work(steps)
    } catch {
      stopped = error
    }
    let unremoved = steps.removeFolder()
    // said though a signal ended the run: the folder is left either way
    if let unremoved {
      say(
        .failed("\(part.name): \(unremoved.folder) cannot be removed: \(unremoved.why): delete it"))
      left.append(unremoved.folder)
    }
    // a signal after the part's last step, in a check or a defer, ends the run before the next part
    if isInterrupted { throw interruptedRefusal() }
    failed += steps.failed
    if let stopped {
      say(.failed("\(part.name): \(stopped)"))
      ends.append("stopped at \(part.name)/\(stopped.at ?? "")")
      break
    }
    skipped += steps.skipped.map { "\(part.name)/\($0)" }
    if steps.failed.isEmpty, unremoved == nil {
      say(.passed("\(part.name): \(summary(passed: steps.passed, skipped: steps.skipped))"))
    }
  }
  if !failed.isEmpty {
    ends.append("failed at \(failed.joined(separator: " "))")
  }
  ends += left.map { "left \($0), which cannot be removed: delete it" }
  return (ends, skipped)
}

/// What a part's last line says of it: the checks and test steps that passed and those a quick run skipped, in their
/// order.
func summary(passed: [String], skipped: [String]) -> String {
  let said = [
    passed.isEmpty ? nil : "passed \(passed.joined(separator: " "))",
    skipped.isEmpty ? nil : "skipped \(skipped.joined(separator: " "))",
  ].compactMap { $0 }
  return said.isEmpty ? "passed, with no check or test step" : said.joined(separator: "; ")
}
