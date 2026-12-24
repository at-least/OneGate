import Foundation

/// The temporary folder of one run of this program, made by `inAFolderOfTheRun` and given to all the run starts.
package enum FolderOfTheRun {
  /// That of the run under way on this thread, none but in the program itself: a test that runs a gate's parts in its own
  /// process has what every other test there makes beside it.
  @TaskLocal static var current: FolderOfARun?

  /// How each one's name begins, with a character that mkdtemp writes in no name, so that no other program makes one by
  /// chance. It is short, as a program makes a socket below, whose path has `bytesOfASocketsPath` at the most.
  static let beginningOfAName = "og+"
  private static let letters = Array(
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
  private static let lettersOfAName = 6

  static func newName() -> String {
    beginningOfAName
      + String((0..<lettersOfAName).map { _ in letters[Int.random(in: letters.indices)] })
  }

  static func isAName(_ name: String) -> Bool {
    name.hasPrefix(beginningOfAName) && name.count == beginningOfAName.count + lettersOfAName
      && name.dropFirst(beginningOfAName.count).allSatisfy(letters.contains)
  }

  /// The machine's temporary folder where `temporary` is what this process has for its own: the one that a run's folder
  /// stands in, as a run inside a run has its own beside the outer's. It outlives an outer one that is killed, by hours as
  /// the gate of `--unattended` does its supervisor, and the outer's folder goes then with all that is in it. Any other is
  /// taken as it is, as one that a step has named.
  static func machinesFolder(whereItsOwnIs temporary: String) -> String {
    isAName(URL(fileURLWithPath: temporary).lastPathComponent)
      ? folderHolding(temporary) : temporary
  }

  /// The folder in the same temporary folder that holds a file for each run. On Linux it names the user, as all users have
  /// one /tmp; macOS gives each a temporary folder of its own.
  static var nameOfTheFiles: String {
    #if os(macOS)
      "og"
    #else
      "og\(getuid())"
    #endif
  }

  /// The bytes a socket's path has room for (`sun_path`, its NUL left out).
  static var bytesOfASocketsPath: Int { MemoryLayout.size(ofValue: sockaddr_un().sun_path) - 1 }
}

/// A run's folder, and which one it was as the run made it, as another may stand there under its name since.
struct FolderOfARun: Sendable {
  let path: String
  let identity: IdentityOfAFolder
}

/// The folder what this process makes for itself goes in: the run's, where a run of this program made one, in this process
/// or in one that started it. TMPDIR is read here, as Foundation asks the system first on macOS, which answers no other
/// folder than one in the user's own.
package func temporaryFolder() -> String {
  guard let given = environmentOfTheGate["TMPDIR"], !given.isEmpty else {
    return FileManager.default.temporaryDirectory.path
  }
  return URL(fileURLWithPath: given).path
}

/// `work`'s answer, with a temporary folder of this run's own, in the machine's, which this process and all it starts have
/// for theirs until it ends; then it is removed, whether a signal ended the work or not, but for what `keep` marked in it.
/// It is called before the process has a second thread, as it sets variables of the environment.
///
/// What runs left that were killed is removed first (`FilesOfTheRuns`). `say` is told of that, and has nothing to tell where
/// there was none; nil for a run whose errors another program may read.
package func inAFolderOfTheRun(
  say: ((_ text: String) -> Void)?, _ work: () -> Int32
) throws -> Int32 {
  let files = try FilesOfTheRuns(
    in: FolderOfTheRun.machinesFolder(whereItsOwnIs: temporaryFolder()))
  defer { close(files.descriptor) }
  let its = try files.newFolder()
  defer { close(its.lock) }
  giveToAllItStarts(temporaryFolder: its.folder.path)
  files.removeWhatKilledRunsLeft(say: say)
  if let status = interruptedStatus {
    remove(its, of: files, say: say)
    return status
  }
  let status = FolderOfTheRun.$current.withValue(its.folder, operation: work)
  remove(its, of: files, say: say)
  return status
}

/// Removes this run's folder as it ends.
private func remove(_ its: Held, of files: FilesOfTheRuns, say: ((String) -> Void)?) {
  do {
    guard try files.remove(its.name, its.folder.identity) else { return }
    tellOfTheEnd(deleted: "the run's temporary folder \(its.folder.path)")
  } catch {
    let left =
      "the run's temporary folder \(its.folder.path), which cannot be removed whole: \(error)"
    guard let say else { return tellOfTheEnd(left: left) }
    tellOfWhatIsLeft(left, later: ": the next run of one-gate removes what then can be") { line in
      switch line {
      case .passed(let text), .failed(let text): say(text)
      }
    }
  }
}

/// A run's folder, and the descriptor of its file, by which this process holds it.
private typealias Held = (name: String, folder: FolderOfARun, lock: Int32)

/// The folder that tells which runs have a folder in the temporary folder `temporary`: it has a file for each, under the
/// name of the run's folder, which the run holds by a lock for its life. The kernel lets that go once the process has ended,
/// however it ended. In the file stand the device and the inode of the folder that the run made, and that one alone is
/// removed for it: a folder of another program's that has the name is none of the run's.
///
/// No run waits for another. One that finds the file it made held, or gone from its name, met another that looked for what
/// killed runs left, and takes another name.
private struct FilesOfTheRuns {
  let temporary: String
  let path: String
  let descriptor: Int32

  /// Makes it where it is not there yet, and refuses one that is a link, or that is not this user's alone: on a machine of
  /// several users another could write there which folders are to be removed.
  init(in temporary: String) throws {
    self.temporary = temporary
    path = "\(temporary)/\(FolderOfTheRun.nameOfTheFiles)"
    try FileManager.default.createDirectory(atPath: temporary, withIntermediateDirectories: true)
    guard unsafe mkdir(path, 0o700) == 0 || errno == EEXIST else { throw Self.refused(path) }
    descriptor = unsafe open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard descriptor >= 0 else { throw Self.refused(path) }
    do { try refuseWhereItIsNotThisUsersAlone() } catch {
      close(descriptor)
      throw error
    }
  }

  private func refuseWhereItIsNotThisUsersAlone() throws {
    let its = try status(of: descriptor)
    let refused =
      "this run has no temporary folder of its own, as \(path), which tells what runs there are, is"
    guard its.st_uid == geteuid() else {
      throw Refused(
        "\(refused) the user's of number \(its.st_uid): run the command again with TMPDIR set to a folder of your own"
      )
    }
    guard its.st_mode & 0o777 == 0o700 else {
      throw Refused(
        "\(refused) not open to its user alone (\(String(its.st_mode & 0o777, radix: 8))): chmod 700 "
          + "\(quotedForTheShell(path)), then run the command again")
    }
  }

  private func status(of descriptor: Int32) throws -> stat {
    var its = stat()
    guard unsafe fstat(descriptor, &its) == 0 else { throw Self.refused(path) }
    return its
  }

  private static func refused(_ path: String) -> Refused {
    let why = unsafe String(cString: strerror(errno))
    return Refused(
      "this run has no temporary folder of its own, for which it makes \(path): \(why): look at what stands there and at the "
        + "folder it is in with ls -ld, and at the room left there with df -h")
  }

  func newFolder() throws -> Held {
    while true {
      try refuseIfInterrupted()
      let name = FolderOfTheRun.newName()
      let lock = unsafe openat(
        descriptor, name, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
      guard lock >= 0 else {
        if errno == EEXIST { continue }
        throw Self.refused("\(path)/\(name)")
      }
      do {
        if try isHeld(lock, name), let folder = try newFolder(name, toldIn: lock) {
          return (name, folder, lock)
        }
      } catch {
        close(lock)
        throw error
      }
      close(lock)
    }
  }

  /// Nil where the name is another program's folder already. The file is there and held before the folder is, so a run that
  /// is killed between the two, or before it wrote which folder it made, leaves one that is empty.
  private func newFolder(_ name: String, toldIn file: Int32) throws -> FolderOfARun? {
    let folder = "\(temporary)/\(name)"
    guard unsafe mkdir(folder, 0o700) == 0 else {
      let why = Self.refused(folder)
      let isAnothers = errno == EEXIST
      unsafe unlinkat(descriptor, name, 0)
      if isAnothers { return nil }
      throw why
    }
    var its = stat()
    if unsafe lstat(folder, &its) == 0 {
      let identity = IdentityOfAFolder(its)
      let bytes = Array("\(identity)\n".utf8)
      if unsafe write(file, bytes, bytes.count) == bytes.count {
        return FolderOfARun(path: folder, identity: identity)
      }
    }
    let why = Self.refused(folder)
    unsafe rmdir(folder)
    unsafe unlinkat(descriptor, name, 0)
    throw why
  }

  /// Whether this process holds the file it opened now, and that is the one under its name still.
  private func isHeld(_ file: Int32, _ name: String) throws -> Bool {
    guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
      if errno == EWOULDBLOCK { return false }
      throw Self.refused("\(path)/\(name)")
    }
    var its = stat()
    guard unsafe fstatat(descriptor, name, &its, AT_SYMLINK_NOFOLLOW) == 0 else { return false }
    return IdentityOfAFolder(its) == IdentityOfAFolder(try status(of: file))
  }

  /// Whether the folder that the run `name` made is gone after it, and then its file with it. It is called by who holds the
  /// file. Without an `identity` the run was killed before it wrote that, and what it made is empty.
  func remove(
    _ name: String, _ identity: IdentityOfAFolder?, beforeTheFirst: @escaping () -> Void = {}
  ) throws -> Bool {
    let folder = "\(temporary)/\(name)"
    if let identity {
      guard
        try removeFolder(
          folder, only: identity, givingRightsBack: true, leavingWhatIsKept: true,
          beforeTheFirst: beforeTheFirst)
      else { return false }
    } else {
      unsafe rmdir(folder)
    }
    unsafe unlinkat(descriptor, name, 0)
    return true
  }

  /// Each is held as it is removed and let go before the next, so any number of them can be there. Once a signal has come,
  /// no other is begun. One that holds what a line told its reader to look at stays, and is no news at each run.
  func removeWhatKilledRunsLeft(say: ((String) -> Void)?) {
    let began = ContinuousClock.now
    var (begun, removed) = (0, 0)
    do {
      try eachName(inFolderOf: descriptor) { bytes in
        if isInterrupted { return false }
        let name = text(ofName: bytes)
        // another program's file there is no run's
        guard FolderOfTheRun.isAName(name) else { return true }
        let file = unsafe openat(
          descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return true }
        defer { close(file) }
        let before = begun
        do {
          guard try status(of: file).st_mode & S_IFMT == S_IFREG, try isHeld(file, name) else {
            return true
          }
          let isGone = try remove(name, identity(toldIn: file)) {
            if begun == 0 {
              say?(
                "one-gate: removing the temporary folders of runs that were killed, in \(temporary)"
              )
            }
            begun += 1
          }
          if isGone, begun > before { removed += 1 }
        } catch {
          say?(
            "one-gate: the temporary folder \(temporary)/\(name), whose run has ended, cannot be removed whole: \(error)"
          )
        }
        return true
      }
    } catch {
      say?("one-gate: what killed runs left in \(temporary) is not looked for to the end: \(error)")
    }
    if removed > 0 {
      say?(
        "one-gate: removed \(removed) temporary \(removed == 1 ? "folder" : "folders") of runs that were killed, "
          + "in \(temporary) (\(seconds(since: began))s)")
    }
  }

  private func identity(toldIn file: Int32) -> IdentityOfAFolder? {
    var bytes = [UInt8](repeating: 0, count: 64)
    let length = unsafe read(file, &bytes, bytes.count)
    return IdentityOfAFolder(String(decoding: bytes.prefix(max(length, 0)), as: UTF8.self))
  }
}
