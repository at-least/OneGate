import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// The whole run whose two runs end as given, and how many of them began; each printed `printed`.
/// A run that has a place in `stopped` says that it stopped there.
private func ran(
  _ ends: [End], stopped: [WhereAGateStopped] = [], printing printed: String = "gate: failed at p/a"
) throws -> (run: WholeRun, began: Int) {
  try inFolder { folder in
    try write(["log": "\(printed)\n"], in: folder)
    var began = 0
    let run = try wholeRun(by: "one-gate") { _ in
      began += 1
      return GateRun(
        end: ends[began - 1], log: "\(folder)/log", gaveWay: false,
        stopped: stopped.dropFirst(began - 1).first)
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

/// A log that cannot be deleted is an error, which `one-gate test-main` ends its look with, and no log kept unseen.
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

/// Another run of the machine deletes an old log after this one has listed it, before it is asked its age and before it is
/// deleted itself: neither ends a run, and each is said.
@Test func anOldLogAnotherRunDeletesAtTheSameMomentEndsNoRun() throws {
  try inFolder { folder in
    let logs = "\(folder)/logs"
    let long = Date().addingTimeInterval(-365 * 24 * 3600)
    for isAskedFirst in [true, false] {
      try write(["old.txt": "1"], in: logs)
      var said: [Line] = []
      try deleteOldLogs(
        in: logs,
        modified: { log in
          try FileManager.default.removeItem(atPath: log)
          return isAskedFirst ? try modificationDate(of: log) : long
        }, say: { said.append($0) })
      #expect(said.count == 1)
      #expect("\(said)".contains("another run deleted an old log of \(logs)"), "\(said)")
    }
    // any other error is one
    try write(["old.txt": "1"], in: logs)
    #expect(throws: Refused.self) {
      try deleteOldLogs(in: logs, modified: { _ in throw Refused("no") }, say: { _ in })
    }
  }
}

/// A step's line in what a run printed may read like the gate's own: where the gate said itself where it stopped, that
/// alone says which steps failed, and so what runs once more.
@Test func theStepsThatFailedAreThoseTheGateItselfNames() throws {
  try inFolder { folder in
    try write(["log": "gate: failed at planted/word\n"], in: folder)
    for (stopped, key, again) in [
      (.parts(["failed at p/a"]), "failed at p/a", ["one-gate", "test"]),
      (
        .nowhereItNames, "no step it names, its last line: gate: failed at planted/word",
        ["one-gate", "test", "--all"]
      ),
      (
        .afterItsLastPart(.folderLeft),
        "stopped at the end, after its last part, as a step left a folder that cannot be removed",
        ["one-gate", "test", "--all"]
      ),
    ] as [(WhereAGateStopped, String, [String])] {
      var words: [[String]] = []
      let run = try wholeRun(by: "one-gate") {
        words.append($0)
        return GateRun(
          end: .exited(1), log: "\(folder)/log", gaveWay: false, stopped: stopped)
      }
      #expect(run?.end == .failed(at: key))
      #expect(words.last == again)
    }
  }
}

/// A run a signal, its bound or the machine ended says nothing sure of the commit, whichever of its two tries it was.
@Test func aFailureIsTheCommitsWhereTheGateEndedByItselfAtEachTry() throws {
  for (ends, isTheCommits) in [
    ([.exited(1), .exited(1)], true), ([.stopped(after: 9)], false),
    ([.signaled(SIGKILL), .exited(1)], false), ([.exited(1), .signaled(SIGKILL)], false),
    ([.exited(1), .stopped(after: 9)], false), ([.exited(137), .exited(137)], false),
  ] as [([End], Bool)] {
    for stopped in [WhereAGateStopped.parts(["failed at p/a"]), .look(.standard)] {
      let run = try ran(ends, stopped: [stopped, stopped]).run
      #expect(isOfTheCommit(run.failures) == isTheCommits, "\(ends) \(stopped)")
    }
  }
}

/// What the machine or the network may have stopped, at either try, asks for no mend of the commit, and what the commit
/// alone decides does.
@Test func aFailureIsTheCommitsWhereEachTryStoppedAtAPlaceTheCommitDecides() throws {
  let step = WhereAGateStopped.parts(["failed at p/a"])
  let ofTheCommit: [LookBeforeTheParts] = [
    .description, .workflow, .standard, .keysAndPrivateNames, .planReviews, .trailers,
  ]
  let looks = LookBeforeTheParts.allCases.map {
    (WhereAGateStopped.look($0), ofTheCommit.contains($0))
  }
  let atTheEnd = StopAfterTheParts.allCases.map { (WhereAGateStopped.afterItsLastPart($0), true) }
  for (stopped, isTheCommits) in looks + atTheEnd + [(step, true), (.nowhereItNames, false)] {
    for tries in [[stopped, stopped], [stopped, step], [step, stopped]] {
      let run = try ran([.exited(1), .exited(1)], stopped: tries).run
      #expect(isOfTheCommit(run.failures) == isTheCommits, "\(tries)")
    }
  }
}
