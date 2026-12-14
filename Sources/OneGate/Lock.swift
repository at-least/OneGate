import Foundation

/// Holds the machine's one run of the gate `name` until this process ends, after waiting for another to end: two runs
/// at once share the machine's cores, containers and daemons. The file is in the home folder, as a cleaner of the
/// temporary folder deletes a file it takes for old though a run holds it; it is closed on exec, so no program the
/// gate starts holds it after the gate.
public func holdTheGateLock(named name: String, say: (Line) -> Void = say) throws {
  if let why = nameRefusal(name, of: "gate lock") { throw Refused(why) }
  let folder = "\(NSHomeDirectory())/.cache/onegate/locks"
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  let path = "\(folder)/\(name).lock"
  let descriptor = unsafe open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
  guard descriptor >= 0 else {
    throw Refused(unsafe "cannot open the gate's lock \(path): \(String(cString: strerror(errno)))")
  }
  guard flock(descriptor, LOCK_EX | LOCK_NB) != 0 else { return }
  say(.passed("gate: waiting for the other run of the gate \(name) to end (\(path))"))
  while flock(descriptor, LOCK_EX) != 0 {
    guard errno == EINTR else {
      throw Refused(
        unsafe "cannot take the gate's lock \(path): \(String(cString: strerror(errno)))")
    }
    try refuseIfInterrupted()
  }
}
