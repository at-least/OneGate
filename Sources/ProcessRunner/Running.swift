import Foundation
import Synchronization

/// The seconds a program runs before it is taken as hung, unless its caller gives its own: one that waits for a lock
/// another process holds (SwiftPM's build folder), or for a thread blocked for good, would hold its caller without end.
public let programBound = 3600

/// What a wait of a time found.
public enum Waited: ~Copyable, Sendable {
  case ended(End)
  case running(Running)
}

/// A program under way. It is waited for by `wait`, which consumes it. One let go of is ended first, with every process
/// it started, and the thread waits for that: its group is asked to end by SIGTERM and killed once its seconds are over,
/// then each group of what it started is asked and killed the same way. At the most, where each ignores SIGTERM, that
/// takes some four times those seconds.
public struct Running: ~Copyable, Sendable {
  private let pid: pid_t
  private let signalsBefore: Int32
  /// The seconds its group has to end by itself once asked to.
  private let grace: Int

  /// The seconds a program has to end by itself, unless its start gives its own.
  public static var secondsToEnd: Int { 10 }

  /// A program's first 12 words and how many more, as each refusal names it.
  public static func firstWords(of words: [String]) -> String {
    let shown = 12
    let more = words.count > shown ? " and \(words.count - shown) more words" : ""
    return words.prefix(shown).joined(separator: " ") + more
  }

  deinit {
    let others = otherGroups(startedBy: pid)
    kill(-pid, SIGTERM)
    endGroup(of: pid, reaped: false, within: grace)
    end(others, within: grace)
  }

