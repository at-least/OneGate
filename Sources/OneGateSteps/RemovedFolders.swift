import Foundation

/// What a folder's name has after it in the name of an empty folder beside it, by which it stays: it was told of as one
/// that holds something to read, or that is to be deleted by hand.
private let markOfWhatStays = ".one-gate-keeps"

/// Has `folder` stay where the run's folder that it is in, or one around that, is removed, at the run's end and by a
/// later run (`removeFolder`): for one that a line tells its reader to look into. It goes with that folder once it is deleted
/// itself. An empty folder is its mark, as that can be made with no file left to open. Answers what that line says at its
/// end where the mark cannot be made, else nothing.
func keep(_ folder: String) -> String {
  if unsafe mkdir("\(folder)\(markOfWhatStays)", 0o700) == 0 || errno == EEXIST { return "" }
  return
    "; it goes as the run ends, as it cannot be marked as one that stays: \(wordsOfTheSystem())"
}

/// Which folder one is, whatever its name: no other on the machine has both while it is there.
struct IdentityOfAFolder: Equatable, Sendable, CustomStringConvertible {
  private let device: UInt64
  private let inode: UInt64

  init(_ its: stat) {
    device = UInt64(truncatingIfNeeded: its.st_dev)
    inode = UInt64(its.st_ino)
  }

  /// Read back from its `description`, with a line's end; nil where that is not whole.
  init?(_ text: String) {
    let numbers = text.split(whereSeparator: \.isWhitespace).map { UInt64($0) }
    guard text.last?.isNewline == true, numbers.count == 2, let device = numbers[0],
      let inode = numbers[1]
    else { return nil }
    self.device = device
    self.inode = inode
  }

  var description: String { "\(device) \(inode)" }
}

/// Removes `folder` with all it holds, and refuses, naming the first of them, where anything of it is left. One that is
/// gone is removed. `leavingWhatIsKept` is for the folder of a run: what `keep` marked stays, with the folders around it,
/// and is no refusal. A folder of one call or one part goes with what is marked in it, as whoever made it read what was told.
///
/// What goes is the folder's own alone: each name is removed out of the folder that holds it, which is held open, so no
/// link is followed, the one a program puts in a folder's place meanwhile neither; and a mount in it is left with all it
/// holds, one of a folder of the same disk too. `givingRightsBack` is for a folder in which a program may have taken this
/// user's own right to a folder away, as Go's modules are and as a reviewer may: of a folder of its own, no mount and no
/// link, it gives that back.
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
    throw Refused("\(holding), which holds it, cannot be opened: \(wordsOfTheSystem())")
  }
  defer { close(parent) }
  var removal = Removal(
    givesRightsBack: givingRightsBack, leavesWhatIsKept: leavingWhatIsKept,
    mount: try mount(of: parent), beforeTheFirst: beforeTheFirst)
  let name = Array(URL(fileURLWithPath: folder).lastPathComponent.utf8CString)
  let isGone = removal.remove(name, only: identity, in: parent, at: folder)
  if isGone || removal.countOfLeft == 0 { return isGone }
  let more = removal.countOfLeft - removal.left.count
  throw Refused(removal.left.joined(separator: "; ") + (more > 0 ? "; and \(more) more" : ""))
}

private func wordsOfTheSystem() -> String { unsafe String(cString: strerror(errno)) }

/// Tells the mount that what the descriptor is of stands in from every other: by its number on Linux, as a folder bound
/// into another (`mount --bind`) is of the same device, and by the device on macOS, which binds none.
private func mount(of descriptor: Int32) throws -> UInt64 {
  #if os(Linux)
    let file = "/proc/self/fdinfo/\(descriptor)"
    let information = unsafe open(file, O_RDONLY | O_CLOEXEC)
    guard information >= 0 else {
      throw Refused("\(file), which tells its mount, cannot be opened: \(wordsOfTheSystem())")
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
      throw Refused("the device it is on cannot be told: \(wordsOfTheSystem())")
    }
    return UInt64(bitPattern: Int64(its.st_dev))
  #endif
}

