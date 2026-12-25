import Foundation

/// How many processes the kernel killed for memory in this process's cgroup so far.
enum KillsForMemory: Equatable {
  case counted(Int)
  /// The system has no cgroup that counts them, as macOS has none.
  case countedNowhere
  case notRead(why: String)

  static func now(
    ofProcess listed: String = "/proc/self/cgroup", in cgroups: String = cgroupsFolder
  ) -> KillsForMemory {
    do {
      guard let group = try folderOfTheCgroup(ofProcess: listed, in: cgroups),
        let events = try textIfThere(ofFile: "\(group)/memory.events"),
        let kills = memoryKills(in: events)
      else { return .countedNowhere }
      return .counted(kills)
    } catch { return .notRead(why: "\(error)") }
  }
}

func memoryKills(in events: String) -> Int? {
  events.split(separator: "\n").first { $0.hasPrefix("oom_kill ") }
    .flatMap { $0.split(separator: " ").last }.flatMap { Int($0) }
}

/// What a step's failure says when the kernel killed a process for memory while it ran: the tool's own output names a
/// signal at most, and the fix it is printed with points at the code. A count that was not read fails no step, as it
/// judges none, so it is told here alone, where it might have told why.
func memoryKillsSaid(before: KillsForMemory, after: KillsForMemory) -> String {
  switch (before, after) {
  case (.notRead(let why), _), (_, .notRead(let why)):
    return "\nwhether the kernel killed a process for memory meanwhile is not known: \(why)"
  case (.counted(let before), .counted(let after)) where after > before:
    return
      "\nthe kernel killed \(after - before) processes for memory meanwhile, in the limit this session runs under: look at "
      + "what the step runs at once and how much each takes before its other failures"
  default: return ""
  }
}
