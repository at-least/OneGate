import Foundation

/// What a file held when it was read, by a hash of its every byte (that of `Data` itself reads the first 80 alone). It
/// differs from run to run, so it is kept in no file.
struct HashOfBytes: Equatable {
  private let hash: Int

  init(_ bytes: Data) {
    var hasher = Hasher()
    unsafe bytes.withUnsafeBytes { unsafe hasher.combine(bytes: $0) }
    hash = hasher.finalize()
  }
}

/// Makes the file `path`, where none stands, of `bytes`: not by `Data.write(to:)`, which on Linux syncs each file to the
/// disk, a millisecond or more, whatever its options. No other user may open it. Where the disk is full it throws and
/// leaves what it made.
func makeFile(_ path: String, holding bytes: Data) throws {
  func refusal() -> POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
  let descriptor = unsafe open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
  guard descriptor >= 0 else { throw refusal() }
  do {
    try unsafe bytes.withUnsafeBytes { whole in
      var written = 0
      while written < whole.count {
        let rest = unsafe UnsafeRawBufferPointer(rebasing: whole[written...])
        let count = unsafe write(descriptor, rest.baseAddress, rest.count)
        if count < 0 && errno == EINTR { continue }
        guard count > 0 else { throw refusal() }
        written += count
      }
    }
  } catch {
    close(descriptor)
    throw error
  }
  // a file on a network's volume may be told of a full disk here first
  guard close(descriptor) == 0 else { throw refusal() }
}

/// How the name begins of each new file that `writeWhole` makes, before a UUID, until it takes the place of the one it is
/// made for: a run that is killed leaves one so named.
let beginningOfANewFile = ".one-gate-new-"

/// Refuses to write over `file` of `repository` where an editor or another agent saved it, or took it away, while `tool`
/// worked on what was read of it: `isWhatWasRead` is given what it holds now. The refusal ends no other file's layout, as
/// `NotRead` would. `rest` ends it with what else is not done.
func refuseOneSavedMeanwhile(
  _ file: String, in repository: String, while tool: String, rest: String = "",
  _ isWhatWasRead: (Data) throws -> Bool
) throws {
  let now: Data
  do { now = try bytes(ofFile: "\(repository)/\(file)") } catch {
    throw Refused(
      error.isGone
        ? "\(file) was taken away while \(tool) ran: run one-gate format again\(rest)"
        : "\(file) was not read again before it is written, as the system answered \(error.why): it is left as it was, so "
          + "mend that and run one-gate format again\(rest)")
  }
  if try !isWhatWasRead(now) {
    throw Refused(
      "\(file) was changed while \(tool) ran, and is left so: run one-gate format again\(rest)")
  }
}

/// Writes `bytes` as what `file` of `repository` holds, whole or not at all and over nothing but what was read of it: a
/// new file of the same mode is made beside it, whole, then `isWhatWasRead` looks at what the file holds now
/// (`refuseOneSavedMeanwhile`), and as the last act the new one takes its place in one go.
///
/// So neither a kill nor a full disk leaves it empty or cut short where no commit holds what it held. It guards against
/// no loss of power: nothing is synced to the disk, as git syncs no file that it writes in a working tree. A save in the
/// microseconds between the look and the rename is still lost, as no system call renames only over a file that holds
/// what it held, and so is what a program writes later into the old file, which it had open. Where the system refuses the
/// rename, as over a file that is a mount of its own, its words are the error, and nothing is written in place.
///
/// The new file is of the user who runs this, whoever owned the old one, and has none of its extended attributes;
/// another hard link to the old one keeps the old text. A symbolic link stays one, and the file it names is replaced, the
/// new one made in that one's folder. `rest` ends a refusal with what else is not done.
func writeWhole(
  _ bytes: Data, as file: String, in repository: String, while tool: String, rest: String = "",
  over isWhatWasRead: (Data) throws -> Bool
) throws {
  // by a link's own name the new file would take the link's place
  let place = URL(fileURLWithPath: "\(repository)/\(file)").resolvingSymlinksInPath().path
  // not on another volume, from which nothing is renamed to this one
  let new = "\(folderHolding(place))/\(beginningOfANewFile)\(UUID().uuidString)"
  let files = FileManager.default
  func cannot(_ why: String) -> Refused {
    Refused(
      "\(file) cannot be written: \(why): mend that (a new file is put in its place, so this user has to be allowed to "
        + "write in its folder) and run one-gate format again\(rest)")
  }
  do {
    do {
      try makeFile(new, holding: bytes)
      try files.setAttributes(
        files.attributesOfItem(atPath: place).filter { $0.key == .posixPermissions },
        ofItemAtPath: new)
    } catch {
      // a file that is gone, its folder with it, is told as that
      try refuseOneSavedMeanwhile(file, in: repository, while: tool, rest: rest, isWhatWasRead)
      throw cannot(systemsWords(of: error))
    }
    try refuseOneSavedMeanwhile(file, in: repository, while: tool, rest: rest, isWhatWasRead)
    if unsafe rename(new, place) != 0 { throw cannot(unsafe String(cString: strerror(errno))) }
  } catch {
    // one that was never made is not there to remove
    try? files.removeItem(atPath: new)
    throw error
  }
}