  /// Starts the program `words` name, its first looked for on the PATH of `environment`, else of this process. It has
  /// this process's environment with `environment` over it and the variables `left` names out of it, and `input`, `output` and `errors` as its standard files:
  /// the two it writes may be one file, and where none is named it has this process's own. It leads a process group of
  /// its own, with no signal blocked or ignored and no other file of this process open, and on Linux what it runs is the
  /// first the kernel kills for memory. Once it is to be ended it has `grace` seconds before it is killed.
  ///
  /// The first start in a process takes SIGINT, SIGTERM, SIGHUP and SIGPIPE from then on, as `handleSignals()` says.
  public init(
    _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
    without left: [String] = [], input: String = "/dev/null", output: String? = nil,
    errors: String? = nil,
    endingWithin grace: Int = Self.secondsToEnd
  ) throws {
    guard let first = words.first else {
      throw Refused("no program to start: the words given are empty")
    }
    handleSignals()
    #if canImport(Darwin)
      var actions: posix_spawn_file_actions_t?
    #else
      var actions = unsafe posix_spawn_file_actions_t()
    #endif
    var steps = unsafe [posix_spawn_file_actions_init(&actions)]
    defer { unsafe posix_spawn_file_actions_destroy(&actions) }
    // a descriptor this process opened without close-on-exec (a lock, a library's file) is not the program's: on
    // macOS by the flag below, which closes every one the actions do not open or name
    #if !canImport(Darwin)
      unsafe steps.append(posix_spawn_file_actions_addclosefrom_np(&actions, 3))
    #endif
    unsafe steps.append(posix_spawn_file_actions_addopen(&actions, 0, input, O_RDONLY, 0))
    // emptied first, as what an earlier program left there would be read as this one's; appended to, so a program's
    // output and its errors can share a file
    let write = O_WRONLY | O_CREAT | O_TRUNC | O_APPEND
    for (descriptor, file) in [(Int32(1), output), (2, errors)] {
      if let file {
        unsafe steps.append(
          posix_spawn_file_actions_addopen(&actions, descriptor, file, write, 0o644))
      } else {
        #if canImport(Darwin)
          unsafe steps.append(posix_spawn_file_actions_addinherit_np(&actions, descriptor))
        #endif
      }
    }
    if let folder {
      #if canImport(Darwin)
        if #available(macOS 26.0, *) {
          unsafe steps.append(posix_spawn_file_actions_addchdir(&actions, folder))
        } else {
          unsafe steps.append(posix_spawn_file_actions_addchdir_np(&actions, folder))
        }
      #else
        unsafe steps.append(posix_spawn_file_actions_addchdir_np(&actions, folder))
      #endif
    }
    // no signal blocked and none ignored: the mask and the ignored signals of this process would pass to the program
    #if canImport(Darwin)
      var attributes: posix_spawnattr_t?
    #else
      var attributes = posix_spawnattr_t()
    #endif
    unsafe steps.append(posix_spawnattr_init(&attributes))
    defer { unsafe posix_spawnattr_destroy(&attributes) }
    var none = sigset_t()
    var all = sigset_t()
    unsafe sigemptyset(&none)
    unsafe sigfillset(&all)
    unsafe steps.append(posix_spawnattr_setsigmask(&attributes, &none))
    unsafe steps.append(posix_spawnattr_setsigdefault(&attributes, &all))
    var flags = POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETPGROUP
    #if canImport(Darwin)
      flags |= POSIX_SPAWN_CLOEXEC_DEFAULT
    #endif
    unsafe steps.append(posix_spawnattr_setflags(&attributes, Int16(flags)))
    // a group of its own, led by it, so that a signal passed on reaches every process it starts
    unsafe steps.append(posix_spawnattr_setpgroup(&attributes, 0))
    if let failed = steps.first(where: { $0 != 0 }) {
      throw Refused(
        unsafe "cannot prepare \(Self.firstWords(of: words)): \(String(cString: strerror(failed)))")
    }
    var variables = environmentOfThisProcess.merging(environment) { $1 }
    for name in left { variables[name] = nil }
    if let folder {
      var isFolder: ObjCBool = false
      guard unsafe FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder),
        isFolder.boolValue
      else {
        throw Refused(
          "cannot start \(Self.firstWords(of: words)): the folder \(folder) it is to start in is not there or is no folder"
        )
      }
    }
    let program: String
    do {
      program = try found(first, on: variables["PATH"], startingIn: folder)
    } catch {
      throw Refused(
        "cannot start \(Self.firstWords(of: words)): \(error)",
        notOnThePath: (error as? Refused)?.notOnThePath)
    }
    let argv = unsafe words.map { unsafe strdup($0) } + [nil]
    let envp = unsafe variables.map { unsafe strdup("\($0)=\($1)") } + [nil]
    defer {
      for unsafe pointer in unsafe argv + envp {
        unsafe free(pointer)
      }
    }
    // what this process printed stays before what the program prints
    fflush(nil)
    // held from this thread until the program is in the list the handler passes a signal on to; another thread may
    // take one meanwhile, whose handler passes it on before the program is in the
    // list: the count is taken before the program starts, so wait sees that signal and ends the program's group
    let signalsAtTheStart = signalsSoFar
    var before = sigset_t()
    var handled = signalsHandled()
    unsafe pthread_sigmask(SIG_BLOCK, &handled, &before)
    defer { unsafe pthread_sigmask(SIG_SETMASK, &before, nil) }
    // a slot is picked and claimed by one thread at a time, so two programs started at once never take one
    let started = try slotsTaken.withLock { known throws(Refused) in
      guard let slot = (0..<programSlots).first(where: { unsafe programs[$0] == 0 }) else {
        throw Refused(
          "cannot start \(Self.firstWords(of: words)): \(programSlots) programs are started and not waited for"
        )
      }
      var started = pid_t()
      let status = scoredToDieFirst {
        unsafe posix_spawn(&started, program, &actions, &attributes, argv, envp)
      }
      guard status == 0 else {
        let place = folder.map { " in \($0)" } ?? ""
        // the files it is given are opened as it starts, and one that cannot be is reported as the program
        let files = ([input] + [output, errors].compactMap { $0 }).filter { $0 != "/dev/null" }
        let opened = files.isEmpty ? "" : " or open \(Set(files).sorted().joined(separator: " "))"
        throw Refused(
          unsafe "cannot start \(Self.firstWords(of: words))\(place)\(opened): \(String(cString: strerror(status)))"
        )
      }
      unsafe programs[slot] = started
      known[started] = ProgramOfASlot(
        words: Self.firstWords(of: words), afterTheSignal: isInterrupted)
      return started
    }
    pid = started
    self.grace = grace
    signalsBefore = signalsAtTheStart
  }

  /// Waits for its end. One that runs past `seconds` is ended as one let go of is, and `.stopped` is its end. Throws
  /// once a signal asks this process to end, when the program, sent that signal too, has ended or is killed.
  public consuming func wait(stoppingAfter seconds: Int = programBound) throws -> End {
    let waited = try wait(upTo: Double(seconds))
    switch consume waited {
    case .ended(let end): return end
    case .running(let still):
      _ = consume still
      return .stopped(after: seconds)
    }
  }

  /// Its end, or the program itself where it still runs after `seconds`, to wait for again. Throws as the other wait does.
  public consuming func wait(upTo seconds: Double) throws -> Waited {
    let pid = self.pid
    let grace = self.grace
    let limit = ContinuousClock.now + .seconds(seconds)
    // short at first, as most programs (git, a version) end in a few milliseconds
    var pause: useconds_t = 1_000
    while true {
      // a poll sees no EINTR: a signal is told by the count
      if signalsSoFar != signalsBefore {
        discard self
        endGroup(of: pid, reaped: false, within: grace)
        throw refusalOfTheSignal()
      }
      let end: End?
      do {
        end = try Self.ended(pid, options: WNOHANG)
      } catch {
        // a refused wait is of no child of this process, none to end; its number may be given to another's, which a
        // signal passed on would reach
        discard self
        forget(pid)
        throw error
      }
      if let end {
        discard self
        // this process, asked to end, ends the group too, so the cleanup after finds no process writing
        if isInterrupted { endGroup(of: pid, reaped: true, within: grace) } else { forget(pid) }
        return .ended(end)
      }
      // polled once more after the time, so a program that ended within it is not given back
      if ContinuousClock.now > limit { return .running(self) }
      usleep(pause)
      pause = min(pause * 2, 20_000)
    }
  }

  /// Kills the program at once, and gives the rest of its group the seconds it has to end by itself before that is killed
  /// too: a filter it writes to meets the end of its input and writes what it holds. A process it started in a group of
  /// its own is asked to end then.
  public consuming func killAlone() {
    let pid = self.pid
    let grace = self.grace
    discard self
    let others = otherGroups(startedBy: pid)
    kill(pid, SIGKILL)
    endGroup(of: pid, reaped: false, within: grace)
    end(others, within: grace)
  }

  static func ended(_ pid: pid_t, options: Int32) throws -> End? {
    var raw: Int32 = 0
    let waited = unsafe waitpid(pid, &raw, options)
    if waited == -1 {
      guard errno == EINTR else {
        throw Refused(
          unsafe "cannot wait for the program \(pid): \(String(cString: strerror(errno)))")
      }
      return nil
    }
    guard waited == pid else { return nil }
    let signal = raw & 0x7f
    return signal == 0 ? .exited((raw >> 8) & 0xff) : .signaled(signal)
  }
}

