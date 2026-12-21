import Foundation
import Synchronization

/// Set by `onegate test --all --give-way`, before the gate's parts take their locks.
private let givesWay = Atomic(false)

func giveWayToOtherRuns() { givesWay.store(true, ordering: .sequentiallyConsistent) }

/// The folder under a user's home that holds gate lock files.
package let locksFolderInHome = ".cache/onegate/locks"

/// Holds the machine's one run of the gate `name` until this process ends, after waiting for another to end: two runs
/// at once share the machine's cores, containers and daemons. The file is in the home folder, as a cleaner of the
/// temporary folder deletes a file it takes for old though a run holds it; it is closed on exec, so no program the
/// gate starts holds it after the gate. A run that gives way (`onegate test --all --give-way`) ends once another waits.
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
/// file guards.
func whileHolding<Made>(
  _ path: String, what: String, say: (Line) -> Void, _ work: () throws -> Made
) throws -> Made {
  let descriptor = try opened(path, what: "the lock of \(what)")
  defer { close(descriptor) }
  if flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
    say(.passed("onegate: waiting for the other process that holds \(what) (\(path))"))
    try during("the wait for \(what)") {
      try take(descriptor, LOCK_EX, path, what: "the lock of \(what)")
    }
  }
  return try work()
}

private func opened(_ path: String, what: String = "the gate's lock") throws -> Int32 {
  let descriptor = unsafe open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
  guard descriptor >= 0 else {
    throw Refused(unsafe "cannot open \(what) \(path): \(String(cString: strerror(errno)))")
  }
  return descriptor
}

private func take(
  _ descriptor: Int32, _ lock: Int32, _ path: String, what: String = "the gate's lock"
) throws {
  while flock(descriptor, lock) != 0 {
    guard errno == EINTR else {
      throw Refused(
        unsafe "cannot take \(what) \(path): \(String(cString: strerror(errno)))")
    }
    try refuseIfInterrupted()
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
