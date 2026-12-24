import Foundation

/// The temporary folder of one run of this program, made by `inAFolderOfTheRun` and given to all the run starts.
package enum FolderOfTheRun {
  /// That of the run under way on this thread, none but in the program itself: a test that runs a gate's parts in its own
  /// process has what every other test there makes beside it.
  @TaskLocal package static var current: String?

  /// The one folder of a machine's temporary folder that holds the runs' own, a few letters long, as a program makes a
  /// socket below, whose path has `bytesOfASocketsPath` at the most. On Linux it names the user, as all users have one /tmp;
  /// macOS gives each a temporary folder of its own.
  static var nameOfAll: String {
    #if os(macOS)
      "og"
    #else
      "og\(getuid())"
    #endif
  }

  /// How the name of a run's folder ends, in which mkdtemp fills six letters in.
  static let template = "XXXXXX"

  /// The path of a run's folder in the temporary folder `temporary`, its letters to be filled in.
  static func path(in temporary: String) -> String { "\(temporary)/\(nameOfAll)/\(template)" }

  /// The bytes a socket's path has room for (`sun_path`, its NUL left out).
  static var bytesOfASocketsPath: Int { MemoryLayout.size(ofValue: sockaddr_un().sun_path) - 1 }
}

/// The folder what this process makes for itself goes in: the run's, where a run of this program made one, in this process
/// or in one that started it.
package func temporaryFolder() -> String {
  #if os(macOS)
    // the system may have answered this process before the variables were set, and is not asked again then
    if let inTheSystems = environmentOfTheGate[variableOfTheSystemsFolder],
      let given = environmentOfTheGate["TMPDIR"].map(withoutTheLastSlash),
      given.hasSuffix("/\(inTheSystems)")
    {
      return given
    }
  #endif
  return withoutTheLastSlash(FileManager.default.temporaryDirectory.path)
}

private func withoutTheLastSlash(_ path: String) -> String {
  path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
}

/// `work`'s answer, with a temporary folder of this run's own, in the machine's, which this process and all it starts have
/// for theirs until it ends; then it is removed, whether a signal ended the work or not, but for what `keep` marked in it.
/// It is called before the process has a second thread, as it sets variables of the environment.
///
/// The run holds it by a lock, which the kernel lets go once this process has ended, however it ended. So what runs left
/// that were killed is told from what runs under way have, and is removed first. `say` is of standard error, as another
/// program may read a command's output.
package func inAFolderOfTheRun(
  say: @escaping (_ text: String) -> Void, _ work: () -> Int32
) throws -> Int32 {
  let temporary = withoutTheLastSlash(FileManager.default.temporaryDirectory.path)
  let all = try FolderOfAll(in: temporary)
  defer { close(all.descriptor) }
  let its = try all.whileHeld(say: say) { try all.newFolderHeld() }
  defer { close(its.lock) }
  giveToAllItStarts(temporaryFolder: its.folder, in: temporary)
  removeWhatKilledRunsLeft(in: all, say: say)
  if let status = interruptedStatus {
    remove(its.folder, say: say)
    return status
  }
  let status = FolderOfTheRun.$current.withValue(its.folder, operation: work)
  remove(its.folder, say: say)
  return status
}

/// Removes this run's folder as it ends.
private func remove(_ folder: String, say: (String) -> Void) {
  do {
    guard try removeFolder(folder, givingRightsBack: true, leavingWhatIsKept: true) else { return }
    tellOfTheEnd(deleted: "the run's temporary folder \(folder)")
  } catch {
    tellOfWhatIsLeft(
      "the run's temporary folder \(folder), which cannot be removed whole: \(error)",
      later: ": the next run of one-gate removes what then can be"
    ) { line in
      switch line {
      case .passed(let text), .failed(let text): say(text)
      }
    }
  }
}

/// The folder of a machine's temporary folder in which each run has its own.
private struct FolderOfAll {
  let path: String
  let descriptor: Int32

  private static let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC

  /// Makes it where it is not there yet, and refuses one that is not this user's alone: on a machine of several users
  /// another could have made it, to read what this one's programs write there.
  init(in temporary: String) throws {
    path = "\(temporary)/\(FolderOfTheRun.nameOfAll)"
    try FileManager.default.createDirectory(atPath: temporary, withIntermediateDirectories: true)
    guard unsafe mkdir(path, 0o700) == 0 || errno == EEXIST else { throw Self.refused(path) }
    descriptor = unsafe open(path, Self.flags)
    guard descriptor >= 0 else { throw Self.refused(path) }
    do { try refuseWhereItIsNotThisUsersAlone() } catch {
      close(descriptor)
      throw error
    }
  }

