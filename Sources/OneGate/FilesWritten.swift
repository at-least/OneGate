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

  init(_ text: String) { self.init(Data(text.utf8)) }
}

/// Refuses to write over `file` of `repository` where an editor or another agent saved it, or took it away, while `tool`
/// laid out what was read of it: `isWhatWasRead` is given what it holds now, right before it would be written. One that
/// can no longer be read was changed too, so this ends no other file's layout, as `NotRead` would.
/// `rest` ends the refusal with what else is not done.
func refuseOneSavedMeanwhile(
  _ file: String, in repository: String, while tool: String, rest: String = "",
  _ isWhatWasRead: (Data) -> Bool
) throws {
  if let now = FileManager.default.contents(atPath: "\(repository)/\(file)"), isWhatWasRead(now) {
    return
  }
  throw Refused(
    "\(file) was changed or taken away while \(tool) ran, and is left so: run one-gate format again\(rest)"
  )
}

/// Writes `bytes` as what `file` of `repository` holds, whole or not at all: a new file of the same mode takes its place
/// in one go, so neither a kill nor a full disk leaves it empty or cut short where no commit holds what it held. A link
/// stays one, and the file it names is replaced. `rest` ends the refusal with what else is not done.
func writeWhole(_ bytes: Data, as file: String, in repository: String, rest: String = "") throws {
  // by a link's own name the new file would take the link's place
  let place = URL(fileURLWithPath: "\(repository)/\(file)").resolvingSymlinksInPath()
  do { try bytes.write(to: place, options: .atomic) } catch {
    throw Refused(
      "\(file) cannot be written: \(systemsWords(of: error)): mend that (a new file is put in its place, so this user has "
        + "to be allowed to write in its folder) and run one-gate format again\(rest)")
  }
}
