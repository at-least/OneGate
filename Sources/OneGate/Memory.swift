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

/// The memory this process's cgroup may take, in bytes, as the lowest limit of it and those it is in; nil when none has.
func memoryLimit() -> Int? {
  guard let own = try? String(contentsOfFile: "/proc/self/cgroup", encoding: .utf8),
    let group = own.split(separator: "\n").first(where: { $0.hasPrefix("0::") })?.dropFirst(3)
  else { return nil }
  return lowestLimit(of: String(group)) {
    try? String(contentsOfFile: "/sys/fs/cgroup\($0)/memory.max", encoding: .utf8)
  }
}

func lowestLimit(of group: String, reading limit: (_ group: String) -> String?) -> Int? {
  var group = group
  var limits: [Int] = []
  while group.hasPrefix("/"), group != "/" {
    // one without a limit says max
    if let bytes = limit(group).flatMap({ Int($0.split(separator: "\n").first ?? "") }) {
      limits.append(bytes)
    }
    group = (group as NSString).deletingLastPathComponent
  }
  return limits.min()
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

/// The memory a run of the gate begins with at least, in bytes: with less, the machine moves what every program holds to
/// its disk, and stands still for all of them.
public let memoryForARun = 4 << 30

/// The memory programs may take before the system must move any to its disk, in bytes.
public func freeMemory() throws -> Int {
  #if os(Linux)
    let said = try String(contentsOfFile: "/proc/meminfo", encoding: .utf8)
    guard let kilobytes = said.firstMatch(of: /MemAvailable: +([0-9]+) kB/).flatMap({ Int($0.1) })
    else { throw Refused("/proc/meminfo has no MemAvailable: \(said.prefix(300))") }
    return kilobytes << 10
  #else
    let said = try answer(["memory_pressure", "-Q"])
    guard let free = said.firstMatch(of: /free percentage: ([0-9]+)%/).flatMap({ Int($0.1) })
    else { throw Refused("memory_pressure -Q told no free percentage: \(said)") }
    return Int(ProcessInfo.processInfo.physicalMemory) / 100 * free
  #endif
}

public func gigabytes(_ bytes: Int) -> String {
  let tenths = (bytes * 10) >> 30
  return "\(tenths / 10).\(tenths % 10) GB"
}

/// Holds a run until the machine has the memory for it, before it takes a lock or starts a program of its own. It waits
/// here, not its caller, who would ask again and again; after `longest` seconds it is refused, as what holds the memory
/// may never end.
func waitForMemory(
  free: () throws -> Int = freeMemory, pause: Double = 5, longest: Int = 3600, say: (Line) -> Void
) throws {
  let began = ContinuousClock.now
  var told = ContinuousClock.now
  var waited = false
  while true {
    let now = try free()
    if now >= memoryForARun {
      if waited {
        say(
          .passed(
            "gate: begins, as \(gigabytes(now)) of memory is free, after \(seconds(since: began))s")
        )
      }
      return
    }
    if began.duration(to: .now) >= .seconds(longest) {
      throw Refused(
        "\(gigabytes(now)) of the machine's memory is free, and it was under the \(gigabytes(memoryForARun)) a run begins "
          + "with for \(longest / 60) min, so nothing ran: end what holds it (ps aux, by its RSS) that is yours, or tell the "
          + "user who holds it, and run gate test again")
    }
    if !waited || told.duration(to: .now) >= .seconds(300) {
      say(
        .passed(
          "gate: waits, as \(gigabytes(now)) of the machine's memory is free and a run begins with "
            + "\(gigabytes(memoryForARun)): it begins by itself, so leave it running and start no other"
        ))
      told = .now
      waited = true
    }
    usleep(useconds_t(pause * 1_000_000))
    try refuseIfInterrupted()
  }
}
