import Foundation
import OneGate
import OneGateBackground
import Synchronization

/// The folder under the user's home where swiftly puts its `swift`, put first on the PATH only when no `swift` is
/// already there.
public let swiftlyBinInHome = ".local/share/swiftly/bin"

/// The build command that builds a repository's `gate` product, without `--quiet`, as named in refusal messages.
let gateBuildCommand =
  (["swift", "build", "--package-path", gateFolder, "--product", "gate"] + gateBuild).joined(
    separator: " ")

/// Runs a launcher command (`test-main`), lists launcher and repository commands when given no words, or builds and
/// replaces this process with the repository's `Gate/` program (`gateProgram`) with `words`.
public func launchGate(
  words: [String],
  environment: [String: String],
  home: String,
  currentDirectory: String,
  writeError: (String) -> Void = writeStandardError
) -> Int32 {
  if words.first == "test-main" {
    return runTestMain(Array(words.dropFirst()), home: home, writeError: writeError)
  }
  let (prepared, swift) = preparedEnvironment(
    environment, home: home, currentDirectory: currentDirectory)
  let root: String
  if words.isEmpty {
    writeError("gate: the launcher's commands are \(Background.usage)\n")
    switch gitToplevel(in: currentDirectory, environment: prepared, writeError: writeError) {
    case .root(let found) where isRegularFile("\(found)/\(gateFolder)/Package.swift"):
      root = found
    case .root(let found) where isRegularFile("\(found)/\(descriptionFile)"):
      writeError(isDescribed(found, words: []))
      return 1
    case .root, .notInRepository:
      writeError(
        "gate: there is no repository with a \(gateFolder)/ here (\(currentDirectory)), so no repository command\n"
      )
      return 1
    case .failed(let status):
      return status
    }
    guard swift != nil else {
      writeError(
        "gate: no swift on the PATH: install a Swift toolchain (swiftly on Linux, Xcode on macOS)\n"
      )
      return 1
    }
  } else {
    guard swift != nil else {
      writeError(
        "gate: no swift on the PATH: install a Swift toolchain (swiftly on Linux, Xcode on macOS)\n"
      )
      return 1
    }
    switch gitToplevel(in: currentDirectory, environment: prepared, writeError: writeError) {
    case .root(let found):
      root = found
    case .notInRepository(let status, let stderr):
      if !stderr.isEmpty { writeError("\(stderr)\n") }
      writeError(
        "gate: git rev-parse --show-toplevel ended with \(status) in \(currentDirectory), saying the above: run gate "
          + "inside the repository's checkout\n")
      return status
    case .failed(let status):
      return status
    }
    guard isRegularFile("\(root)/\(gateFolder)/Package.swift") else {
      if isRegularFile("\(root)/\(descriptionFile)") {
        writeError(isDescribed(root, words: words))
        return 1
      }
      writeError(
        "gate: \(root) holds no \(gateFolder)/Package.swift: a repository's gate is a Swift package on OneGate at "
          + "\(gateFolder)/\n")
      return 1
    }
  }
  guard let swift else { return 1 }
  let buildStatus = buildGate(
    in: root, swift: swift, environment: prepared, writeError: writeError)
  guard buildStatus == 0 else { return buildStatus }
  return execGate(in: root, words: words, environment: prepared, writeError: writeError)
}

private func runTestMain(
  _ arguments: [String],
  home: String,
  writeError: (String) -> Void
) -> Int32 {
  // refused words are told at once, before taking the lock or installing process-wide signal handlers
  let background: Background
  do {
    background = try Background(
      words: arguments, folder: "\(home)/\(backgroundFolderInHome)")
    // from before the wait for the lock, which a run of onegate test-main holds too, for hours
    try background.giveSigns()
  } catch {
    writeError("gate: \(error)\n")
    return 1
  }
  func sayLine(_ line: Line) {
    switch line {
    case .passed(let text): say(.passed(text))
    case .failed(let text): writeError("\(text)\n")
    }
  }
  return saidWhenSignalled(say: sayLine) {
    do {
      // one started by hand beside the timer's would reset the worktree it runs in
      try holdTheGateLock(
        named: "gate-test-main", in: "\(home)/\(locksFolderInHome)", say: sayLine)
      try background.run()
      return 0
    } catch {
      if let status = interruptedStatus { return status }
      writeError("gate: \(error)\n")
      return 1
    }
  }
}

