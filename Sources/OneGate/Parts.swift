import Foundation

/// A system a gate runs on.
public enum GateSystem: String, Sendable, CaseIterable {
  case linux = "Linux"
  case macOS

  /// The one this process runs on.
  public static var current: GateSystem {
    #if os(macOS)
      .macOS
    #else
      .linux
    #endif
  }
}

public struct Part: Sendable {
  public let name: String
  let system: GateSystem?
  let work: @Sendable (Steps) throws(PartStopped) -> Void

  /// `on` is the one system that runs the part, nil when each does: the others say that they leave it to that one,
  /// where a part left out by `#if os(…)` is missed by nobody.
  public init(
    _ name: String, on system: GateSystem? = nil,
    work: @escaping @Sendable (Steps) throws(PartStopped) -> Void
  ) {
    self.name = name
    self.system = system
    self.work = work
  }
}

public struct PartStopped: Error, CustomStringConvertible {
  public let description: String
  let at: String?

  fileprivate init(_ description: String, at: String?) {
    self.description = description
    self.at = at
  }
}

public enum Line: Equatable, Sendable {
  case passed(String)
  case failed(String)
}

public final class Steps: ~Sendable {
  private let part: String
  private let system: GateSystem?
  private let running: StepsRun
  private let files: [String]
  private let root: String
  private let passes: StepPasses?
  private let sayLine: (Line) -> Void
  private var ownFolder: String?
  fileprivate private(set) var failed: [String] = []
  fileprivate private(set) var skipped: [String] = []
  fileprivate private(set) var passed: [String] = []
  fileprivate private(set) var elsewhere: [(step: String, system: GateSystem)] = []

  fileprivate init(
    of part: Part, running: StepsRun, files: [String], root: String, passes: StepPasses?,
    say: @escaping (Line) -> Void
  ) {
    self.part = part.name
    system = part.system
    self.running = running
    self.files = files
    self.root = root
    self.passes = passes
    self.sayLine = say
  }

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

  public func say(_ text: String) {
    sayLine(.passed("\(part): \(text)"))
  }

  fileprivate func removeFolder() -> (folder: String, why: String)? {
    guard let ownFolder, FileManager.default.fileExists(atPath: ownFolder) else { return nil }
    do {
      try removeTemporary(ownFolder)
      tellOfTheEnd(deleted: "the folder \(ownFolder)")
      return nil
    } catch {
      tellOfTheEnd(left: "the folder \(ownFolder), which cannot be removed: \(error)")
      return (ownFolder, "\(error)")
    }
  }

  @discardableResult
  public func check<Made>(_ name: String, _ work: () throws -> Made) throws(PartStopped) -> Made {
    if let why = nameRefusal(name, of: "check") { throw PartStopped(why, at: name) }
    let began = ContinuousClock.now
    let killed = killedForMemory()
    let made: Made
    do {
      try refuseIfInterrupted()
      made = try during("the check \(part)/\(name)", work)
      try refuseIfInterrupted()
    } catch {
      if isInterrupted { throw PartStopped("\(error)", at: nil) }
      RunTimer.current?.step("\(part)/\(name)", since: began, passed: false)
      let memory = memoryKillsSaid(before: killed, after: killedForMemory())
      throw PartStopped(
        "\(name) failed after \(seconds(since: began))s: \(error)\(memory)", at: name)
    }
    RunTimer.current?.step("\(part)/\(name)", since: began, passed: true)
    sayLine(.passed("\(part): \(name) passed (\(seconds(since: began))s)"))
    passed.append(name)
    return made
  }

  /// `onlyInAll` is for a step too slow for each commit, or one that takes another machine: `gate test` skips it, but
  /// where it failed for the last commit, so that its mend is tried.
  @discardableResult
  public func step<Made>(
    _ name: String, on system: GateSystem? = nil, reads: [String]? = nil, onlyInAll: Bool = false,
    writtenIn file: String = #filePath, _ work: () throws -> Made
  ) throws(PartStopped) -> Made? {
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
    if onlyInAll, reads == nil {
      throw PartStopped(
        "the test step \(name) runs in gate test --all alone and declares no reads, which its last end is kept for: "
          + "name the paths it reads", at: name)
    }
    if let system, let partSystem = self.system, system != partSystem {
      throw PartStopped(
        "the test step \(name) is for \(system.rawValue) in a part for \(partSystem.rawValue) alone, so it runs on "
          + "none: give the part no system, or the step none", at: name)
    }
    if let system, system != .current {
      sayLine(.passed("\(part): \(name) not run here, as it is left to \(system.rawValue)"))
      elsewhere.append((name, system))
      return nil
    }
    // the step's own code is read too: what it runs, and with which words
    let read = reads.map { $0 + [placeOfAStep(writtenIn: file, files: files, root: root)] }
      .map { paths in paths.filter { path in files.contains { isInside($0, folder: path) } } }
    if case .changed(let since) = running, let read {
      let why: String? =
        switch passes?.passed(name, of: part, reading: read) {
        case true?: "it passed for the files it reads"
        // whatever changed since the last pass of all: that run may have been the one it failed
        case false?: nil
        case nil where onlyInAll:
          passes?.failedForTheLastCommit(name, of: part, reading: read) == true
            ? nil : "it runs in gate test --all alone"
        case nil:
          since.flatMap { since in
            since.paths.contains { readsHold(read, $0) }
              ? nil
              : "nothing it reads changed since \(since.commit), the last commit every step passed for"
          }
        }
      if let why {
        sayLine(.passed("\(part): \(name) skipped: \(why)"))
        skipped.append(name)
        return nil
      }
    }
    let began = ContinuousClock.now
    let killed = killedForMemory()
    let beganAt = Date().timeIntervalSince1970
    defer {
      if case .traced(let noted) = running {
        do {
          try noted.note(
            StepRan(
              part: part, step: name, reads: read, began: beganAt,
              ended: Date().timeIntervalSince1970))
        } catch { sayLine(.failed("\(part): \(name) is not noted for gate reads: \(error)")) }
      }
    }
    do {
      try refuseIfInterrupted()
      let made = try during("the step \(part)/\(name)", work)
      try refuseIfInterrupted()
      RunTimer.current?.step("\(part)/\(name)", since: began, passed: true)
      sayLine(.passed("\(part): \(name) passed (\(seconds(since: began))s)"))
      passed.append(name)
      if let read { passes?.note(name, of: part, reading: read, passed: true) }
      return made
    } catch {
      if isInterrupted { throw PartStopped("\(error)", at: nil) }
      RunTimer.current?.step("\(part)/\(name)", since: began, passed: false)
      let memory = memoryKillsSaid(before: killed, after: killedForMemory())
      sayLine(
        .failed("\(part): \(name) failed after \(seconds(since: began))s: \(error)\(memory)"))
      if case .all(let since?) = running, let read,
        !since.paths.contains(where: { readsHold(read, $0) })
      {
        sayLine(
          .failed(
            "\(part): \(name) reads none of the files changed since \(since.commit), the last commit every step "
              + "passed for, so each run of the changed steps since skipped it: when its failure comes from a file "
              + "of those, add the path its test reads to its reads"))
      }
      failed.append("\(part)/\(name)")
      if let read { passes?.note(name, of: part, reading: read, passed: false) }
      return nil
    }
  }
}

