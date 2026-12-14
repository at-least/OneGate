import Foundation
import Synchronization

// How the gate runs a program: posix_spawn, whose child starts with nothing of this process but what it is given: no
// descriptor but its input, output and errors, no signal blocked or ignored.

/// A check that refuses what it read, or a program that did not end with 0: the gate says `description`.
public struct Refused: Error, CustomStringConvertible {
  public let description: String
  /// How the program ended, when the refusal is of a program that ended with another status than 0.
  let end: End?

  public init(_ description: String) {
    self.init(description, end: nil)
  }

  init(_ description: String, end: End?) {
    self.description = description
    self.end = end
  }
}

/// How a program ended: a signal's number is never read as an exit status.
public enum End: Equatable, Sendable, CustomStringConvertible {
  case exited(Int32)
  case signaled(Int32)

  public var description: String {
    switch self {
    case .exited(let status): "exit status \(status)"
    case .signaled(let signal): "signal \(signal)"
    }
  }
}

/// How a wait of a time came out: the program ended, or it still runs and is given back, to wait for again.
public enum Waited: ~Copyable {
  case ended(End)
  case running(Running)
}

/// A program started and not yet waited for. One given up unwaited is ended, with every process of its group, and
/// waited for.
public struct Running: ~Copyable {
  private let pid: pid_t
  /// How many signals had asked the gate to end when it started: one since reached it too, and ends a wait of it.
  private let signalsBefore: Int32

  deinit {
    kill(-pid, SIGTERM)
    endGroup(of: pid, reaped: false)
  }

  /// Starts `words`, found on the PATH it is given, in `folder` or this process's, with this process's environment and
  /// `environment` over it. Its output and its errors are this process's, or go to the files named.
  public init(
    _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
    input: String = "/dev/null", output: String? = nil, errors: String? = nil
  ) throws {
    guard let first = words.first else {
      throw Refused("no program to start: the words given are empty")
    }
    _ = handlersInstalled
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
    // appended, so a program's output and its errors can share a file
    let write = O_WRONLY | O_CREAT | O_APPEND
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
        unsafe steps.append(posix_spawn_file_actions_addchdir(&actions, folder))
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
      throw Refused(unsafe "cannot prepare \(named(words)): \(String(cString: strerror(failed)))")
    }
    let variables = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    if let folder {
      var isFolder: ObjCBool = false
      guard unsafe FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder),
        isFolder.boolValue
      else {
        throw Refused(
          "cannot start \(named(words)): the folder \(folder) it is to start in is not there or is no folder"
        )
      }
    }
    let program: String
    do {
      program = try found(first, on: variables["PATH"], startingIn: folder)
    } catch {
      throw Refused("cannot start \(named(words)): \(error)")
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
    // take one meanwhile, and a gate has no other when it is signalled
    var before = sigset_t()
    var handled = signalsHandled()
    unsafe pthread_sigmask(SIG_BLOCK, &handled, &before)
    defer { unsafe pthread_sigmask(SIG_SETMASK, &before, nil) }
    // a slot is picked and claimed by one thread at a time, so two programs started at once never take one
    let started = try slotsTaken.withLock { _ throws(Refused) in
      guard let slot = (0..<programSlots).first(where: { unsafe programs[$0] == 0 }) else {
        throw Refused(
          "cannot start \(named(words)): \(programSlots) programs are started and not waited for")
      }
      var started = pid_t()
      let status = unsafe posix_spawn(&started, program, &actions, &attributes, argv, envp)
      guard status == 0 else {
        let place = folder.map { " in \($0)" } ?? ""
        // the files it is given are opened as it starts, and one that cannot be is reported as the program
        let files = ([input] + [output, errors].compactMap { $0 }).filter { $0 != "/dev/null" }
        let opened = files.isEmpty ? "" : " or open \(Set(files).sorted().joined(separator: " "))"
        throw Refused(
          unsafe "cannot start \(named(words))\(place)\(opened): \(String(cString: strerror(status)))"
        )
      }
      unsafe programs[slot] = started
      return started
    }
    pid = started
    signalsBefore = unsafe interruptions
  }

  /// How it ended. A signal that asked the gate to end since it started refuses the wait, once every process of its group
  /// has ended (killed after 10 seconds): one that ignores the signal is not waited for to its own end.
  public consuming func wait() throws -> End {
    let pid = self.pid
    let signalsBefore = self.signalsBefore
    // waited for here, so not ended as one given up
    discard self
    if wasInterrupted(since: signalsBefore) {
      endGroup(of: pid, reaped: false)
      throw interruptedRefusal()
    }
    while true {
      guard let end = try Self.ended(pid, options: 0) else {
        // the wait was ended by a signal (no SA_RESTART): its group is ended, and the wait refused
        if isInterrupted {
          endGroup(of: pid, reaped: false)
          try refuseIfInterrupted()
        }
        continue
      }
      // the gate, asked to end, ends the group too, so the cleanup after finds no process writing
      if isInterrupted { endGroup(of: pid, reaped: true) } else { forget(pid) }
      return end
    }
  }

  /// How it ended, or the program, still running after `seconds`. A signal that asked the gate to end since it started
  /// refuses the wait, as it does `wait()`.
  public consuming func wait(upTo seconds: Double) throws -> Waited {
    let pid = self.pid
    let limit = ContinuousClock.now + .seconds(seconds)
    while true {
      // a poll sees no EINTR: a signal is told by the count
      if wasInterrupted(since: signalsBefore) {
        discard self
        endGroup(of: pid, reaped: false)
        throw interruptedRefusal()
      }
      let end: End?
      do {
        end = try Self.ended(pid, options: WNOHANG)
      } catch {
        // a refused wait is of no child of this process, none to end
        discard self
        throw error
      }
      if let end {
        discard self
        // the gate, asked to end, ends the group too, so the cleanup after finds no process writing
        if isInterrupted { endGroup(of: pid, reaped: true) } else { forget(pid) }
        return .ended(end)
      }
      // polled once more after the time, so a program that ended within it is not given back
      if ContinuousClock.now > limit { return .running(self) }
      usleep(20_000)
    }
  }

  /// How the child `pid` ended, or nil while it has not. A wait the system refuses (no child of that pid) is no end; one
  /// ended by a signal is nil, and the wait that called decides from the count.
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

