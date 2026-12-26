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
  do {
    try files.createDirectory(atPath: folder, withIntermediateDirectories: true)
    for old in try files.contentsOfDirectory(atPath: folder) {
      let path = "\(folder)/\(old)"
      // another gate may have deleted it meanwhile
      guard let made = try? files.attributesOfItem(atPath: path)[.modificationDate] as? Date,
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