/// Removes git hook variables from `environment`, and prepends `\(home)/\(swiftlyBinInHome)` to `PATH` only when no
/// `swift` is found on the PATH as given.
public func preparedEnvironment(
  _ environment: [String: String],
  home: String,
  currentDirectory: String
) -> (environment: [String: String], swift: String?) {
  var cleaned = environment
  for variable in gitVariablesOfAHook {
    cleaned[variable] = nil
  }
  if let found = findExecutable("swift", on: cleaned["PATH"], in: currentDirectory) {
    return (cleaned, found)
  }
  let swiftly = "\(home)/\(swiftlyBinInHome)"
  if let existing = cleaned["PATH"] {
    cleaned["PATH"] = existing.isEmpty ? swiftly : "\(swiftly):\(existing)"
  } else {
    cleaned["PATH"] = "\(swiftly):/usr/bin:/bin"
  }
  return (cleaned, findExecutable("swift", on: cleaned["PATH"], in: currentDirectory))
}

public func buildFailureMessage(status: Int32, output: String, root: String) -> String {
  var lines: [String] = []
  if !output.isEmpty {
    lines.append(output)
    lines.append("gate: \(gateBuildCommand) ended with \(status), saying the above, so no gate ran")
  } else {
    lines.append(
      "gate: swift build ended with \(status) and said nothing (a signal, when over 128), so no gate ran: to see "
        + "more, run \(gateBuildCommand) in \(root)")
  }
  if output.contains("was compiled with module cache path") {
    lines.append(
      "gate: \(gateFolder)/.build was built in another folder (a gate moved to \(gateFolder)/): remove "
        + "\(gateFolder)/.build and run gate again")
  }
  return lines.joined(separator: "\n") + "\n"
}

public func buildInterruptedMessage(signal: Int32) -> String {
  let name =
    switch signal {
    case SIGHUP: "SIGHUP"
    case SIGINT: "SIGINT"
    case SIGTERM: "SIGTERM"
    default: "signal \(signal)"
    }
  return
    "gate: ended by \(name), exit status \(128 + signal), while its program was built, and the build with it: no "
    + "check and no step ran\n"
}

public func writeStandardError(_ text: String) {
  try? FileHandle.standardError.write(contentsOf: Data(text.utf8))
}

/// Finds `name` on `path` (POSIX default `/usr/bin:/bin` when `path` is nil, none when empty), returning the path of
/// the first executable regular file.
func findExecutable(_ name: String, on path: String?, in currentDirectory: String) -> String? {
  if path == "" { return nil }
  let entries = (path ?? "/usr/bin:/bin").split(separator: ":", omittingEmptySubsequences: false)
  for entry in entries {
    let folder =
      entry.isEmpty
      ? currentDirectory : entry.hasPrefix("/") ? String(entry) : "\(currentDirectory)/\(entry)"
    let candidate = "\(folder)/\(name)"
    if isExecutableRegularFile(candidate) { return candidate }
  }
  return nil
}

private func isRegularFile(_ path: String) -> Bool {
  let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
  let kind =
    try? FileManager.default.attributesOfItem(atPath: resolved)[.type] as? FileAttributeType
  return kind == .typeRegular
}

private func isExecutableRegularFile(_ path: String) -> Bool {
  isRegularFile(path) && FileManager.default.isExecutableFile(atPath: path)
}

private enum Toplevel {
  case root(String)
  case notInRepository(status: Int32, stderr: String)
  case failed(Int32)
}