/// Waits for the program `pid` and every process of its group to end: once a signal asked the gate to end, so that the
/// cleanup after it finds no process still writing in what it removes, and for a program given up. What is left after
/// `groupEndSeconds` is killed.
private func endGroup(of pid: pid_t, reaped: Bool) {
  var reaped = reaped
  let limit = ContinuousClock.now + .seconds(groupEndSeconds)
  var killed = false
  while true {
    if !reaped {
      var raw: Int32 = 0
      let waited = unsafe waitpid(pid, &raw, WNOHANG)
      reaped = waited == pid || (waited == -1 && errno == ECHILD)
    }
    // a process of the group not yet waited for still counts, so the program is waited for first
    if reaped, kill(-pid, 0) == -1, errno == ESRCH { break }
    if ContinuousClock.now > limit {
      if killed { break }
      kill(-pid, SIGKILL)
      killed = true
    }
    usleep(2_000)
  }
  forget(pid)
}

private let groupEndSeconds = 10

private func forget(_ pid: pid_t) {
  slotsTaken.withLock { _ in
    for slot in 0..<programSlots where unsafe programs[slot] == pid {
      unsafe programs[slot] = 0
    }
  }
}

/// The signal that asked this process to end, or 0. Written by a signal handler and read between programs: one whole
/// word, set once for good.
@exclusivity(unchecked) private nonisolated(unsafe) var interruption: Int32 = 0

/// How many signals asked this process to end: a wait that polls compares it with the count when it began.
@exclusivity(unchecked) private nonisolated(unsafe) var interruptions: Int32 = 0

/// Whether a signal has asked the gate to end since `before` of them had: a wait of a program holds the count taken
/// when the program began and compares it with this.
private func wasInterrupted(since before: Int32) -> Bool {
  unsafe interruptions != before
}

private let programSlots = 256

/// The programs started and not yet waited for, 0 where none is: a block made once, as a signal handler may not
/// allocate. The handler passes the signal on to each, as a signal sent to the gate alone would leave them running. It
/// reads each slot as one word; every thread that writes one holds `slotsTaken`, which the handler never takes.
private nonisolated(unsafe) let programs: UnsafeMutablePointer<pid_t> = {
  let block = UnsafeMutablePointer<pid_t>.allocate(capacity: programSlots)
  unsafe block.initialize(repeating: 0, count: programSlots)
  return unsafe block
}()

private let slotsTaken = Mutex(())

