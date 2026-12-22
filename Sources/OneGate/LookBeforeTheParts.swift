import Foundation

/// What a whole gate looks at before its first part begins, by the words a note of a gate refused there says it with:
/// OneGate's own, as the refusal's may name what the readers of a public repository are not to be told.
enum LookBeforeTheParts: String, CaseIterable {
  case description = "the description, onegate.json"
  case workflow = "the look at GitHub's workflow"
  case standard = "the standard"
  case privateNames = "the look for private repositories' names"
  case planReviews = "the look for the plans' reviews"
  case trailers = "the look at the commits' trailers"
  /// Docker's answer, the build of the image and what the Dockerfile asks of the machine.
  case image = "the container's image"
  /// Of the Swift packages this machine reads with a key, for a container that has none.
  case packages = "the fetch of the packages read with a key"

  /// The variable that names the file a gate says its look in, for the program that started it: a refusal leaves its
  /// look there. A gate in a container is given one for the gate outside, and no program of a step has it.
  static let variable = "ONEGATE_LOOK"

  /// Says in the file this gate was given which look is under way, nil once it is over; with no such file it does
  /// nothing.
  static func isUnderWay(_ look: Self?) throws {
    guard let file = environmentOfTheGate[variable] else { return }
    try write(look, to: file)
  }

  static func write(_ look: Self?, to file: String) throws {
    try Data((look?.rawValue ?? "").utf8).write(to: URL(fileURLWithPath: file), options: .atomic)
  }

  /// The look a gate that has ended was refused at; nil where it came to its parts or to none of these, and where it
  /// ended before it wrote the file.
  static func left(in file: String) throws -> Self? {
    guard FileManager.default.fileExists(atPath: file) else { return nil }
    let said = try String(contentsOfFile: file, encoding: .utf8)
    if said.isEmpty { return nil }
    guard let look = Self(rawValue: said) else {
      throw Refused("\(file) names no look of OneGate \(oneGateVersion): \(said)")
    }
    return look
  }
}

/// Runs a look, which stays the one under way where it refuses.
func looking<Made>(at look: LookBeforeTheParts, _ work: () throws -> Made) throws -> Made {
  try LookBeforeTheParts.isUnderWay(look)
  let made = try work()
  try LookBeforeTheParts.isUnderWay(nil)
  return made
}
