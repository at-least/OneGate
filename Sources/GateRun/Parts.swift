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
public enum Line: Equatable {
  case passed(String)
  case failed(String)
}

/// The test steps of a part: one that throws is noted, and the next ones run. Each says how many seconds it took.
public final class TestSteps {
  private let part: String
  private let say: (Line) -> Void
  fileprivate private(set) var failed: [String] = []

  fileprivate init(of part: String, say: @escaping (Line) -> Void) {
    self.part = part
    self.say = say
  }

  /// Runs `work`. It throws only when a signal asked the gate to end: the part then unwinds, its `defer`s cleaning up
  /// what it made, and the gate ends after it.
  public func step(_ name: String, _ work: () throws -> Void) throws {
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

/// Runs each part, and answers this process's exit status: 0 when all of them passed. A part whose test steps failed
/// lets the next ones run; one that stopped at a check ends the gate. The last line said names every step that failed.
public func runGate(_ parts: [Part], say: @escaping (Line) -> Void) -> Int32 {
  var failed: [String] = []
  var ends: [String] = []
  for part in parts {
    let steps = TestSteps(of: part.name, say: say)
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
    if steps.failed.isEmpty {
      say(.passed("\(part.name): \(part.holds) clean"))
    }
  }
  if !failed.isEmpty {
    ends.append("failed at \(failed.joined(separator: " "))")
  }
  guard ends.isEmpty else {
    say(.failed("gate: \(ends.joined(separator: "; "))"))
    return 1
  }
  say(.passed("gate: every part passed: \(parts.map(\.name).joined(separator: " "))"))
  return 0
}
