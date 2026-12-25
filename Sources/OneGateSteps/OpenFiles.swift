package import Foundation

#if os(Linux)
  private let openFiles = __rlimit_resource_t(RLIMIT_NOFILE.rawValue)
  /// The system's own bound, which no limit passes.
  private let systemsBound = "sysctl fs.nr_open"
#else
  private let openFiles = RLIMIT_NOFILE
  private let systemsBound = "sysctl kern.maxfilesperproc"
#endif

/// Raises how many files this process may hold open at once, its soft limit, to its hard one; each program it starts
/// inherits it. A login shell, ssh and a systemd service give 1024 and launchd 256, too few for a tool that opens every
/// file of a repository in one call, or for tests that open many databases at once. Refused where the system does not
/// take it.
package func raiseOpenFiles() throws {
  var limit = try limitOfOpenFiles()
  let most = try mostOpenFiles(hard: limit.rlim_max)
  let before = limit.rlim_cur
  guard before < most else { return }
  limit.rlim_cur = most
  guard unsafe setrlimit(openFiles, &limit) == 0 else {
    throw Refused(
      unsafe "this run and what it starts may hold \(before) files open at once, as the system did not let the soft limit "
        + "be raised to \(most), its hard one: \(String(cString: strerror(errno))); where a tool then says that it cannot "
        + "open a file, look at the system's own bound, \(systemsBound)")
  }
}

/// How many files this process, and each it starts, may hold open at once.
package func openFilesAllowed() throws -> rlim_t { try limitOfOpenFiles().rlim_cur }

/// What raises that number past the hard limit, for the refusal of a program it was too low for.
package let howToAllowMoreOpenFiles =
  "raise the hard limit of open files where one-gate is started, which ulimit -Hn says there, and the system's own bound, "
  + "\(systemsBound), where that is the lower"

/// The highest soft limit the system takes: the hard one, but on macOS, whose hard limit may be no limit, no more than it
/// lets a process have.
private func mostOpenFiles(hard: rlim_t) throws -> rlim_t {
  #if os(Linux)
    hard
  #else
    var bound: Int32 = 0
    var size = MemoryLayout<Int32>.size
    guard unsafe sysctlbyname("kern.maxfilesperproc", &bound, &size, nil, 0) == 0 else {
      throw Refused(
        unsafe "the soft limit of open files was not raised, as \(systemsBound) cannot be read: "
          + "\(String(cString: strerror(errno))): run \(systemsBound) by hand, and run one-gate outside the sandbox it is in "
          + "where that gives a number, as no other cause is known")
    }
    return min(hard, rlim_t(bound))
  #endif
}

private func limitOfOpenFiles() throws -> rlimit {
  var limit = rlimit()
  guard unsafe getrlimit(openFiles, &limit) == 0 else {
    throw Refused(
      unsafe "the limit of open files cannot be read: \(String(cString: strerror(errno))): look at ulimit -n in the shell that "
        + "starts one-gate, and at what sandbox it is in, as no other cause is known")
  }
  return limit
}
