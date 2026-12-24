import Foundation
import Synchronization

/// Set by `one-gate test --all --give-way`, before the gate's parts take their locks.
private let givesWay = Atomic(false)

func giveWayToOtherRuns() { givesWay.store(true, ordering: .sequentiallyConsistent) }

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

/// `work`'s answer, with the file `path` held for it, after waiting for another that holds it; `what` names what the
/// file guards. The wait is said as it begins, each `period` it lasts, and as it ends. The kernel lets the file go once
/// this process has ended, however it ended.
func whileHolding<Made>(
  _ path: String, what: String, sayingEach period: Duration = .seconds(60), say: (Line) -> Void,
  _ work: () throws -> Made
) throws -> Made {
  let named = "the lock of \(what)"
  let descriptor = try opened(path, what: named)
  defer { close(descriptor) }
  if try !takesAtOnce(descriptor, LOCK_EX, path, what: named) {
    let began = ContinuousClock.now
    say(.passed("one-gate: waiting for the other process that holds \(what) (\(path))"))
    try during("the wait for \(what)") {
      var next = began + period
      try take(descriptor, LOCK_EX, path, what: named) {
        guard ContinuousClock.now >= next else { return }
        say(
          .passed(
            "one-gate: still waiting, for \(seconds(since: began))s now, for the other process that holds \(what)"
          ))
        next = .now + period
      }
    }
    say(.passed("one-gate: waited \(seconds(since: began))s for \(what), and holds it now"))
  }
  return try work()
}

/// `work`'s answer, with the folder `repository` held, together with each other run that holds it so. `first` runs before
/// it, told whether no other run holds the folder: none can begin to until `first` has ended then. The folder itself is
/// held, so that no file is added to it, and the kernel lets it go once this process has ended, however it ended.
func whileWriting<Made>(
  in repository: String, first: (_ isAlone: Bool) throws -> Void, work: () throws -> Made
) throws -> Made {
  let named = "the folder that a run of one-gate format writes in,"
  let descriptor = unsafe open(repository, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
  guard descriptor >= 0 else {
    throw Refused(unsafe "cannot open \(named) \(repository): \(String(cString: strerror(errno)))")
  }
  defer { close(descriptor) }
  try first(takesAtOnce(descriptor, LOCK_EX, repository, what: named))
  // taken from the one that looks first, it waits for that look alone
  try take(descriptor, LOCK_SH, repository, what: named)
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