/// Runs `git rev-parse --show-toplevel` in `currentDirectory`, forwarding its stderr and returning the trimmed root.
private func gitToplevel(
  in currentDirectory: String,
  environment: [String: String],
  writeError: (String) -> Void
) -> Toplevel {
  guard let git = findExecutable("git", on: environment["PATH"], in: currentDirectory) else {
    writeError(
      "gate: cannot start git rev-parse --show-toplevel: no git on the PATH: install git, or add its folder to the "
        + "PATH\n")
    return .failed(1)
  }
  let scratch = FileManager.default.temporaryDirectory.appending(
    path: "gate-launcher-\(getpid())-\(UUID().uuidString)")
  do {
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
  } catch {
    writeError("gate: cannot make scratch folder \(scratch.path): \(error)\n")
    return .failed(1)
  }
  defer { try? FileManager.default.removeItem(at: scratch) }
  let stdoutPath = scratch.appending(path: "stdout").path
  let stderrPath = scratch.appending(path: "stderr").path
  // its words are read below, and it would give them in the caller's language
  var inEnglish = environment
  inEnglish["LC_ALL"] = "C"
  let pid: pid_t
  do {
    pid = try spawn(
      executable: git,
      words: ["git", "rev-parse", "--show-toplevel"],
      in: currentDirectory,
      environment: inEnglish,
      stdout: stdoutPath,
      stderr: stderrPath)
  } catch {
    writeError("gate: cannot start git rev-parse --show-toplevel: \(error)\n")
    return .failed(1)
  }
  var rawStatus: Int32 = 0
  while true {
    let waited = unsafe waitpid(pid, &rawStatus, 0)
    if waited == pid { break }
    if waited == -1, errno == EINTR { continue }
    writeError(
      unsafe "gate: cannot wait for git rev-parse --show-toplevel: \(String(cString: strerror(errno)))\n"
    )
    return .failed(1)
  }
  let stderrText: String
  do {
    stderrText = try trimmedOutput(ofFile: stderrPath)
  } catch {
    writeError("gate: cannot read git stderr from \(stderrPath): \(error)\n")
    return .failed(1)
  }
  let status = exitCode(from: rawStatus)
  if status == 128,
    stderrText.contains("not a git repository (or any")
      || stderrText.contains("this operation must be run in a work tree")
  {
    return .notInRepository(status: status, stderr: stderrText)
  }
  if !stderrText.isEmpty { writeError("\(stderrText)\n") }
  guard status == 0 else {
    writeError(
      "gate: git rev-parse --show-toplevel ended with \(status) in \(currentDirectory), saying the above: run gate "
        + "inside the repository's checkout\n")
    return .failed(status)
  }
  do {
    return .root(try trimmedOutput(ofFile: stdoutPath))
  } catch {
    writeError("gate: cannot read git output from \(stdoutPath): \(error)\n")
    return .failed(1)
  }
}

/// The first HUP, INT or TERM received while `swift build` runs.
private let buildSignal = Atomic<Int32>(0)
private let buildSignals = [SIGHUP, SIGINT, SIGTERM]

private func buildSignalSet() -> sigset_t {
  var set = sigset_t()
  unsafe sigemptyset(&set)
  for signal in buildSignals {
    unsafe sigaddset(&set, signal)
  }
  return set
}