private func signalsHandled() -> sigset_t {
  var set = sigset_t()
  unsafe sigemptyset(&set)
  for signal in [SIGINT, SIGTERM, SIGHUP] {
    unsafe sigaddset(&set, signal)
  }
  return set
}

/// Made once, by the first program started: from then SIGINT, SIGTERM and SIGHUP are passed on to every
/// program started and not waited for (one given up is ended already), and the wait under way is refused, so that what
/// is under way (a folder, a container, a server) is cleaned up on the way out, and `runGate` answers the signal's
/// end, as `exitOnError` ends this process with it. A program the cleanup starts runs to its end. A second
/// signal kills every program started and not waited for, with its group, and ends this process at once, its cleanup
/// undone, as it would with no handler: a test process that starts programs stops on it.
let handlersInstalled: Void = {
  // made here, as making it in the handler would allocate
  _ = unsafe programs
  var action = sigaction()
  let handler: @convention(c) (Int32) -> Void = { signal in
    for slot in 0..<programSlots {
      let pid = unsafe programs[slot]
      if pid > 0 { kill(-pid, signal) }
    }
    if unsafe interruption != 0 {
      for slot in 0..<programSlots {
        let pid = unsafe programs[slot]
        if pid > 0 { kill(-pid, SIGKILL) }
      }
      var none = sigaction()
      unsafe sigaction(signal, &none, nil)
      raise(signal)
      return
    }
    unsafe interruption = signal
    unsafe interruptions &+= 1
  }
  #if canImport(Darwin)
    unsafe action.__sigaction_u.__sa_handler = handler
  #else
    unsafe action.__sigaction_handler.sa_handler = handler
  #endif
  for signal in [SIGINT, SIGTERM, SIGHUP] {
    // without SA_RESTART: a wait under way ends with EINTR
    unsafe sigaction(signal, &action, nil)
  }
}()

var isInterrupted: Bool { unsafe interruption != 0 }

/// The exit status a shell says for the end by the signal that asked this process to end, or nil when none did.
var interruptedStatus: Int32? { isInterrupted ? unsafe 128 + interruption : nil }

public func refuseIfInterrupted() throws {
  if isInterrupted { throw interruptedRefusal() }
}

func interruptedRefusal() -> Refused {
  Refused(unsafe "ended by signal \(interruption)")
}

/// The files `program` may be, in the order the PATH is read: itself when it holds a slash, else it in each folder of
/// `path`, the system's PATH when none is given; a folder of the path not from the root is read in `folder`, and
/// `folder` itself, when not from the root, from `here`, the folder this process runs in.
func candidates(_ program: String, on path: String?, in folder: String?, from here: String)
  -> [String]
{
  if program.contains("/") { return [program] }
  let path = path ?? "/usr/bin:/bin"
  let start = folder.map { $0.hasPrefix("/") ? $0 : "\(here)/\($0)" } ?? here
  return path.split(separator: ":", omittingEmptySubsequences: false).map { entry in
    let place = entry.isEmpty ? start : entry.hasPrefix("/") ? String(entry) : "\(start)/\(entry)"
    return "\(place)/\(program)"
  }
}

/// The file `program` names: itself when it holds a slash, else the first executable file of its name in a folder of
/// `path`, the PATH the program is given (the system's when none), a folder of it not from the root being read in the
/// folder the program starts in, as the program reads it. The path is from the root: the program starts elsewhere.
private func found(_ program: String, on path: String?, startingIn folder: String?) throws -> String
{
  let folders = path ?? "/usr/bin:/bin"
  for file in candidates(
    program, on: folders, in: folder, from: FileManager.default.currentDirectoryPath)
  {
    // a folder of the program's name is passed over, as the system passes over it
    let target = URL(fileURLWithPath: file).resolvingSymlinksInPath().path
    let kind =
      try? FileManager.default.attributesOfItem(atPath: target)[.type] as? FileAttributeType
    if kind == .typeRegular, FileManager.default.isExecutableFile(atPath: file) {
      return file
    }
  }
  throw Refused(
    "no folder of the PATH holds \(program) (\(folders)): install it, or add its folder to the PATH"
  )
}

/// The file `program` names, found on `path` as a program started with that PATH finds it, a folder of it not from the
/// root read in this process's folder: itself when it holds a slash. `path` nil is this process's PATH, as `run` is
/// given.
public func programOnPath(_ program: String, path: String? = nil) throws -> String {
  try found(program, on: path ?? ProcessInfo.processInfo.environment["PATH"], startingIn: nil)
}

