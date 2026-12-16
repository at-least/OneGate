import Foundation

/// The process groups, but `pid`'s own, of what `pid` started and what those started, as they run now. `swift test`
/// starts the process that holds the tests in a group of its own, so a signal to the group of `swift test` leaves it
/// running. One whose parent has ended is no longer found: this is asked before the parent is ended.
func otherGroups(startedBy pid: pid_t) -> Set<pid_t> {
  // the group is read in the same look as the parent: by the number alone it could be that of a process since given it
  let children = childrenByParent()
  var groups: Set<pid_t> = []
  var left = [pid]
  while let parent = left.popLast() {
    for (child, group) in children[parent] ?? [] {
      left.append(child)
      if group > 1, group != pid, group != getpgrp() { groups.insert(group) }
    }
  }
  return groups
}

#if canImport(Darwin)
  private func childrenByParent() -> [pid_t: [(pid: pid_t, group: pid_t)]] {
    var name = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: getuid())]
    var size = 0
    guard unsafe sysctl(&name, u_int(name.count), nil, &size, nil, 0) == 0 else { return [:] }
    // some may start between the two calls
    var listed = unsafe [kinfo_proc](
      repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 64)
    size = unsafe listed.count * MemoryLayout<kinfo_proc>.stride
    guard unsafe sysctl(&name, u_int(name.count), &listed, &size, nil, 0) == 0 else { return [:] }
    var children: [pid_t: [(pid: pid_t, group: pid_t)]] = [:]
    for unsafe process in unsafe listed.prefix(size / MemoryLayout<kinfo_proc>.stride) {
      unsafe children[process.kp_eproc.e_ppid, default: []].append(
        (process.kp_proc.p_pid, process.kp_eproc.e_pgid))
    }
    return children
  }
#else
  private func childrenByParent() -> [pid_t: [(pid: pid_t, group: pid_t)]] {
    var children: [pid_t: [(pid: pid_t, group: pid_t)]] = [:]
    for name in (try? FileManager.default.contentsOfDirectory(atPath: "/proc")) ?? [] {
      // the name of the program, between brackets, may hold a space or a bracket itself
      guard let pid = pid_t(name),
        let said = try? String(contentsOfFile: "/proc/\(name)/stat", encoding: .utf8),
        let bracket = said.lastIndex(of: ")")
      else { continue }
      let after = said[said.index(after: bracket)...].split(separator: " ")
      guard after.count > 2, let parent = pid_t(after[1]), let group = pid_t(after[2]) else {
        continue
      }
      children[parent, default: []].append((pid, group))
    }
    return children
  }
#endif
