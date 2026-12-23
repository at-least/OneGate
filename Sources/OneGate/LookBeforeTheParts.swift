/// What a whole gate looks at before its first part begins, by the words a note of a gate refused there says it with:
/// OneGate's own, as the refusal's may name what the readers of a public repository are not to be told.
enum LookBeforeTheParts: String, CaseIterable, Codable {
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

  /// Whether what refuses there may be the machine's or the network's, whatever the commit holds: a run stopped there
  /// decides nothing of the commit (`isOfTheCommit`).
  var mayStopForTheMachine: Bool {
    switch self {
    case .image, .packages: true
    case .description, .workflow, .standard, .privateNames, .planReviews, .trailers: false
    }
  }
}