func seconds(since began: ContinuousClock.Instant) -> Int64 {
  (ContinuousClock.now - began).components.seconds
}

/// The gate's lines list names with spaces between, a part's with its own after a slash, and the record the parts'.
func nameRefusal(_ name: String, of kind: String) -> String? {
  // by scalars: a mark that combines with a slash makes a Character no slash is equal to
  guard
    name.isEmpty || name.unicodeScalars.contains(where: { $0.properties.isWhitespace || $0 == "/" })
  else { return nil }
  return
    "the \(kind) name \"\(name)\" is empty or holds a space or a slash: join its words with -, as the gate's "
    + "lines list names with spaces between, a part's with its own after a slash"
}

/// By bytes, as git lists them: a mark that combines with the slash before it makes no other folder.
func isInside(_ path: String, folder: String) -> Bool {
  var folder = Array(folder.utf8)
  while folder.last == UInt8(ascii: "/") { folder.removeLast() }
  let bytes = Array(path.utf8)
  return bytes == folder
    || (bytes.starts(with: folder) && bytes.dropFirst(folder.count).first == UInt8(ascii: "/"))
}

/// The last commit every step passed for and the files changed since, nil when none is known.
typealias LastPass = (commit: String, paths: [String])?

enum StepsRun: Sendable {
  case all(sinceLastPass: LastPass)
  case changed(sinceLastPass: LastPass)
  /// Every step, its time noted for `gate reads`.
  case traced(StepsNoted)
}

private func readsHold(_ reads: [String], _ path: String) -> Bool {
  reads.contains { isInside(path, folder: $0) }
}

func runParts(
  _ parts: [Part], running: StepsRun, files: [String], root: String = "",
  passes: StepPasses? = nil, say: @escaping (Line) -> Void
) throws(Refused) -> (
  ends: [String], skipped: [String], elsewhere: [(name: String, system: GateSystem)]
) {
  var failed: [String] = []
  var skipped: [String] = []
  var elsewhere: [(name: String, system: GateSystem)] = []
  var left: [String] = []
  var ends: [String] = []
  for part in parts {
    if let system = part.system, system != .current {
      say(.passed("\(part.name): not run here, as it is left to \(system.rawValue)"))
      elsewhere.append((part.name, system))
      continue
    }
    let steps = Steps(
      of: part, running: running, files: files, root: root, passes: passes, say: say)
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
    elsewhere += steps.elsewhere.map { ("\(part.name)/\($0.step)", $0.system) }
    if steps.failed.isEmpty, unremoved == nil {
      say(.passed("\(part.name): \(summary(passed: steps.passed, skipped: steps.skipped))"))
    }
  }
  if !failed.isEmpty {
    ends.append("failed at \(failed.joined(separator: " "))")
  }
  ends += left.map { "left \($0), which cannot be removed: delete it" }
  return (ends, skipped, elsewhere)
}

let leftMark = "; left to "

/// The end of a gate's last line, and of its record: what it did not run, by the system it is left to; empty when it left nothing.
func leftToAnother(_ elsewhere: [(name: String, system: GateSystem)]) -> String {
  guard let system = elsewhere.first?.system else { return "" }
  return "\(leftMark)\(system.rawValue): \(elsewhere.map(\.name).joined(separator: " "))"
}

func summary(passed: [String], skipped: [String]) -> String {
  let said = [
    passed.isEmpty ? nil : "passed \(passed.joined(separator: " "))",
    skipped.isEmpty ? nil : "skipped \(skipped.joined(separator: " "))",
  ].compactMap { $0 }
  return said.isEmpty ? "passed, with no check or test step" : said.joined(separator: "; ")
}
