import Foundation

/// What a folder's name has after it in the name of an empty folder beside it, by which it stays: it was told of as one
/// that holds something to read, or that is to be deleted by hand.
package let markOfWhatStays = ".one-gate-keeps"

/// Has `folder` stay where the run's folder that it is in, or one around that, is removed, at the run's end and by a
/// later run (`removeFolder`): for one that a line tells its reader to look into. It goes with that folder once it is deleted
/// itself. An empty folder is its mark, as that can be made with no file left to open. Answers what that line says at its
/// end where the mark cannot be made, else nothing.
func keep(_ folder: String) -> String {
  if unsafe mkdir("\(folder)\(markOfWhatStays)", 0o700) == 0 || errno == EEXIST { return "" }
  return
    "; it goes as the run ends, as it cannot be marked as one that stays: \(systemsWords())"
}

/// Which folder one is, whatever its name: no other on the machine has both while it is there.
struct IdentityOfAFolder: Equatable, Sendable, CustomStringConvertible {
  private let device: UInt64
  private let inode: UInt64

  init(_ its: stat) {
    device = UInt64(truncatingIfNeeded: its.st_dev)
    inode = UInt64(its.st_ino)
  }

  /// Read back from its `description`.
  init?(_ text: String) {
    let numbers = text.split(whereSeparator: \.isWhitespace).map { UInt64($0) }
    guard numbers.count == 2, let device = numbers[0], let inode = numbers[1] else { return nil }
    self.device = device
    self.inode = inode
  }

  var description: String { "\(device) \(inode)" }
}

