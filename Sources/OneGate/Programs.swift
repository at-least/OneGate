import Foundation
import Synchronization

public struct Refused: Error, CustomStringConvertible {
  public let description: String
  let end: End?

  public init(_ description: String) {
    self.init(description, end: nil)
  }

  init(_ description: String, end: End?) {
    self.description = description
    self.end = end
  }
}

/// A signal's number is never read as an exit status.
public enum End: Equatable, Sendable, CustomStringConvertible {
  case exited(Int32)
  case signaled(Int32)
  /// Run past its bound, and ended with every process of its group.
  case stopped(after: Int)

  public var description: String {
    switch self {
    case .exited(let status): "exit status \(status)"
    case .signaled(let signal): "signal \(signal)"
    case .stopped(let seconds):
      "its stop past its bound of \(seconds) s, with its group: end what it waited for (a test that hangs, a lock "
        + "another process holds), or give it longer (\(TheGate.fromTheDescription ? "\"stops-after\"" : "stoppingAfter:"))"
    }
  }
}

/// Why OneGate starts no such words, or nil.
func startRefusal(_ words: [String], environment: [String: String]) -> String? {
  gradleRefusal(words) ?? xcodebuildRefusal(words, environment: environment)
    ?? javaRefusal(words, environment: environment) ?? simulatorRefusal(words)
}

/// The seconds a program runs before it is taken as hung, unless its caller gives its own: one that waits for a lock
/// another process holds (SwiftPM's build folder) or for a thread blocked for good would hold the gate without end. A
/// step known to take longer, or one whose hang should end sooner, is given its own.
public let programBound = 3600

public enum Waited: ~Copyable, Sendable {
  case ended(End)
  case running(Running)
}

public struct Running: ~Copyable, Sendable {
  private let pid: pid_t
  private let signalsBefore: Int32
  /// The seconds its group has to end by itself once asked to.
  private let grace: Int

  deinit {
    let others = otherGroups(startedBy: pid)
    kill(-pid, SIGTERM)
    endGroup(of: pid, reaped: false, within: grace)
    end(others, within: grace)
  }

  public init(
    _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
    input: String = "/dev/null", output: String? = nil, errors: String? = nil
  ) throws {
    if let why = startRefusal(words, environment: environment) { throw Refused(why) }
    try self.init(
      starting: words, in: folder, environment: environment, input: input, output: output,
      errors: errors)
  }

  /// For a program that is a gate itself, which needs longer than its own programs to end: both its outputs go to
  /// `output`, and once asked to end it has `grace` seconds.
  package init(
    _ words: [String], in folder: String, environment: [String: String], output: String,
    endingWithin grace: Int
  ) throws {
    try self.init(
      starting: words, in: folder, environment: environment, output: output, errors: output,
      endingWithin: grace)
  }

