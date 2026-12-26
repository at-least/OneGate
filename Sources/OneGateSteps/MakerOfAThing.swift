import Foundation

/// The process that made a folder, a container, an image or a unit, as the thing itself names it, by which a later run tells
/// what a killed one left from what a running one uses: its number and when it started, as the system gives the number of
/// a process that has ended to another, a daemon that runs for months among them.
package struct MakerOfAThing: Equatable, Sendable {
  let process: Int32
  /// When it started, as `start(of:)` has it; nil in what an earlier OneGate made, which wrote the number alone. That goes
  /// with those versions: until then such a thing is taken for a killed run's once no process has the number.
  let start: String?

  init(process: Int32, start: String?) { (self.process, self.start) = (process, start) }

  /// Of its text; nil for one that names no process, whose thing is nobody's.
  package init?(_ text: Substring) {
    let words = text.split(separator: "_", maxSplits: 1, omittingEmptySubsequences: false)
    guard let process = words.first.flatMap({ Int32($0) }) else { return nil }
    self.init(process: process, start: words.count == 2 ? String(words[1]) : nil)
  }

  package static func thisProcess() throws -> MakerOfAThing {
    guard let start = try start(of: getpid()) else {
      throw Refused(
        "the system lists no process \(getpid()), which is this one: look at ps -p \(getpid())")
    }
    return MakerOfAThing(process: getpid(), start: start)
  }

  /// Letters, digits and one `_`, as it stands in the name of a container and of a unit of systemd, and before a `-`.
  package var text: String { start.map { "\(process)_\($0)" } ?? "\(process)" }

  /// Whether no process is the one that made the thing.
  func isGone() throws -> Bool {
    if kill(process, 0) == -1, errno == ESRCH { return true }
    guard let start else { return false }
    return try Self.start(of: process) != start
  }
}

/// Whether what made `thing` is gone, by `maker`, which the thing names. Where that is not known it is said, and the thing
/// stays, as a running gate may use it.
package func isLeft(_ thing: String, by maker: Substring?, say: (Line) -> Void) -> Bool {
  guard let maker = maker.flatMap({ MakerOfAThing($0) }) else { return false }
  do { return try maker.isGone() } catch {
    say(
      .failed(
        "gate: \(thing) stays, as whether the process \(maker.process) that made it still runs is not known: \(error): "
          + "delete it once no gate runs, which one-gate running tells"))
    return false
  }
}

extension MakerOfAThing {
  /// When `process` started, in words that no other process of its number has, since the machine's last start or before it;
  /// nil where no process has the number.
  static func start(of process: Int32) throws -> String? {
    #if canImport(Darwin)
      // proc_pidinfo tells nothing of another user's process; this tells of each, by the same clock
      var asked = [CTL_KERN, KERN_PROC, KERN_PROC_PID, process]
      var told = unsafe kinfo_proc()
      var size = unsafe MemoryLayout<kinfo_proc>.size
      guard unsafe sysctl(&asked, UInt32(asked.count), &told, &size, nil, 0) == 0 else {
        throw Refused("macOS does not say when the process \(process) started: \(systemsWords())")
      }
      // one that has ended is listed until the process that started it asks how
      guard size > 0, unsafe Int32(told.kp_proc.p_stat) != SZOMB else { return nil }
      let start = unsafe told.kp_proc.p_starttime
      return "\(start.tv_sec)u\(start.tv_usec)"
    #else
      let file = "/proc/\(process)/stat"
      let told: String
      do throws(NotRead) {
        guard let text = try textIfThere(ofFile: file) else { return nil }
        told = text
      } catch {
        // one that ended between the file's open and its read
        if kill(process, 0) == -1, errno == ESRCH { return nil }
        throw error
      }
      // <number> (<name>) <state> …, the name of which may hold a ) and spaces, and the time as the 22nd word of all, in
      // ticks since the machine's start, which that start's own name stands beside
      let words = told.split(separator: ")").last?.split(separator: " ") ?? []
      guard words.count > 19, let ticks = UInt64(words[19]) else {
        throw Refused("\(file) does not say when the process started: \(told)")
      }
      let boot = try textInUTF8(ofFile: "/proc/sys/kernel/random/boot_id") ?? ""
      return "\(ticks)b\(boot.prefix(8))"
    #endif
  }
}
