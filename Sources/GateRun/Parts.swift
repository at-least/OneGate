/// A part of the gate, such as a server's or an SDK's. Its checks (format, build, rules) come first in `work`, and one that
/// throws ends the whole gate; its test steps come after them and every one runs, so one run shows every failure. When a
/// signal asks the gate to end, after `cleanUpWhenInterrupted()`, the part unwinds (its `defer`s run) before the gate
/// exits.
public struct Part: Sendable {
  let name: String
  /// What its last line says was clean.
  let holds: String
  let work: @Sendable (TestSteps) throws -> Void

  public init(_ name: String, holds: String, work: @escaping @Sendable (TestSteps) throws -> Void) {
    self.name = name
    self.holds = holds
    self.work = work
  }
}

/// A line the gate says: what passed goes to standard output, what did not to standard error.
public enum Line: Equatable, Sendable {
  case passed(String)
  case failed(String)
}

/// The test steps of a part: one that throws is noted, and the next ones run. Each that runs says how many seconds it
/// took.
public final class TestSteps {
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

  /// Runs `work`. `reads` names the files and folders, from the repository's root, whose change it tests: a quick run
  /// skips the step when none of them changed, and one that names none is always run. It throws when a signal asked
  /// the gate to end, so the part unwinds, its `defer`s cleaning up what it made, and the gate ends after it; and when
  /// `reads` is empty or names no file of the repository, which ends the gate as a failing check does.
  public func step(_ name: String, reads: [String]? = nil, _ work: () throws -> Void) throws {
    if let reads {
      if reads.isEmpty {
        throw Refused(
          "the step \(name) declares that it reads no path: name the paths it reads, or leave reads out so that it "
            + "always runs")
      }
      for path in reads {
        try refuseAPathOfNoFile(path, files, of: "the step \(name)")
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
    func seconds() -> Int64 { (ContinuousClock.now - began).components.seconds }
    do {
      try refuseIfInterrupted()
      try work()
      try refuseIfInterrupted()
      say(.passed("\(part): \(name) passed (\(seconds())s)"))
    } catch {
      if isInterrupted { throw error }
      say(.failed("\(part): \(name) failed after \(seconds())s: \(error)"))
      failed.append("\(part)/\(name)")
    }
  }
}

/// Whether `path` is `folder` or inside it: `Sources` holds `Sources/a`, not `SourcesX`.
func isInside(_ path: String, folder: String) -> Bool {
  var folder = Substring(folder)
  while folder.last == "/" { folder.removeLast() }
  return path == folder || path.hasPrefix(folder + "/")
}

/// Refuses `path`, which `owner` reads, unless it is one of `files` or a folder of them: one that names nothing
/// would never be seen to change.
func refuseAPathOfNoFile(_ path: String, _ files: [String], of owner: String) throws {
  // ./a and /a name none: git lists every file from the root, with no prefix
  guard files.contains(where: { isInside($0, folder: path) }) else {
    throw Refused(
      "\(owner) reads \(path), which names no file of the repository: name a file or folder from its root, as "
        + "git ls-files prints them")
  }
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
    let steps = TestSteps(of: part.name, changed: changed, files: files, say: say)
    do {
      try part.work(steps)
    } catch {
      exitIfInterrupted()
      say(.failed("\(part.name): \(error)"))
      failed += steps.failed
      ends.append("stopped at a check of \(part.name)")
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