/// So that the cleanup after a signal finds no process still writing in what it removes.
private func endGroup(of pid: pid_t, reaped: Bool, within seconds: Int) {
  var reaped = reaped
  var limit = ContinuousClock.now + .seconds(seconds)
  var killed = false
  var stillRuns = false
  while true {
    if !reaped {
      var raw: Int32 = 0
      let waited = unsafe waitpid(pid, &raw, WNOHANG)
      reaped = waited == pid || (waited == -1 && errno == ECHILD)
    }
    // a process of the group not yet waited for still counts, so the program is waited for first
    if reaped, kill(-pid, 0) == -1, errno == ESRCH { break }
    if ContinuousClock.now > limit {
      if killed {
        stillRuns = true
        break
      }
      kill(-pid, SIGKILL)
      killed = true
      // a busy machine takes a while to end what was killed, and a cleanup would meet it still writing
      limit = ContinuousClock.now + .seconds(seconds)
    }
    usleep(2_000)
  }
  if let program = forget(pid), isInterrupted, !program.afterTheSignal {
    tell(
      of: EndedProgram(
        words: program.words, pid: pid, isKilled: killed, stillRuns: stillRuns, seconds: seconds))
  }
}

/// Ends the groups a program started beside its own, once its own has ended: one that handles signals as this
/// library does ends what it started itself, and a second signal would cut its cleanup short.
private func end(_ groups: Set<pid_t>, within seconds: Int) {
  for signal in [SIGTERM, SIGKILL] {
    var left = groups.filter { kill(-$0, 0) == 0 }
    for group in left { kill(-group, signal) }
    let limit = ContinuousClock.now + .seconds(seconds)
    while !left.isEmpty, ContinuousClock.now < limit {
      usleep(2_000)
      left = left.filter { kill(-$0, 0) == 0 }
    }
    if left.isEmpty { return }
  }
}

