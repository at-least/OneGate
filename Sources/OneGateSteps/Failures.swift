import Foundation

/// What a failed program's refusal says: where all it printed is kept, its lines that say why, and what was wanted of
/// it last, as that is what its reader acts on.
package func failure(_ output: String, why lines: String, said: String) -> String {
  [kept(output), lines, said].filter { !$0.isEmpty }.joined(separator: "\n")
}

/// In a container a folder of its run's own, mounted at the same path as on the machine: the file a line names is there
/// at once, and no other run's are seen.
let failuresFolder = failuresKept(ofContainer: environmentOfTheGate[insideVariable])

/// The folder under a user's home of what failed programs printed.
package let failuresFolderInHome = ".cache/one-gate/failures"

package func failuresKept(ofContainer name: String?) -> String {
  "\(NSHomeDirectory())/\(failuresFolderInHome)" + (name.map { "/\($0)" } ?? "")
}

private let failuresKeptDays = 14.0

/// Keeps all a program printed that failed, as its refusal shows a part and a run that passes afterwards shows none, or
/// whose tests recorded more warnings than are told, or the words of those that a result bundle holds, in a file of its own
/// that only its owner reads, and answers the line that names it, by the words `what`. One older than `failuresKeptDays`
/// goes as another comes.
func kept(
  _ output: String, as what: String = "all it printed", of checkout: String = folderOfTheGate,
  in folder: String = failuresFolder,
  now: Date = Date()
) -> String {
  if output.isEmpty { return "" }
  let name = (checkout as NSString).lastPathComponent
  let files = FileManager.default
  do { try files.createDirectory(atPath: folder, withIntermediateDirectories: true) } catch {
    return "\(what) is kept nowhere: \(folder) cannot be made: \(systemsWords(of: error))"
  }
  do throws(NotRead) {
    for old in try names(inFolder: folder) {
      let path = "\(folder)/\(old)"
      // another gate may have deleted it meanwhile; where the folder lets none of its files be looked at, it takes none either
      guard let made = try attributesIfThere(at: path)?[.modificationDate] as? Date,
        now.timeIntervalSince(made) > failuresKeptDays * 24 * 3600
      else { continue }
      try? files.removeItem(atPath: path)
    }
    let at = now.formatted(
      .verbatim(
        "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
        timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    let path = "\(folder)/\(name)-\(at)-\(UUID().uuidString.prefix(4)).txt"
    guard
      files.createFile(
        atPath: path, contents: Data(output.utf8), attributes: [.posixPermissions: 0o600])
    else { return "\(what) is kept nowhere: \(path) cannot be written" }
    return "\(what): \(path)"
  } catch {
    return "\(what) is kept nowhere: \(error)"
  }
}

/// Moves `bundle`, the record that a run which is refused wrote of itself, into `folder` as `name`, and answers what the
/// refusal says of it, in brackets: where it is, or why it is kept nowhere. Nothing is said where the run wrote none.
func keptRecord(_ bundle: String, as name: String, in folder: String) -> String {
  do {
    guard try attributesIfThere(at: bundle) != nil else { return "" }
  } catch {
    return " (the run's whole record is kept nowhere: \(error))"
  }
  let record = "\(folder)/\(name)"
  do {
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try FileManager.default.moveItem(atPath: bundle, toPath: record)
  } catch {
    return
      " (the run's whole record is kept nowhere, as it cannot be moved to \(record): \(systemsWords(of: error)))"
  }
  return " (the run's whole record: \(record))"
}
