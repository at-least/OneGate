import Foundation
import Synchronization

/// Set by `one-gate test --all --give-way`, before the gate's parts take their locks.
private let givesWay = Atomic(false)

package func giveWayToOtherRuns() { givesWay.store(true, ordering: .sequentiallyConsistent) }

/// Holds the machine's one run of the gate `name` until this process ends, after waiting for another to end: two runs
/// at once share the machine's cores, containers and daemons. The file is in the home folder, as a cleaner of the
/// temporary folder deletes a file it takes for old though a run holds it; it is closed on exec, so no program the
/// gate starts holds it after the gate. A run that gives way (`one-gate test --all --give-way`) ends once another waits.
package func holdTheGateLock(named name: String, say: (Line) -> Void = say) throws {
  try holdTheGateLock(named: name, in: "\(NSHomeDirectory())/\(locksFolderInHome)", say: say)
}

package func holdTheGateLock(named name: String, in folder: String, say: (Line) -> Void = say)
  throws
{
  if let why = nameRefusal(name, of: "gate lock") { throw Refused(why) }
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  let path = "\(folder)/\(name).lock"
  // held by each run that waits, so that one that gives way sees it
  let waitingPath = "\(folder)/\(name).waiting"
  let gives = givesWay.load(ordering: .sequentiallyConsistent)
  let descriptor = try opened(path)
  if flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
    say(.passed("gate: waiting for the other run of the gate \(name) to end (\(path))"))
    // one that gives way asks nobody to
    let waiting = gives ? nil : try opened(waitingPath)
    defer { if let waiting { close(waiting) } }
    try during("the wait for the lock of the gate \(name)") {
      if let waiting { try take(waiting, LOCK_SH, waitingPath) }
      try take(descriptor, LOCK_EX, path)
    }
  }
  if gives { try endOnceAnotherWaits(for: name, at: waitingPath) }
}

/// `work`'s answer, with the file `path` held for it, after waiting for another that holds it, which is said
/// (`takeAndSayTheWait`); `what` names what the file guards, and `holder` who may hold it. Two threads of one process wait
/// for each other as two processes do, and one that holds it already waits for itself without end. The kernel lets the file go once this process has ended,
/// however it ended.
package func whileHolding<Made>(
  _ path: String, what: String, heldBy holder: String = "the other process",
  sayingEach period: Duration = .seconds(60), say: (Line) -> Void, _ work: () throws -> Made
) throws -> Made {
  let descriptor = try opened(path, what: "the lock of \(what)")
  defer { close(descriptor) }
  try takeAndSayTheWait(
    descriptor, LOCK_EX, path, of: what, heldBy: holder, sayingEach: period, say: say)
  return try work()
}

/// Takes `lock` of what is at `path`, which guards `what`. Where another, `holder`, holds it, the wait is said as it begins,
/// each `period` it lasts, and as it ends.
private func takeAndSayTheWait(
  _ descriptor: Int32, _ lock: Int32, _ path: String, of what: String,
  heldBy holder: String = "the other process", sayingEach period: Duration, say: (Line) -> Void
) throws {
  let named = "the lock of \(what)"
  if try takesAtOnce(descriptor, lock, path, what: named) { return }
  let began = ContinuousClock.now
  say(.passed("one-gate: waiting for \(holder) that holds \(what) (\(path))"))
  try during("the wait for \(what)") {
    var next = began + period
    try take(descriptor, lock, path, what: named) {
      guard ContinuousClock.now >= next else { return }
      say(
        .passed(
          "one-gate: still waiting, for \(seconds(since: began))s now, for \(holder) that holds \(what)"
        ))
      next = .now + period
    }
  }
  say(.passed("one-gate: waited \(seconds(since: began))s for \(what), and holds it now"))
}

/// How a run of one-gate format holds the folder it writes in, as it comes to it.
package enum FolderHeld: Equatable {
  /// No other run holds it, and none can begin to until the look that is told so has ended.
  case alone
  /// Together with another run, or with one that ended a moment ago.
  case withOthers
  /// Not at all, as the system gives no lock on it, in its words: another run may go on there or not.
  case notAtAll(why: String)
}

/// `work`'s answer, with the folder `repository` held, together with each other run that holds it so. `first` runs before
/// it, told how the folder is held; the wait for another that is in its own `first` is said (`takeAndSayTheWait`). The folder
/// itself is held, so that no file is added to it, and the kernel lets it go once this process has ended, however it ended.
/// `lock` is `flock`, which a test gives another of.
package func whileWriting<Made>(
  in repository: String, sayingEach period: Duration = .seconds(60),
  lock: (Int32, Int32) -> Int32 = flock, say: (Line) -> Void,
  first: (FolderHeld) throws -> Void, work: () throws -> Made
) throws -> Made {
  let what = "the folder one-gate format writes in"
  let descriptor = unsafe open(repository, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
  guard descriptor >= 0 else {
    throw Refused(unsafe "cannot open \(what), \(repository): \(String(cString: strerror(errno)))")
  }
  defer { close(descriptor) }
  let isAlone = lock(descriptor, LOCK_EX | LOCK_NB) == 0
  if !isAlone && errno != EWOULDBLOCK {
    try first(.notAtAll(why: unsafe String(cString: strerror(errno))))
    return try work()
  }
  if isAlone { try first(.alone) }
  // where another looks first, this waits for that look alone
  try takeAndSayTheWait(
    descriptor, LOCK_SH, repository, of: what, sayingEach: period, say: say)
  if !isAlone { try first(.withOthers) }
  return try work()
}

private func opened(_ path: String, what: String = "the gate's lock") throws -> Int32 {
  let descriptor = unsafe open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
  guard descriptor >= 0 else {
    throw Refused(unsafe "cannot open \(what) \(path): \(String(cString: strerror(errno)))")
  }
  return descriptor
}

/// Whether it holds the file by `lock` now, false where another holds it.
private func takesAtOnce(_ descriptor: Int32, _ lock: Int32, _ path: String, what: String) throws
  -> Bool
{
  if flock(descriptor, lock | LOCK_NB) == 0 { return true }
  guard errno == EWOULDBLOCK else {
    throw Refused(unsafe "cannot take \(what) \(path): \(String(cString: strerror(errno)))")
  }
  return false
}

/// Waits until it holds the file by `lock`, which it looks at again and again, as a signal that another thread is given
/// ends no flock that this one waits in. `stillWaits` is told after each look.
private func take(
  _ descriptor: Int32, _ lock: Int32, _ path: String, what: String = "the gate's lock",
  stillWaits: () -> Void = {}
) throws {
  while try !takesAtOnce(descriptor, lock, path, what: what) {
    usleep(100_000)
    try refuseIfInterrupted()
    stillWaits()
  }
}

/// Ends this run as a SIGTERM would, its programs and its cleanup with it, so it answers 143 and records no pass.
private func endOnceAnotherWaits(for name: String, at path: String) throws {
  let descriptor = try opened(path)
  Thread.detachNewThread {
    while flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
      flock(descriptor, LOCK_UN)
      sleep(1)
    }
    say(.passed("gate: another run waits for the gate \(name), so this one gives way and ends"))
    kill(getpid(), SIGTERM)
  }
}
