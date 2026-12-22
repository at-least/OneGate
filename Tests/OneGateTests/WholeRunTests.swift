import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// The whole run whose two runs end as given, and how many of them began; each printed `printed`.
private func ran(_ ends: [End], printing printed: String = "gate: failed at p/a") throws -> (
  run: WholeRun, began: Int
) {
  try inFolder { folder in
    try write(["log": "\(printed)\n"], in: folder)
    var began = 0
    let run = try wholeRun(by: "onegate") { _ in
      began += 1
      return GateRun(end: ends[began - 1], log: "\(folder)/log", gaveWay: false)
    }
    return (try #require(run), began)
  }
}

/// A first run that hung until its bound is not given as long again. A second one is told by how it ended, as each that
/// did not end by itself.
@Test func theBoundIsNamedOfTheFirstRunAloneAndEndsTheWholeRun() throws {
  let first = try ran([.stopped(after: 9)])
  #expect(first.began == 1)
  #expect(first.run.end == .failed(at: "its bound of 9s, where it was ended"))
  #expect(first.run.failures.map(\.told) == ["its bound of 9s, where it was ended"])

  let second = try ran([.exited(1), .stopped(after: 9)])
  #expect(second.began == 2)
  let ended = "no step it names, as it ended with \(End.stopped(after: 9))"
  #expect(second.run.end == .failed(at: ended))
  #expect(second.run.failures.map(\.told) == ["failed at p/a", ended])
}

/// A log that cannot be deleted is an error, which `onegate test-main` ends its look with, and no log kept unseen.
@Test func anOldLogThatCannotBeDeletedIsAnError() throws {
  try inFolder { folder in
    let logs = "\(folder)/logs"
    try write(["old.txt": "1", "new.txt": "1"], in: logs)
    let long = Date().addingTimeInterval(-365 * 24 * 3600)
    try FileManager.default.setAttributes(
      [.modificationDate: long], ofItemAtPath: "\(logs)/old.txt")
    func permit(_ mode: Int) throws {
      try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: logs)
    }
    try permit(0o555)
    #expect(throws: (any Error).self) { try removeOldLogs(in: logs, now: Date()) }
    try permit(0o755)
    try removeOldLogs(in: logs, now: Date())
    #expect(try FileManager.default.contentsOfDirectory(atPath: logs) == ["new.txt"])
  }
}

/// A run a signal, its bound or the machine ended says nothing sure of the commit, whichever of its two tries it was.
@Test func aFailureIsTheCommitsWhereTheGateEndedByItselfAtEachTry() throws {
  for (ends, isTheCommits) in [
    ([.exited(1), .exited(1)], true), ([.stopped(after: 9)], false),
    ([.signaled(SIGKILL), .exited(1)], false), ([.exited(1), .signaled(SIGKILL)], false),
    ([.exited(1), .stopped(after: 9)], false), ([.exited(137), .exited(137)], false),
  ] as [([End], Bool)] {
    for printed in ["gate: failed at p/a", "gate: refused"] {
      #expect(
        isOfTheCommit(try ran(ends, printing: printed).run.failures) == isTheCommits, "\(ends)")
    }
  }
}