  /// Starts what `startRefusal` would refuse of a gate too: OneGate's own simctl.
  init(
    starting words: [String], in folder: String? = nil, environment: [String: String] = [:],
    input: String = "/dev/null", output: String? = nil, errors: String? = nil,
    endingWithin grace: Int = groupEndSeconds
  ) throws {
    guard let first = words.first else {
      throw Refused("no program to start: the words given are empty")
    }
    try writeStandardFiles(namedIn: words)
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
    var variables = environmentOfTheGate.merging(environment) { $1 }
    // this gate's own, which a gate among its programs would write over
    variables[placeVariable] = nil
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
    // take one meanwhile (--give-way's, `gate test-main`'s), whose handler passes it on before the program is in the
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
          "cannot start \(named(words)): \(programSlots) programs are started and not waited for")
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
          unsafe "cannot start \(named(words))\(place)\(opened): \(String(cString: strerror(status)))"
        )
      }
      unsafe programs[slot] = started
      known[started] = ProgramOfASlot(words: named(words), afterTheSignal: isInterrupted)
      return started
    }
    pid = started
    self.grace = grace
    signalsBefore = signalsAtTheStart
  }

  /// One that ignores the signal is not waited for to its own end. One past its bound is given up, which ends it with
  /// every process of its group before its end is answered.
  public consuming func wait(stoppingAfter seconds: Int = programBound) throws -> End {
    let waited = try wait(upTo: Double(seconds))
    switch consume waited {
    case .ended(let end): return end
    case .running(let still):
      _ = consume still
      return .stopped(after: seconds)
    }
  }

  public consuming func wait(upTo seconds: Double) throws -> Waited {
    let pid = self.pid
    let grace = self.grace
    let limit = ContinuousClock.now + .seconds(seconds)
    // short at first, as most programs a gate runs (git, a version) end in a few milliseconds
    var pause: useconds_t = 1_000
    while true {
      // a poll sees no EINTR: a signal is told by the count
      if signalsSoFar != signalsBefore {
        discard self
        endGroup(of: pid, reaped: false, within: grace)
        throw interruptedRefusal()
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
        // the gate, asked to end, ends the group too, so the cleanup after finds no process writing
        if isInterrupted { endGroup(of: pid, reaped: true, within: grace) } else { forget(pid) }
        return .ended(end)
      }
      // polled once more after the time, so a program that ended within it is not given back
      if ContinuousClock.now > limit { return .running(self) }
      usleep(pause)
      pause = min(pause * 2, 20_000)
    }
  }

  /// Ends the program alone, at once, and waits for the rest of its group to end by itself: a filter it writes to
  /// meets the end of its input and writes what it holds.
  consuming func killAlone() {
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
    let name = "\(program.words) (process \(pid)"
    if stillRuns {
      tellOfTheEnd(left: "\(name), which still runs \(seconds) s after it was killed)")
    } else {
      tellOfTheEnd(
        ended: name + (killed ? ", killed as it still ran \(seconds) s after)" : ")"))
    }
  }
}

/// Ends the groups a program started beside its own, once its own has ended: a gate among its programs ends what it
/// started itself, and a second signal would cut its cleanup short.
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

let groupEndSeconds = 10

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
/// allocate. The handler passes the signal on to each, as a signal sent to the gate alone would leave them running. It
/// reads each slot as one word; every thread that writes one holds `slotsTaken`, which the handler never takes.
private nonisolated(unsafe) let programs: UnsafeMutablePointer<pid_t> = {
  let block = UnsafeMutablePointer<pid_t>.allocate(capacity: programSlots)
  unsafe block.initialize(repeating: 0, count: programSlots)
  return unsafe block
}()

/// A program that holds a slot, as the gate's end by a signal names it.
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
    "no folder of the PATH holds \(program) (\(folders)): "
      + (isInTheContainer
        ? "every step of gate test --all runs in a container, which has what \(containerFile) puts there: "
          + debianPackageToAdd(for: program)
        : "install it, or add its folder to the PATH")
  )
}

/// The Debian package that holds a program whose package has another name, as trixie names them: OneGate's own
/// (node for basedpyright, java for detekt) and ps (`theDebianPackagesARefusalNamesHoldTheirPrograms` installs each
/// and finds the program).
let debianPackages = ["java": "default-jre-headless", "node": "nodejs", "ps": "procps"]

/// What Gate/Dockerfile is told to add for a program its container lacks: the package by its own name where it is
/// known, else how to find it, as a package of another name than its program's is not guessed.
func debianPackageToAdd(for program: String) -> String {
  if let package = debianPackages[program] {
    return "add the Debian package \(package), which holds \(program), to its apt-get install"
  }
  return
    "add the Debian package that holds \(program) to its apt-get install (where its name is another, apt-file "
    + "search --regexp 'bin/\(program)$' names it)"
}

public func programOnPath(_ program: String, path: String? = nil) throws -> String {
  try found(program, on: path ?? environmentOfTheGate["PATH"], startingIn: nil)
}

