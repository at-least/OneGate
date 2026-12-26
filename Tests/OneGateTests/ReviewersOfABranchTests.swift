import Testing

@testable import OneGate
@testable import OneGateSteps

/// A reviewer of so many commits in a range.
private func reviewer(_ name: String, holding commits: Int) -> Reviewer {
  Reviewer(
    name: name, model: "a-model", atOnce: 1, rangeCommits: commits, madeBy: .command(["give"]))
}

/// The first of the file that holds the range has it, then the others that do; where none does, or their quotas are spent,
/// the one with the highest most, as the range is cut for nobody.
@Test(arguments: [
  (1, ["small", "large", "larger", "small too"]), (30, ["large", "larger", "small", "small too"]),
  (60, ["larger", "large", "small", "small too"]),
  (900, ["larger", "large", "small", "small too"]),
])
func theReviewersOfABranchAreInTheOrderOfWhatTheyHold(commits: Int, order: [String]) {
  let reviewers = [
    reviewer("small", holding: 10), reviewer("large", holding: 50),
    reviewer("larger", holding: 80), reviewer("small too", holding: 10),
  ]
  #expect(inTheOrderOfABranch(reviewers, commits: commits).map(\.name) == order)
}

/// Of a command that is asked each minute for hours each line is said once, and again where another stood in its place.
@Test func aLineOfATryIsSaidOnceUntilAnotherStandsThere() {
  var tries = LinesOfTries()
  var said: [String] = []
  for reason in ["full (0s)", "full (1s)", "asleep (0s)", "full (0s)"] {
    for line in ["asked", reason] where tries.isNew(line) { said.append(line) }
    tries.beginAnother()
  }
  #expect(said == ["asked", "full (0s)", "asleep (0s)", "full (0s)"])
}