  private func refuseWhereItIsNotThisUsersAlone() throws {
    var its = stat()
    guard unsafe fstat(descriptor, &its) == 0 else { throw Self.refused(path) }
    guard its.st_uid == geteuid() else {
      throw Refused(
        "this run has no temporary folder of its own, which it makes in \(path): that is the user's of number "
          + "\(its.st_uid), who could read what this run's programs write there: run the command again with TMPDIR set to a "
          + "folder of your own")
    }
    guard its.st_mode & 0o022 == 0 else {
      throw Refused(
        "this run has no temporary folder of its own, which it makes in \(path): others may write in that, and so put "
          + "theirs in its place: chmod go-w \(quotedForTheShell(path)), then run the command again"
      )
    }
  }

  private static func refused(_ path: String) -> Refused {
    let why = unsafe String(cString: strerror(errno))
    return Refused(
      "this run has no temporary folder of its own, which it makes in \(path): \(why): look at that folder and at the one "
        + "it is in with ls -ld, and at the room left there with df -h")
  }

  /// No other run makes its folder or looks for those of killed runs meanwhile, so none takes one that is made and not
  /// held yet for one that was left.
  func whileHeld<Made>(say: (String) -> Void, _ work: () throws -> Made) throws -> Made {
    try takeAndSayTheWait(
      descriptor, LOCK_EX, path, of: "the folder of the runs' temporary folders",
      sayingEach: .seconds(60)
    ) { line in
      switch line {
      case .passed(let text), .failed(let text): say(text)
      }
    }
    defer { flock(descriptor, LOCK_UN) }
    return try work()
  }

  /// A folder for this run, and the descriptor by which this process holds it.
  func newFolderHeld() throws -> (folder: String, lock: Int32) {
    var template = Array("\(path)/\(FolderOfTheRun.template)".utf8CString)
    guard let made = unsafe mkdtemp(&template) else { throw Self.refused(path) }
    let folder = unsafe String(cString: made)
    let lock = unsafe open(folder, Self.flags)
    guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Self.refused(folder) }
    return (folder, lock)
  }

  /// Holds the folder `name` where the run it was made for has ended, else answers none.
  func heldWhereItsRunHasEnded(_ name: [CChar]) -> Int32? {
    // nothing else is ever made there
    guard name.count == FolderOfTheRun.template.utf8.count + 1 else { return nil }
    let lock = unsafe openat(descriptor, name, Self.flags)
    guard lock >= 0 else { return nil }
    var its = stat()
    // one that another run removed after it was opened is gone
    if flock(lock, LOCK_EX | LOCK_NB) == 0,
      unsafe fstatat(descriptor, name, &its, AT_SYMLINK_NOFOLLOW) == 0
    {
      return lock
    }
    close(lock)
    return nil
  }
}

/// Each is held as it is removed and let go before the next, so any number of them can be there. Once a signal has come, no
/// other is begun. One that holds what a line told its reader to look at stays, and is no news at each run.
private func removeWhatKilledRunsLeft(in all: FolderOfAll, say: @escaping (String) -> Void) {
  let began = ContinuousClock.now
  var removed = 0
  var isBegun = false
  func sayTheBeginning() {
    if isBegun { return }
    isBegun = true
    say("one-gate: removing the temporary folders of runs that were killed, in \(all.path)")
  }
  do {
    var stopped: (any Error)?
    try eachName(inFolderOf: all.descriptor) { name in
      if isInterrupted { return false }
      do {
        guard let lock = try all.whileHeld(say: say, { all.heldWhereItsRunHasEnded(name) }) else {
          return true
        }
        defer { close(lock) }
        let folder = "\(all.path)/\(text(ofName: name))"
        do {
          let isGone = try removeFolder(
            folder, givingRightsBack: true, leavingWhatIsKept: true, beforeTheFirst: sayTheBeginning
          )
          if isGone { removed += 1 }
        } catch {
          say(
            "one-gate: the temporary folder \(folder), whose run has ended, cannot be removed whole: \(error)"
          )
        }
        return true
      } catch {
        stopped = error
        return false
      }
    }
    if let stopped { throw stopped }
  } catch {
    if !isInterrupted {
      say("one-gate: what killed runs left in \(all.path) is not looked for to the end: \(error)")
    }
  }
  if removed > 0 {
    say(
      "one-gate: removed \(removed) temporary \(removed == 1 ? "folder" : "folders") of runs that were killed, "
        + "in \(all.path) (\(seconds(since: began))s)")
  }
}