/// Gives `look` each name in the folder that the descriptor is of, as the system has it, with the NUL at its end, until it
/// answers false. A name need be no UTF-8.
func eachName(inFolderOf descriptor: Int32, _ look: (_ name: [CChar]) -> Bool) throws {
  // a description of its own, which begins at the first name
  let own = unsafe openat(descriptor, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
  guard own >= 0 else { throw Refused("it cannot be opened: \(wordsOfTheSystem())") }
  guard let listing = unsafe fdopendir(own) else {
    let why = wordsOfTheSystem()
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
      if errno != 0 { throw Refused("it cannot be listed to its end: \(wordsOfTheSystem())") }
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

private struct Removal {
  /// How many of what is left are named, and how many names of a folder are in memory at once.
  static let named = 10
  static let atOnce = 1000

  let givesRightsBack: Bool
  let leavesWhatIsKept: Bool
  let mount: UInt64
  let beforeTheFirst: () -> Void
  private var hasBegun = false
  private(set) var left: [String] = []
  private(set) var countOfLeft = 0

  init(
    givesRightsBack: Bool, leavesWhatIsKept: Bool, mount: UInt64,
    beforeTheFirst: @escaping () -> Void
  ) {
    self.givesRightsBack = givesRightsBack
    self.leavesWhatIsKept = leavesWhatIsKept
    self.mount = mount
    self.beforeTheFirst = beforeTheFirst
  }

  /// Whether the name is gone after it. Its owner is named where that is another user, as a program that ran as root in a
  /// container leaves files: they are that user's to remove, or root's.
  private mutating func unlink(
    _ name: [CChar], _ its: stat, in parent: Int32, at path: String, flags: Int32
  ) -> Bool {
    if !hasBegun {
      hasBegun = true
      beforeTheFirst()
    }
    if unsafe unlinkat(parent, name, flags) == 0 || errno == ENOENT { return true }
    let isDenied = errno == EACCES || errno == EPERM
    let why = wordsOfTheSystem()
    return leave(
      path,
      isDenied && its.st_uid != geteuid()
        ? "\(why), as it is the user's of number \(its.st_uid): sudo rm -rf \(quotedForTheShell(path)), where nothing is mounted in it"
        : why)
  }

  private mutating func leave(_ path: String, _ why: String) -> Bool {
    countOfLeft += 1
    if left.count < Self.named { left.append("\(path): \(why)") }
    return false
  }

  /// Whether `name`, in the folder that `parent` is of, is gone after it. What stays by its mark is none that is left.
  mutating func remove(
    _ name: [CChar], only identity: IdentityOfAFolder? = nil, in parent: Int32, at path: String
  ) -> Bool {
    var its = stat()
    guard unsafe fstatat(parent, name, &its, AT_SYMLINK_NOFOLLOW) == 0 else {
      return errno == ENOENT ? true : leave(path, wordsOfTheSystem())
    }
    if let identity, identity != IdentityOfAFolder(its) { return true }
    guard its.st_mode & S_IFMT == S_IFDIR else {
      return unlink(name, its, in: parent, at: path, flags: 0)
    }
    if leavesWhatIsKept, isMarked(name, in: parent) { return false }
    do {
      guard try isOfThisMount(name, its, in: parent) else {
        return leave(path, "a mount, of which nothing is removed: umount it")
      }
    } catch { return leave(path, "\(error)") }
    let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
    var folder = unsafe openat(parent, name, flags)
    if folder < 0, errno == EACCES, givesRightsBack,
      unsafe fchmodat(parent, name, 0o700, AT_SYMLINK_NOFOLLOW) == 0
    {
      folder = unsafe openat(parent, name, flags)
    }
    guard folder >= 0 else {
      return errno == ENOENT ? true : leave(path, wordsOfTheSystem())
    }
    defer { close(folder) }
    // where it may not, what cannot be removed out of it then says so
    if givesRightsBack, its.st_mode & 0o700 != 0o700 { _ = fchmod(folder, 0o700) }
    do {
      guard try removeAll(in: folder, at: path) else { return false }
    } catch { return leave(path, "\(error)") }
    return unlink(name, its, in: parent, at: path, flags: AT_REMOVEDIR)
  }

  /// Whether nothing is left in the folder. Its names are read some at a time, as nothing bounds how many it holds.
  private mutating func removeAll(in folder: Int32, at path: String) throws -> Bool {
    var stay: Set<[CChar]> = []
    while true {
      var names: [[CChar]] = []
      try eachName(inFolderOf: folder) { name in
        if !stay.contains(name) { names.append(name) }
        return names.count < Self.atOnce
      }
      for name in names where !remove(name, in: folder, at: "\(path)/\(text(ofName: name))") {
        stay.insert(name)
      }
      // each more that cannot be removed would be read again for every other
      if names.count < Self.atOnce || stay.count >= Self.atOnce { return stay.isEmpty }
    }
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

  /// Told before anything of the folder is opened or its rights are changed.
  private func isOfThisMount(_ name: [CChar], _ its: stat, in parent: Int32) throws -> Bool {
    #if os(Linux)
      let place = unsafe openat(
        parent, name, openedForItsPlaceAlone | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      guard place >= 0 else {
        throw Refused("its mount cannot be told: \(wordsOfTheSystem())")
      }
      defer { close(place) }
      return try OneGateSteps.mount(of: place) == mount
    #else
      return UInt64(bitPattern: Int64(its.st_dev)) == mount
    #endif
  }
}
