/// What a whole gate looks at before its first part begins, by the words a note of a gate refused there says it with:
/// OneGate's own, as the refusal's may name what the readers of a public repository are not to be told.
enum LookBeforeTheParts: String, CaseIterable, Codable {
  case description = "the description, one-gate.json"
  case workflow = "the look at GitHub's workflow"
  case standard = "the standard"
  case keysAndPrivateNames = "the look for keys and private repositories' names"
  case planReviews = "the look for the plans' reviews"
  case trailers = "the look at the commits' trailers"
  /// Whether the commit has the file, which no machine and no network has a part in.
  case containerFile = "the look for one-gate.Dockerfile"
  /// Docker's answer, the build of the image and what the Dockerfile asks of the machine.
  case image = "the container's image"
  /// Of the Swift packages this machine reads with a key, for a container that has none.
  case packages = "the fetch of the packages read with a key"

  /// Whether a run stopped there is taken for stopped by the machine or the network, and so decides nothing of the commit
  /// (`isOfTheCommit`). They may stop the look at the standard too, which downloads its pinned tools and jars and has npm
  /// install a project's packages, as they may a step: a download that fails there at both tries is taken for the
  /// commit's failure all the same, as nothing tells it from a file of the commit's that is refused.
  var mayStopForTheMachine: Bool {
    switch self {
    case .image, .packages: true
    case .description, .workflow, .standard, .keysAndPrivateNames, .planReviews, .trailers,
      .containerFile:
      false
    }
  }
}
