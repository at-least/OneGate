import Foundation

/// Where a gate that did not pass stopped, as it says it itself, in a file the program that started it named: all a gate
/// prints holds lines of its steps' programs and of the files it refuses too, and one of those may read like its own.
enum WhereAGateStopped: Codable, Equatable {
  /// At a look before its first part, which is under way or refused the files.
  case look(LookBeforeTheParts)
  /// At the checks and the steps it names, each as its last line has them: `failed at src/unit`, `stopped at src/build`.
  case parts([String])
  /// After its last part, with no check and no step that failed, for what its steps did.
  case afterItsLastPart(StopAfterTheParts)
  /// At none of these: it passed, or ended by an error of its own.
  case nowhereItNames

  /// The variable that names the file. A gate in a container is given one for the gate outside, and no program of a step
  /// has it.
  static let variable = "ONE_GATE_STOPPED"

  /// Writes it for the program that started this gate, where that named a file, and else nothing.
  func writeForTheStarter() throws {
    guard let file = environmentOfTheGate[Self.variable] else { return }
    try write(to: file)
  }

  /// In a folder made where it is not there, as a step of a container's may have deleted it with the home folder's rest.
  func write(to file: String) throws {
    try FileManager.default.createDirectory(
      atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try JSONEncoder().encode(self).write(to: URL(fileURLWithPath: file), options: .atomic)
  }

  /// What a gate that has ended wrote; one that ended before it wrote anything stopped nowhere it names.
  static func read(from file: String) throws -> Self {
    guard FileManager.default.fileExists(atPath: file) else { return .nowhereItNames }
    let data = try Data(contentsOf: URL(fileURLWithPath: file))
    do {
      return try JSONDecoder().decode(Self.self, from: data)
    } catch {
      throw Refused(
        "\(file) does not say where a gate of OneGate \(oneGateVersion) stopped: "
          + String(decoding: data, as: UTF8.self))
    }
  }

  /// `failed at src/unit`; nil where it names no check and no step.
  var steps: String? {
    guard case .parts(let ends) = self else { return nil }
    return ends.joined(separator: "; ")
  }
}

/// What the steps did that a gate says no pass for once its last part has ended, though each of them passed: a fault of the
/// commit's, met at every run. By the words a note of the commit says it with: OneGate's own, with no path, as the
/// readers of a public repository are not to be told what a machine's folders are named.
enum StopAfterTheParts: String, CaseIterable, Codable {
  /// The pass is then recorded for no tree, and the run ends with 0 all the same: in a container it is no pass, as the
  /// gate outside finds none recorded, and elsewhere none is noted.
  case filesChanged = "files of the checkout changed while the steps ran"
  case shippedFilesChanged = "a file a step ships was written or deleted after its part had ended"
  case folderLeft = "a step left a folder that cannot be removed"

  /// How the gate ended, as its note and its last line say it.
  var said: String { "stopped at the end, after its last part, as \(rawValue)" }
}

/// Runs what a gate does for itself once its parts have ended with `status`: an error there is its own, though the parts
/// passed with files changed as they ran (`StopAfterTheParts.filesChanged`), which a run that ended with 0 has written.
func afterTheParts<Made>(endedWith status: Int32, _ work: () throws -> Made) throws -> Made {
  do {
    return try work()
  } catch {
    if status == 0 { try WhereAGateStopped.nowhereItNames.writeForTheStarter() }
    throw error
  }
}

/// Runs a look, which stays where the gate stopped where it refuses.
func looking<Made>(at look: LookBeforeTheParts, _ work: () throws -> Made) throws -> Made {
  try WhereAGateStopped.look(look).writeForTheStarter()
  let made = try work()
  try WhereAGateStopped.nowhereItNames.writeForTheStarter()
  return made
}