@discardableResult
private func forget(_ pid: pid_t) -> ProgramOfASlot? {
  slotsTaken.withLock { known in
    for slot in 0..<programSlots where unsafe programs[slot] == pid {
      unsafe programs[slot] = 0
    }
    return known.removeValue(forKey: pid)
  }
}

private let programSlots = 256

/// The programs started and not yet waited for, 0 where none is: a block made once, as a signal handler may not
/// allocate. The handler passes the signal on to each, as a signal sent to this process alone would leave them running. It
/// reads each slot as one word; every thread that writes one holds `slotsTaken`, which the handler never takes.
private nonisolated(unsafe) let programs: UnsafeMutablePointer<pid_t> = {
  let block = UnsafeMutablePointer<pid_t>.allocate(capacity: programSlots)
  unsafe block.initialize(repeating: 0, count: programSlots)
  return unsafe block
}()

/// A program that holds a slot, as it is named when a signal ends it.
private struct ProgramOfASlot {
  let words: String
  /// Begun after the signal, by the cleanup, so none the signal ended.
  let afterTheSignal: Bool
}

private let slotsTaken = Mutex<[pid_t: ProgramOfASlot]>([:])

func makeProgramSlots() { _ = unsafe programs }

/// From a signal handler: a word read of each slot, and a call to the system.
func signalPrograms(_ signal: Int32) {
  for slot in 0..<programSlots {
    let pid = unsafe programs[slot]
    if pid > 0 { kill(-pid, signal) }
  }
}

/// Starts a program by `start`. On Linux, out of memory, the kernel kills the process whose score is highest, and a
/// session's own (an agent's, its shell's) is often larger than any one test: what this library starts is scored above
/// them, so what dies is work that can run again. A program takes its score from its parent as it is made, so this
/// process has the score while it starts one, and its own again after; a score written to the started program would miss
/// what that had started by then. One caller at a time, as the score is the whole process's.
private func scoredToDieFirst<Started>(_ start: () throws -> Started) rethrows -> Started {
  #if os(Linux)
    let file = URL(fileURLWithPath: "/proc/self/oom_score_adj")
    // a system that lets no score be read or raised starts the program with the one it has
    guard let own = try? Data(contentsOf: file), (try? Data("900".utf8).write(to: file)) != nil
    else { return try start() }
    defer { try? own.write(to: file) }
  #endif
  return try start()
}

func candidates(_ program: String, on path: String?, in folder: String?, from here: String)
  -> [String]
{
  let start = folder.map { $0.hasPrefix("/") ? $0 : "\(here)/\($0)" } ?? here
  if program.contains("/") { return [program.hasPrefix("/") ? program : "\(start)/\(program)"] }
  let path = path ?? "/usr/bin:/bin"
  return path.split(separator: ":", omittingEmptySubsequences: false).map { entry in
    let place = entry.isEmpty ? start : entry.hasPrefix("/") ? String(entry) : "\(start)/\(entry)"
    return "\(place)/\(program)"
  }
}

private func found(_ program: String, on path: String?, startingIn folder: String?) throws -> String
{
  let folders = path ?? "/usr/bin:/bin"
  let files = candidates(
    program, on: folders, in: folder, from: FileManager.default.currentDirectoryPath)
  for file in files {
    // a folder of the program's name is passed over, as the system passes over it
    let target = URL(fileURLWithPath: file).resolvingSymlinksInPath().path
    let kind =
      try? FileManager.default.attributesOfItem(atPath: target)[.type] as? FileAttributeType
    if kind == .typeRegular, FileManager.default.isExecutableFile(atPath: file) {
      // a path is given to the system as it is, which reads it in the folder the program starts in
      return program.contains("/") ? program : file
    }
  }
  if program.hasPrefix("/") {
    throw Refused("\(program) is no file that runs: give the path of one")
  }
  if program.contains("/") {
    throw Refused(
      "\(files[0]), \(program) read in the folder it starts in, is no file that runs: give its path from that "
        + "folder, or from the root")
  }
  throw Refused(
    "no folder of the PATH holds \(program) (\(folders)): install it, or add its folder to the PATH",
    notOnThePath: Refused.NotOnThePath(program: program, path: folders))
}

/// The file a program of that name is started from, as `Running` finds it on `path`, else on this process's PATH.
public func programOnPath(_ program: String, path: String? = nil) throws -> String {
  try found(program, on: path ?? environmentOfThisProcess["PATH"], startingIn: nil)
}