func named(_ words: [String]) -> String {
  let shown = 12
  let more = words.count > shown ? " and \(words.count - shown) more words" : ""
  return words.prefix(shown).joined(separator: " ") + more
}

public func run(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
  stoppingAfter seconds: Int = programBound
) throws {
  let end = try Running(words, in: folder, environment: environment).wait(stoppingAfter: seconds)
  guard end == .exited(0) else { throw Refused("\(named(words)) ended with \(end)", end: end) }
}

/// What the program printed, its errors apart: refused, they come before how it ended (its output when it wrote no
/// error); passed, they are dropped.
public func answer(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
  stoppingAfter seconds: Int = programBound
) throws -> String {
  try inFolder { scratch in
    let output = "\(scratch)/output"
    let errors = "\(scratch)/errors"
    let end = try Running(
      words, in: folder, environment: environment, output: output, errors: errors
    ).wait(stoppingAfter: seconds)
    guard end == .exited(0) else {
      // a program that writes its errors to its output is read there
      let errorsText = try trimmedText(ofFile: errors)
      let lines = why(errorsText.isEmpty ? try trimmedText(ofFile: output) : errorsText)
      let said = "\(named(words)) ended with \(end)"
      throw Refused(lines.isEmpty ? said : "\(lines)\n\(said)", end: end)
    }
    return try trimmedText(ofFile: output)
  }
}

public func attempt(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
  stoppingAfter seconds: Int = programBound
) throws -> (end: End, text: String) {
  try inFolder { scratch in
    let output = "\(scratch)/output"
    let end = try Running(
      words, in: folder, environment: environment, output: output, errors: output
    ).wait(stoppingAfter: seconds)
    let text = try trimmedText(ofFile: output)
    // an XCTest's alone has no reader of its own, as Swift Testing's counts have
    RunTimer.current?.tests(in: text)
    return (end, text)
  }
}

@discardableResult
public func passing(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
  stoppingAfter seconds: Int = programBound, marks: [String] = failureMarks, fix: String,
  passed: (String) -> Bool = { _ in true }
) throws -> String {
  let (end, output) = try attempt(
    words, in: folder, environment: environment, stoppingAfter: seconds)
  guard end == .exited(0), passed(output) else {
    let said = end == .exited(0) ? fix : "\(named(words)) ended with \(end): \(fix)"
    throw Refused(
      failure(output, why: why(output, marks: marks), said: said),
      end: end == .exited(0) ? nil : end)
  }
  return output
}

/// What a line that says why a build or a test run failed holds, Swift's and Go's.
public let failureMarks = [
  "✘", "↳", "error:", "Test run with", "--- FAIL", "FAIL\t", "panic:",
]

/// Whether a line holds a mark and tells no failure: Swift Testing's of its version and the platform, and an app's in
/// the system's log, `2026-12-16 02:11:05.123 App[812:9931] …`, where an error is often a service the simulator lacks.
private func isOfNoFailure(_ line: Substring) -> Bool {
  line.hasPrefix("↳ Testing Library Version: ") || line.hasPrefix("↳ Target Platform: ")
    || line.prefixMatch(of: /\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+\S* \S+\[\d+:\w+\]\s/) != nil
}

/// How many lines of an issue's description past its own line are kept with it: the first, as a program's own words
/// come first, and the whole output stays in the file `kept` names.
public let issueLinesKept = 100

/// The lines Swift Testing starts with a mark of its own, which end the description of the issue before them.
private let swiftTestingMarks: [Character] = ["✘", "◇", "↳", "✔", "⚠", "􀢄", "􀟈", "􀄵", "􀁡"]

/// The lines after each Swift Testing issue shown, up to its next line or `issueLinesKept` of them: a caught error's
/// description runs on past a newline, as a program's own words do in it.
private func descriptions(of issues: [Int], in lines: [Substring]) -> [Int] {
  issues.filter { lines[$0].contains("✘ Test ") && lines[$0].contains(" recorded an issue") }
    .flatMap { issue in
      lines.indices[(issue + 1)...].prefix { at in
        !swiftTestingMarks.contains(lines[at].drop { $0 == " " }.first ?? " ")
      }.prefix(issueLinesKept)
    }
}