/// Runs `swift build` for the repository's gate product in `root`, catching HUP, INT and TERM so the build is ended
/// with the launcher and its interruption is said.
private func buildGate(
  in root: String,
  swift: String,
  environment: [String: String],
  writeError: (String) -> Void
) -> Int32 {
  let scratch = FileManager.default.temporaryDirectory.appending(
    path: "gate-build-\(getpid())-\(UUID().uuidString)")
  do {
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
  } catch {
    writeError("gate: cannot make scratch folder \(scratch.path): \(error)\n")
    return 1
  }
  defer { try? FileManager.default.removeItem(at: scratch) }
  let outputPath = scratch.appending(path: "output").path

  // block signals while installing handlers and spawning so none can arrive before the child pid is known
  var mask = buildSignalSet()
  var oldMask = sigset_t()
  unsafe pthread_sigmask(SIG_BLOCK, &mask, &oldMask)

  buildSignal.store(0, ordering: .sequentiallyConsistent)
  var previous: [Int32: sigaction] = [:]
  var action = sigaction()
  let handler: @convention(c) (Int32) -> Void = { signal in
    _ = buildSignal.compareExchange(
      expected: 0, desired: signal, ordering: .sequentiallyConsistent)
  }
  #if canImport(Darwin)
    unsafe action.__sigaction_u.__sa_handler = handler
  #else
    unsafe action.__sigaction_handler.sa_handler = handler
  #endif
  action.sa_flags = 0
  action.sa_mask = buildSignalSet()
  for signal in buildSignals {
    var old = sigaction()
    if unsafe sigaction(signal, &action, &old) == 0 {
      previous[signal] = old
    }
  }
  func restoreHandlers() {
    for (signal, old) in previous {
      var restored = old
      unsafe sigaction(signal, &restored, nil)
    }
    previous.removeAll()
  }
  defer { restoreHandlers() }

  let words =
    ["swift", "build", "--package-path", gateFolder, "--product", "gate"] + gateBuild + ["--quiet"]
  let pid: pid_t
  do {
    pid = try spawn(
      executable: swift,
      words: words,
      in: root,
      environment: environment,
      stdout: outputPath,
      stderr: outputPath)
  } catch {
    restoreHandlers()
    unsafe pthread_sigmask(SIG_SETMASK, &oldMask, nil)
    writeError("gate: cannot start \(gateBuildCommand): \(error)\n")
    return 1
  }
  unsafe pthread_sigmask(SIG_SETMASK, &oldMask, nil)

  var rawStatus: Int32 = 0
  var pause: useconds_t = 1_000
  while true {
    let signal = buildSignal.load(ordering: .sequentiallyConsistent)
    if signal != 0 {
      stopBuildProcess(pid)
      writeError(buildInterruptedMessage(signal: signal))
      return 128 + signal
    }
    let waited = unsafe waitpid(pid, &rawStatus, WNOHANG)
    if waited == pid { break }
    if waited == -1, errno != EINTR {
      let error = errno
      stopBuildProcess(pid)
      writeError(
        unsafe "gate: cannot wait for swift build (\(pid)): \(String(cString: strerror(error)))\n")
      return 1
    }
    usleep(pause)
    pause = min(pause * 2, 20_000)
  }

  // block signals before restoring handlers so a signal arriving after waitpid is either handled here or delivered to
  // the restored handler rather than swallowed
  unsafe pthread_sigmask(SIG_BLOCK, &mask, nil)
  restoreHandlers()
  let lateSignal = buildSignal.load(ordering: .sequentiallyConsistent)
  unsafe pthread_sigmask(SIG_SETMASK, &oldMask, nil)
  if lateSignal != 0 {
    stopBuildProcess(pid, reaped: true)
    writeError(buildInterruptedMessage(signal: lateSignal))
    return 128 + lateSignal
  }

  let built: String
  do {
    built = try trimmedOutput(ofFile: outputPath)
  } catch {
    writeError("gate: cannot read swift build output from \(outputPath): \(error)\n")
    return 1
  }
  let status = exitCode(from: rawStatus)
  if status != 0 {
    writeError(buildFailureMessage(status: status, output: built, root: root))
    return status
  }
  if !built.isEmpty {
    writeError("\(built)\n")
  }
  return 0
}

private func stopBuildProcess(_ pid: pid_t, reaped: Bool = false) {
  var reaped = reaped
  kill(-pid, SIGTERM)
  var limit = ContinuousClock.now + .seconds(10)
  var killed = false
  while true {
    if !reaped {
      var raw: Int32 = 0
      let waited = unsafe waitpid(pid, &raw, WNOHANG)
      reaped = waited == pid || (waited == -1 && errno == ECHILD)
    }
    if reaped, kill(-pid, 0) == -1, errno == ESRCH { return }
    if ContinuousClock.now > limit {
      if killed { return }
      kill(-pid, SIGKILL)
      killed = true
      limit = ContinuousClock.now + .seconds(10)
    }
    usleep(2_000)
  }
}

