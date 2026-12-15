import Foundation

/// Starts a program by `start`. On Linux, out of memory, the kernel kills the process whose score is highest, and a
/// session's own (an agent's, its shell's) is often larger than any one test: what a gate starts is scored above them, so
/// what dies is the gate's work, which can run again. A program takes its score from its parent as it is made, so this
/// process has the score while it starts one, and its own again after; a score written to the started program would miss
/// what that had started by then. One caller at a time, as the score is the whole process's.
func scoredToDieFirst<Started>(_ start: () throws -> Started) rethrows -> Started {
  #if os(Linux)
    let file = URL(fileURLWithPath: "/proc/self/oom_score_adj")
    // a system that lets no score be read or raised starts the program with the one it has
    guard let own = try? Data(contentsOf: file), (try? Data("900".utf8).write(to: file)) != nil
    else { return try start() }
    defer { try? own.write(to: file) }
  #endif
  return try start()
}

/// How many processes the kernel killed for memory in this process's cgroup so far, nil where none counts them.
func killedForMemory() -> Int? {
  guard let own = try? String(contentsOfFile: "/proc/self/cgroup", encoding: .utf8),
    let group = own.split(separator: "\n").first(where: { $0.hasPrefix("0::") })?.dropFirst(3),
    let events = try? String(
      contentsOfFile: "/sys/fs/cgroup\(group)/memory.events", encoding: .utf8)
  else { return nil }
  return memoryKills(in: events)
}

func memoryKills(in events: String) -> Int? {
  events.split(separator: "\n").first { $0.hasPrefix("oom_kill ") }
    .flatMap { $0.split(separator: " ").last }.flatMap { Int($0) }
}

/// What a step's failure says when the kernel killed a process for memory while it ran: the tool's own output names a
/// signal at most, and the fix it is printed with points at the code.
func memoryKillsSaid(before: Int?, after: Int?) -> String {
  guard let before, let after, after > before else { return "" }
  return
    "\nthe kernel killed \(after - before) processes for memory meanwhile, in the limit this session runs under: look at "
    + "what the step runs at once and how much each takes before its other failures"
}