/// The lines that hold a mark, the first 60 and the last 20 of them, each issue's description after it, and the last
/// lines whatever they hold, as a cause no mark names is printed last: 10 beside marked ones, 30 when none is marked.
/// What is left out is said first.
public func why(_ output: String, marks: [String] = failureMarks) -> String {
  let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
  let marked = lines.indices.filter { at in
    marks.contains { lines[at].contains($0) } && !isOfNoFailure(lines[at])
  }
  let issues = Array(Set(marked.prefix(60) + marked.suffix(20))).sorted()
  let shown = Set(
    issues + descriptions(of: issues, in: lines) + lines.indices.suffix(marked.isEmpty ? 30 : 10))
  let said = shown.sorted().map { String(lines[$0]) }
  if said.count == lines.count { return output }
  let markedLeft = marked.filter { !shown.contains($0) }.count
  let left =
    "(\(lines.count - said.count) of the \(lines.count) lines printed are left out, \(markedLeft) of them marked as a "
    + "failure's)"
  return ([left] + said).joined(separator: "\n")
}

public func inFolder<Result>(_ work: (String) throws -> Result) throws -> Result {
  let folder = newFolder(for: nil)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let result: Result
  do {
    result = try work(folder.path)
  } catch {
    do {
      try removeTemporary(folder.path)
    } catch let removal {
      tellOfTheEnd(left: "the folder \(folder.path), which cannot be removed: \(removal)")
      throw Refused("\(error); and \(folder.path) cannot be removed: \(removal)")
    }
    throw error
  }
  do {
    try removeTemporary(folder.path)
  } catch {
    throw Refused("\(folder.path) cannot be removed: \(error)")
  }
  return result
}

/// Removes `folder`, a folder of the temporary folder, and the lock files SwiftPM leaves in the temporary folder for
/// each build inside it: named by the build folder's path, each slash an underscore, the one that holds
/// workspace-state.json.
func removeTemporary(_ folder: String) throws {
  var builds: [String] = []
  let walk = FileManager.default.enumerator(
    at: URL(fileURLWithPath: folder), includingPropertiesForKeys: [.isDirectoryKey])
  while let next = walk?.nextObject() as? URL {
    guard (try? next.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
      FileManager.default.fileExists(atPath: next.appending(path: "workspace-state.json").path)
    else { continue }
    builds.append(next.path)
    walk?.skipDescendants()
  }
  try FileManager.default.removeItem(atPath: folder)
  let temporary = FileManager.default.temporaryDirectory.path
  for build in builds {
    // macOS's temporary folder is a link, and SwiftPM names a build by both its paths
    let bare = build.hasPrefix("/private/") ? String(build.dropFirst("/private".count)) : build
    for path in Set([bare, "/private\(bare)"]) {
      let mangled = path.replacingOccurrences(of: "/", with: "_")
      for lock in ["\(mangled).lock", "\(mangled)_workspace-state.json.lock"] {
        try? FileManager.default.removeItem(atPath: "\(temporary)/\(lock)")
      }
    }
  }
}

func newFolder(for part: String?) -> URL {
  let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).lastPathComponent
  let name = ["gate", here, "\(getpid())", part, UUID().uuidString].compactMap { $0 }
  return FileManager.default.temporaryDirectory.appending(path: name.joined(separator: "-"))
}

/// A program's output need be no UTF-8.
func trimmedText(ofFile path: String) throws -> String {
  var text = Substring(
    decoding: try Data(contentsOf: URL(fileURLWithPath: path)), as: UTF8.self)
  while text.last?.isNewline == true {
    text.removeLast()
  }
  return String(text)
}