private func execGate(
  in root: String,
  words: [String],
  environment: [String: String],
  writeError: (String) -> Void
) -> Int32 {
  guard unsafe chdir(root) == 0 else {
    writeError(unsafe "gate: cannot enter \(root): \(String(cString: strerror(errno)))\n")
    return 1
  }
  let argv = unsafe ([gateProgram] + words).map { unsafe strdup($0) } + [nil]
  let envp =
    unsafe environment.sorted { $0.key < $1.key }.map { unsafe strdup("\($0.key)=\($0.value)") }
    + [nil]
  defer {
    for unsafe pointer in unsafe argv + envp {
      unsafe free(pointer)
    }
  }
  fflush(nil)
  _ = unsafe execve(gateProgram, argv, envp)
  let error = errno
  writeError(
    unsafe "gate: cannot start \(gateProgram) in \(root): \(String(cString: strerror(error)))\n")
  return 1
}

private func spawn(
  executable: String,
  words: [String],
  in folder: String,
  environment: [String: String],
  stdout: String,
  stderr: String
) throws -> pid_t {
  #if canImport(Darwin)
    var actions: posix_spawn_file_actions_t?
  #else
    var actions = unsafe posix_spawn_file_actions_t()
  #endif
  var steps = unsafe [posix_spawn_file_actions_init(&actions)]
  defer { unsafe posix_spawn_file_actions_destroy(&actions) }
  #if !canImport(Darwin)
    unsafe steps.append(posix_spawn_file_actions_addclosefrom_np(&actions, 3))
  #endif
  unsafe steps.append(posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0))
  let writeFlags = O_WRONLY | O_CREAT | O_TRUNC | O_APPEND
  unsafe steps.append(posix_spawn_file_actions_addopen(&actions, 1, stdout, writeFlags, 0o644))
  unsafe steps.append(posix_spawn_file_actions_addopen(&actions, 2, stderr, writeFlags, 0o644))
  #if canImport(Darwin)
    unsafe steps.append(posix_spawn_file_actions_addchdir(&actions, folder))
  #else
    unsafe steps.append(posix_spawn_file_actions_addchdir_np(&actions, folder))
  #endif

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
  unsafe steps.append(posix_spawnattr_setpgroup(&attributes, 0))
  if let failed = steps.first(where: { $0 != 0 }) {
    throw Refused(unsafe String(cString: strerror(failed)))
  }

  let argv = unsafe words.map { unsafe strdup($0) } + [nil]
  let envp =
    unsafe environment.sorted { $0.key < $1.key }.map { unsafe strdup("\($0.key)=\($0.value)") }
    + [nil]
  defer {
    for unsafe pointer in unsafe argv + envp {
      unsafe free(pointer)
    }
  }
  fflush(nil)
  var pid = pid_t()
  let status = unsafe posix_spawn(&pid, executable, &actions, &attributes, argv, envp)
  guard status == 0 else {
    throw Refused(unsafe String(cString: strerror(status)))
  }
  return pid
}

private func exitCode(from raw: Int32) -> Int32 {
  let signal = raw & 0x7f
  return signal == 0 ? (raw >> 8) & 0xff : 128 + signal
}

private func trimmedOutput(ofFile path: String) throws -> String {
  let data = try Data(contentsOf: URL(fileURLWithPath: path))
  var text = Substring(decoding: data, as: UTF8.self)
  while text.last?.isNewline == true {
    text.removeLast()
  }
  return String(text)
}

private func isDescribed(_ root: String, words: [String]) -> String {
  "gate: \(root) has its gate in \(descriptionFile), which another program runs: run "
    + "\((["onegate"] + words).joined(separator: " "))\n"
}