/// `words` as a message names them: a list of files is cut short.
private func named(_ words: [String]) -> String {
  let shown = 12
  let more = words.count > shown ? " and \(words.count - shown) more words" : ""
  return words.prefix(shown).joined(separator: " ") + more
}

/// Runs `words` to their end, their output this process's, and refuses any end but 0.
public func run(_ words: [String], in folder: String? = nil, environment: [String: String] = [:])
  throws
{
  let end = try Running(words, in: folder, environment: environment).wait()
  guard end == .exited(0) else { throw Refused("\(named(words)) ended with \(end)", end: end) }
}

/// What `words` print, without the newlines at its end; their errors are this process's. Refuses any end but 0.
public func answer(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:]
) throws -> String {
  try inFolder { scratch in
    let output = "\(scratch)/output"
    let end = try Running(words, in: folder, environment: environment, output: output).wait()
    guard end == .exited(0) else {
      throw Refused("\(named(words)) ended with \(end)", end: end)
    }
    return try trimmedText(ofFile: output)
  }
}

/// How `words` end, whatever the end, and what they print, their errors with it.
public func attempt(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:]
) throws -> (end: End, text: String) {
  try inFolder { scratch in
    let output = "\(scratch)/output"
    let end = try Running(
      words, in: folder, environment: environment, output: output, errors: output
    ).wait()
    return (end, try trimmedText(ofFile: output))
  }
}

/// Runs `words` with their output and errors kept, and answers what they printed; refuses an end but 0, or what they
/// printed when `passed` does not read it as passed (a test run that ran no test ends with 0 too), with the lines
/// `why` picks of it and `fix` after them.
@discardableResult
public func passing(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:], fix: String,
  passed: (String) -> Bool = { _ in true }
) throws -> String {
  let (end, output) = try attempt(words, in: folder, environment: environment)
  guard end == .exited(0), passed(output) else {
    let lines = why(output)
    let said = end == .exited(0) ? fix : "\(named(words)) ended with \(end): \(fix)"
    throw Refused(lines.isEmpty ? said : "\(lines)\n\(said)", end: end == .exited(0) ? nil : end)
  }
  return output
}

/// The lines of `output`, a build's or a test run's, that say why it failed: those holding one of `marks`, the first
/// 60, or the last 30 lines when none does. The default marks are Swift's (a failed test, its issue, a compiler error,
/// a run's count) and Go's (a failed test or package, a panic).
public func why(
  _ output: String,
  marks: [String] = ["✘", "↳", "error:", "Test run with", "--- FAIL", "FAIL\t", "panic:"]
) -> String {
  let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
  let marked = lines.filter { line in marks.contains { line.contains($0) } }
  return (marked.isEmpty ? Array(lines.suffix(30)) : Array(marked.prefix(60))).joined(
    separator: "\n")
}

/// Runs `work` with the path of an empty folder of its own, gone after it, and refuses a folder it cannot remove.
public func inFolder<Result>(_ work: (String) throws -> Result) throws -> Result {
  let folder = newFolder(for: nil)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let result: Result
  do {
    result = try work(folder.path)
  } catch {
    do {
      try FileManager.default.removeItem(at: folder)
    } catch let removal {
      throw Refused("\(error); and \(folder.path) cannot be removed: \(removal)")
    }
    throw error
  }
  do {
    try FileManager.default.removeItem(at: folder)
  } catch {
    throw Refused("\(folder.path) cannot be removed: \(error)")
  }
  return result
}

/// The path of a new folder in the temporary folder, named for the folder this process runs in, a gate's repository,
/// this process and the part it is for, so that a folder left behind names what made it.
func newFolder(for part: String?) -> URL {
  let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).lastPathComponent
  let name = ["gate", here, "\(getpid())", part, UUID().uuidString].compactMap { $0 }
  return FileManager.default.temporaryDirectory.appending(path: name.joined(separator: "-"))
}

/// The text of a file a program wrote, without the newlines at its end; a program's output need be no UTF-8.
private func trimmedText(ofFile path: String) throws -> String {
  var text = Substring(
    decoding: try Data(contentsOf: URL(fileURLWithPath: path)), as: UTF8.self)
  while text.last?.isNewline == true {
    text.removeLast()
  }
  return String(text)
}
