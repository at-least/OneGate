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