/// Removes `folder` with all it holds, and refuses, naming the first of them, where anything of it is left: each name in it
/// is looked at, whatever stays before it, and where one could not be, the refusal says so. One that is
/// gone is removed. `leavingWhatIsKept` is for the folder of a run: what `keep` marked stays, with the folders around it,
/// and is no refusal. A folder of one call or one part goes with what is marked in it, as whoever made it read what was told.
///
/// What goes is the folder's own alone: each name is removed out of the folder that holds it, which is held open, so no
/// link is followed, the one a program puts in a folder's place meanwhile neither; and a mount in it is left with all it
/// holds, one of a folder of the same disk too. `givingRightsBack` is for a folder in which a program may have taken this
/// user's own right to a folder away, as Go's modules are and as a reviewer may: of a folder of its own, no mount and no
/// link, it gives that back.
///
/// Where all that is left is what macOS guards, the refusal is a `LeftToWhoHasTheRight`.
///
/// With `only` it is removed where it is that one, and else the one that is meant is gone.
///
/// It starts no program and waits for none, so a signal neither ends it nor keeps it from its start. `beforeTheFirst` is
/// called as it comes to the first thing it removes. Answers whether the folder is gone, which it is but where something was
/// kept.
@discardableResult
func removeFolder(
  _ folder: String, only identity: IdentityOfAFolder? = nil, givingRightsBack: Bool = false,
  leavingWhatIsKept: Bool = false,
  beforeTheFirst: @escaping () -> Void = {}
) throws -> Bool {
  let holding = folderHolding(folder)
  let parent = unsafe open(holding, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
  guard parent >= 0 else {
    if errno == ENOENT { return true }
    throw Refused("\(holding), which holds it, cannot be opened: \(systemsWords())")
  }
  defer { close(parent) }
  var removal = Removal(
    givesRightsBack: givingRightsBack, leavesWhatIsKept: leavingWhatIsKept,
    mount: try mount(of: parent), beforeTheFirst: beforeTheFirst)
  let name = Array(URL(fileURLWithPath: folder).lastPathComponent.utf8CString)
  let isGone = removal.remove(name, only: identity, in: parent, at: folder)
  if isGone || removal.left.count == 0 { return isGone }
  if removal.left.isGuardedAlone {
    throw LeftToWhoHasTheRight(description: removal.left.said(of: folder))
  }
  throw Refused(removal.left.said(of: folder))
}

/// A call that the system refused as this user has no right to it, in its words after what was asked.
struct DeniedByTheSystem: Error, CustomStringConvertible {
  let description: String

  /// Of the call that has just failed: any other failure is a `Refused` in the same words.
  static func orRefused(_ beginning: String = "") -> any Error {
    let isDenied = errno == EACCES || errno == EPERM
    let words = beginning + systemsWords()
    return isDenied ? DeniedByTheSystem(description: words) : Refused(words)
  }
}

/// All that the removal of a folder left is what macOS guards (`isGuardedByMacOS`), which a program with the right to it
/// removes later.
struct LeftToWhoHasTheRight: Error, CustomStringConvertible {
  let description: String
}

#if os(macOS)
  /// Whether the call that has just failed on the folder `name` was refused by a guard of the system's, not by the folder's
  /// rights, which are told by EACCES. macOS 27 lets a program list or remove `TemporaryItems` in the user's temporary folder,
  /// or in a folder there, where it has Full Disk Access, or the program that answers for it has: others are refused both,
  /// the one that made it too. Foundation makes one for each file it writes whole or replaces, and leaves it empty.
  private func isGuardedByMacOS(_ name: [CChar], refusedBy code: Int32) -> Bool {
    code == EPERM && text(ofName: name).lowercased() == "temporaryitems"
  }
#endif

/// What the removal of a folder left, of which so many are named, the mounts first: the command that removes all of it at
/// once is safe only where none is there any more.
struct LeftByARemoval {
  static let named = 10

  private(set) var count = 0
  private var mounts: [String] = []
  private var others: [String] = []
  private var guarded = 0
  /// Whether something is left that another user made, as root alone, or that user, can remove it.
  private var isAnotherUsersInPart = false
  /// The first of which it is not known that all in it was looked at, so a mount may stand there that is not told of.
  private var notAllSeen: String?

  mutating func add(mount path: String) {
    count += 1
    if mounts.count < Self.named {
      mounts.append(
        "\(path): a mount, of which nothing is removed: umount \(quotedForTheShell(path))")
    }
  }

  /// Its owner is named where that is another user and the system denied it, as a program that ran as root in a container
  /// leaves files; any other error is no fault of that user's.
  mutating func add(_ path: String, because error: any Error, of owner: uid_t) {
    count += 1
    var why = "\(error)"
    if error is DeniedByTheSystem, owner != geteuid() {
      isAnotherUsersInPart = true
      why += ", as it is the user's of number \(owner)"
    }
    if others.count < Self.named { others.append("\(path): \(why)") }
  }

  /// As the other, of one in which something may stand that was not looked at.
  mutating func add(notAllSeen path: String, because error: any Error, of owner: uid_t) {
    if notAllSeen == nil { notAllSeen = path }
    add(path, because: error, of: owner)
  }

  mutating func add(guarded path: String, because error: any Error) {
    guarded += 1
    add(
      notAllSeen: path,
      because: Refused(
        "\(error), as macOS lets only a program with Full Disk Access, its own or that of the program it was started by, "
          + "list or remove this folder, which Foundation makes to write a file whole"),
      of: geteuid())
  }

  var isGuardedAlone: Bool { count > 0 && guarded == count }

  func said(of folder: String) -> String {
    let told = (mounts + others).prefix(Self.named)
    let command: String
    if let notAllSeen, !isGuardedAlone {
      command =
        "; not all that stands in \(notAllSeen) could be looked at, so something may be mounted there that is not named "
        + "here: look for it in what the command mount prints, before anything is removed with root's rights"
    } else if isAnotherUsersInPart {
      // one command for the whole of it, as a container may have left any number of files
      command =
        "; sudo rm -rf \(quotedForTheShell(folder)) removes it, once nothing is mounted in it"
    } else {
      command = ""
    }
    return told.joined(separator: "; ")
      + (count > told.count ? "; and \(count - told.count) more" : "") + command
  }
}

/// Tells the mount that what the descriptor is of stands in from every other: by its number on Linux, as a folder bound
/// into another (`mount --bind`) is of the same device, and by the device on macOS, which binds none.
private func mount(of descriptor: Int32) throws -> UInt64 {
  #if os(Linux)
    let file = "/proc/self/fdinfo/\(descriptor)"
    let information = unsafe open(file, O_RDONLY | O_CLOEXEC)
    guard information >= 0 else {
      throw Refused("\(file), which tells its mount, cannot be opened: \(systemsWords())")
    }
    defer { close(information) }
    // pos, flags, mnt_id and ino, a line each
    var bytes = [UInt8](repeating: 0, count: 512)
    let length = unsafe read(information, &bytes, bytes.count)
    let said = String(decoding: bytes.prefix(max(length, 0)), as: UTF8.self)
    guard let line = said.split(separator: "\n").first(where: { $0.hasPrefix("mnt_id:") }),
      let number = UInt64(line.dropFirst("mnt_id:".count).trimmingCharacters(in: .whitespaces))
    else { throw Refused("\(file) names no mount: \(said)") }
    return number
  #else
    var its = stat()
    guard unsafe fstat(descriptor, &its) == 0 else {
      throw Refused("the device it is on cannot be told: \(systemsWords())")
    }
    return UInt64(bitPattern: Int64(its.st_dev))
  #endif
}

/// Gives `look` each name in the folder that the descriptor is of, as the system has it, with the NUL at its end, until it
/// answers false. A name need be no UTF-8.
func eachName(inFolderOf descriptor: Int32, _ look: (_ name: [CChar]) -> Bool) throws {
  // a description of its own, which begins at the first name
  let own = unsafe openat(descriptor, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
  guard own >= 0 else { throw DeniedByTheSystem.orRefused("it cannot be opened: ") }
  try eachName(closing: own, look)
}

/// As `eachName(inFolderOf:)`, by a descriptor of the folder that nothing was read of, which it closes. It asks for the right
/// to read the folder alone, where the other asks for that to look into it too.
func eachName(closing own: Int32, _ look: (_ name: [CChar]) -> Bool) throws {
  guard let listing = unsafe fdopendir(own) else {
    let why = systemsWords()
    close(own)
    throw Refused("it cannot be listed: \(why)")
  }
  defer { unsafe closedir(listing) }
  guard let toItsName = MemoryLayout<dirent>.offset(of: \dirent.d_name) else {
    throw Refused("it cannot be listed, as Swift gives no place of a name in an entry (dirent)")
  }
  while true {
    errno = 0
    guard let entry = unsafe readdir(listing) else {
      if errno != 0 { throw Refused("it cannot be listed to its end: \(systemsWords())") }
      return
    }
    // read where it stands: a copy of the entry would read past the end of a short one
    let start = unsafe UnsafeRawPointer(entry) + toItsName
    let text = unsafe start.assumingMemoryBound(to: CChar.self)
    let name = unsafe Array(UnsafeBufferPointer(start: text, count: strlen(text) + 1))
    if name == [46, 0] || name == [46, 46, 0] { continue }
    if !look(name) { return }
  }
}

/// A name as `eachName` gives it, as text.
func text(ofName name: [CChar]) -> String {
  String(decoding: name.dropLast().map(UInt8.init(bitPattern:)), as: UTF8.self)
}

#if os(Linux)
  /// O_PATH, which Swift's Glibc does not have: of a folder this user may not read too.
  private let openedForItsPlaceAlone: Int32 = 0o10000000
#endif

/// The first `most` of the names it is given that come after `last` in the order of their bytes, of which no more than twice
/// as many are in memory at once. By that order a folder of any number of names is gone through, each met once.
struct FirstNames {
  private let last: [CChar]
  private let most: Int
  private(set) var held: [[CChar]] = []
  /// The last of the first `most`, once so many were given: none after it is one of them.
  private var end: [CChar]?

  /// Each name with the NUL at its end; `[0]` comes before every other.
  init(_ most: Int, after last: [CChar]) { (self.most, self.last) = (most, last) }

  private static func isBefore(_ one: [CChar], _ other: [CChar]) -> Bool {
    unsafe strcmp(one, other) < 0
  }

  mutating func add(_ name: [CChar]) {
    guard Self.isBefore(last, name) else { return }
    if let end, !Self.isBefore(name, end) { return }
    held.append(name)
    if held.count >= 2 * most { cut() }
  }

  private mutating func cut() {
    guard held.count > most else { return }
    held.sort(by: Self.isBefore)
    held.removeLast(held.count - most)
    end = held.last
  }

  /// Those names, and the last of them where more come after it.
  mutating func taken() -> (names: [[CChar]], next: [CChar]?) {
    cut()
    return (held, end)
  }
}

private struct Removal {
  /// How many names of a folder are removed by one reading of it (`FirstNames`).
  static let atOnce = 10_000

  let givesRightsBack: Bool
  let leavesWhatIsKept: Bool
  let mount: UInt64
  let beforeTheFirst: () -> Void
  private var hasBegun = false
  private(set) var left = LeftByARemoval()

  init(
    givesRightsBack: Bool, leavesWhatIsKept: Bool, mount: UInt64,
    beforeTheFirst: @escaping () -> Void
  ) {
    self.givesRightsBack = givesRightsBack
    self.leavesWhatIsKept = leavesWhatIsKept
    self.mount = mount
    self.beforeTheFirst = beforeTheFirst
  }

  /// Whether the name is gone after it.
  private mutating func unlink(
    _ name: [CChar], _ its: stat, in parent: Int32, at path: String, flags: Int32
  ) -> Bool {
    if !hasBegun {
      hasBegun = true
      beforeTheFirst()
    }
    if unsafe unlinkat(parent, name, flags) == 0 || errno == ENOENT { return true }
    let code = errno
    let error = DeniedByTheSystem.orRefused()
    // a file may be a mount, as one that docker gives a container is, and a folder may have become one since
    if code == EBUSY, isAMount(name, in: parent) { return leave(mount: path) }
    // what holds it may be a mount that cannot be told, what came into it meanwhile was looked at by nobody, and a folder
    // may have taken a file's place
    if [EBUSY, ENOTEMPTY, EEXIST, EISDIR].contains(code) {
      return leave(notAllSeen: path, because: error, of: its.st_uid)
    }
    return leave(path, because: error, of: its.st_uid)
  }

  private mutating func leave(_ path: String, because error: any Error, of owner: uid_t) -> Bool {
    left.add(path, because: error, of: owner)
    return false
  }

  private mutating func leave(
    notAllSeen path: String, because error: any Error, of owner: uid_t
  ) -> Bool {
    left.add(notAllSeen: path, because: error, of: owner)
    return false
  }

  private mutating func leave(mount path: String) -> Bool {
    left.add(mount: path)
    return false
  }

  /// Whether `name`, in the folder that `parent` is of, is gone after it. What stays by its mark is none that is left.
  mutating func remove(
    _ name: [CChar], only identity: IdentityOfAFolder? = nil, in parent: Int32, at path: String
  ) -> Bool {
    var its = stat()
    guard unsafe fstatat(parent, name, &its, AT_SYMLINK_NOFOLLOW) == 0 else {
      // whose it is cannot be told
      return errno == ENOENT
        ? true : leave(notAllSeen: path, because: Refused(systemsWords()), of: geteuid())
    }
    if let identity, identity != IdentityOfAFolder(its) { return true }
    guard its.st_mode & S_IFMT == S_IFDIR else {
      return unlink(name, its, in: parent, at: path, flags: 0)
    }
    if leavesWhatIsKept, isMarked(name, in: parent) { return false }
    do {
      switch try opened(name, its, in: parent) {
      case .none: return true
      case .aMount: return leave(mount: path)
      case .guarded(let error):
        left.add(guarded: path, because: error)
        return false
      case .folder(let folder):
        defer { close(folder) }
        guard try removeAll(in: folder, at: path) else { return false }
      }
    } catch { return leave(notAllSeen: path, because: error, of: its.st_uid) }
    return unlink(name, its, in: parent, at: path, flags: AT_REMOVEDIR)
  }

  /// Whether nothing is left in the folder. Each of its names is looked at once, whatever stays, and `atOnce` of them are
  /// removed at a time, as nothing bounds how many it holds. None is removed of a folder that is being read, as APFS and
  /// ext4 may pass over others then: it is read anew for the next ones.
  private mutating func removeAll(in folder: Int32, at path: String) throws -> Bool {
    var isEmpty = true
    var last: [CChar]? = [0]
    while let after = last {
      var first = FirstNames(Self.atOnce, after: after)
      try eachName(inFolderOf: folder) { name in
        first.add(name)
        return true
      }
      let (names, next) = first.taken()
      for name in names where !remove(name, in: folder, at: "\(path)/\(text(ofName: name))") {
        isEmpty = false
      }
      last = next
    }
    return isEmpty
  }

  /// Whether the folder is one that stays, or the mark of one that is there.
  private func isMarked(_ name: [CChar], in parent: Int32) -> Bool {
    func isThere(_ name: [CChar]) -> Bool {
      var its = stat()
      return unsafe fstatat(parent, name, &its, AT_SYMLINK_NOFOLLOW) == 0
    }
    let mark = Array(markOfWhatStays.utf8CString)
    // each ends with a NUL
    let bytes = name.dropLast()
    if bytes.count >= mark.count, bytes.suffix(mark.count - 1).elementsEqual(mark.dropLast()) {
      return isThere(bytes.dropLast(mark.count - 1) + [0])
    }
    return isThere(bytes + mark)
  }

  private enum Opened {
    case folder(Int32)
    case aMount
    /// By macOS, whose answer it is.
    case guarded(any Error)
    case none
  }

  /// The folder that `its` tells of, opened to be read, its rights given back where they are to be. What is judged is what is
  /// changed and read: neither a mount nor another folder that takes its place meanwhile is changed.
  private func opened(_ name: [CChar], _ its: stat, in parent: Int32) throws -> Opened {
    let rightsAreGivenBack = givesRightsBack && its.st_mode & 0o700 != 0o700
    let another = Refused("another took its place as it was to be removed")
    #if os(Linux)
      // its place alone is opened by its name, which asks for no right to it, and the rest goes by that descriptor
      let place = unsafe openat(
        parent, name, openedForItsPlaceAlone | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      guard place >= 0 else {
        if errno == ENOENT { return .none }
        throw DeniedByTheSystem.orRefused("its mount cannot be told: ")
      }
      defer { close(place) }
      guard try OneGateSteps.mount(of: place) == mount else { return .aMount }
      guard try identity(of: place) == IdentityOfAFolder(its) else { throw another }
      let path = "/proc/self/fd/\(place)"
      // where it may not, what cannot be removed out of it then says so
      if rightsAreGivenBack { unsafe chmod(path, 0o700) }
      let folder = unsafe open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
      guard folder >= 0 else { throw DeniedByTheSystem.orRefused() }
      return .folder(folder)
    #else
      guard UInt64(bitPattern: Int64(its.st_dev)) == mount else { return .aMount }
      let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
      var folder = unsafe openat(parent, name, flags)
      if folder < 0, errno == EACCES, givesRightsBack,
        // by its name, as the system opens none that this user may not read
        unsafe fchmodat(parent, name, 0o700, AT_SYMLINK_NOFOLLOW) == 0
      {
        folder = unsafe openat(parent, name, flags)
      }
      guard folder >= 0 else {
        let code = errno
        if code == ENOENT { return .none }
        let error = DeniedByTheSystem.orRefused()
        if isGuardedByMacOS(name, refusedBy: code) { return .guarded(error) }
        throw error
      }
      do {
        guard try OneGateSteps.mount(of: folder) == mount else {
          close(folder)
          return .aMount
        }
        guard try identity(of: folder) == IdentityOfAFolder(its) else { throw another }
      } catch {
        close(folder)
        throw error
      }
      if rightsAreGivenBack { _ = fchmod(folder, 0o700) }
      return .folder(folder)
    #endif
  }

  private func identity(of descriptor: Int32) throws -> IdentityOfAFolder {
    var its = stat()
    guard unsafe fstat(descriptor, &its) == 0 else {
      throw Refused("which folder it is cannot be told: \(systemsWords())")
    }
    return IdentityOfAFolder(its)
  }

  /// Whether another file or folder is mounted under that name; false where that cannot be told, as what kept it from being
  /// removed is told then.
  private func isAMount(_ name: [CChar], in parent: Int32) -> Bool {
    #if os(Linux)
      let place = unsafe openat(parent, name, openedForItsPlaceAlone | O_NOFOLLOW | O_CLOEXEC)
      guard place >= 0 else { return false }
      defer { close(place) }
      guard let its = try? OneGateSteps.mount(of: place) else { return false }
      return its != mount
    #else
      var its = stat()
      return unsafe fstatat(parent, name, &its, AT_SYMLINK_NOFOLLOW) == 0
        && UInt64(bitPattern: Int64(its.st_dev)) != mount
    #endif
  }
}
