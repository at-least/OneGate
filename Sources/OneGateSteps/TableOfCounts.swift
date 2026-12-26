// The counts a step's pass is of, and the hash of the sources they speak for. This file and Version.swift are left out of
// that hash, and hold nothing else.
//
// A change of any other file of this target, of what Package.swift says of how it is built, or of the version of a package
// it is built of is refused by the test `aChangeOfWhatRunsAStepIsCountedOrSaidToBeNone`, which names the commands that show
// it, until one of two things is done here:
// - Where a step that passed before could fail now, or is run otherwise, its count is raised by one, with what is stricter
//   now in place of the words that stand there, and the digits of those words' SHA-256 that their test prints:
//   `everyStep` for what each step goes through, whatever it runs (its environment, its simulator, the program it is
//   `"under"`, how a program is started, bounded and ended, how its entry is read, the form of the records), and a kind's
//   own for what is done of that kind (its words, and how what it printed or wrote is judged), or each one's where several
//   share it, as Detekt's. Then the hash is written anew too, with its sentence. Every pass of those steps is void with it,
//   and of each that rests on one of them (`kinds(of:)` in DescribedParts.swift).
// - Where no step that passed before could fail now and none is run otherwise, as for a refusal's words, the hash alone is
//   written anew, with the sentence that says so of the change (`whyNoOtherCountIsRaised`).
//
// What of a step's surroundings is not in this target, so that no test asks for a count when it changes: how the container
// of a whole run gets its files, its user, its devices and its place among the machine's cgroups, and which units a booted
// one leaves out (`Inside`, `started`, `standingOfAContainer` and `unitsOfAMachine` in Sources/OneGate/Container.swift),
// and the packages of a package-lock.json that the standard installs before the first step (`npmInstall` in
// PinnedTool.swift and `installPackagesOfTheLocks` in TypeScript.swift there). Whoever changes one of them so that a step
// that passed before could fail, or runs otherwise, raises `everyStep`, as a step of any kind may see it.
//
// A count left as it was by mistake is met by the next `one-gate test --all` that runs, whose own pass is of one version
// alone. A new version starts none: one-gate due leaves a commit of main that has a run's end noted, one of a machine of
// one's own or of GitHub's, whatever version ran it, so the next comes once main moves or somebody starts it.

package let countsOfSteps = CountsOfSteps(
  everyStep: StepCount(
    3,
    "its program is given none of git's variables by which git would answer of something else than the repository as it is "
      + "(gitVariablesThatChangeItsAnswers), where whoever starts the run has one, as a shell that names another program "
      + "for its differences",
    sha256: "9bdeae41"),
  ofItsKind: {
    switch $0 {
    case .run:
      StepCount(
        2,
        "an xcodebuild of its words that is given SWIFT_WARNINGS_AS_WARNINGS_GROUPS, by which a group of warnings is kept "
          + "from being errors, is refused as it starts",
        sha256: "cbe0b12c")
    case .swiftTest:
      StepCount(
        2,
        "its run writes Swift Testing's event stream too, by --event-stream-output-path and --event-stream-version 6.3, into the run's "
          + "temporary folder, so one whose \"under\" lets it write nothing there fails, and one of a Swift before 6.3",
        sha256: "402bd92d")
    case .xcodebuildTest:
      StepCount(
        4,
        "a run is refused where the system does not tell the date of a crash report that stands in macOS's folder of them, by "
          + "which it is known whether the report came meanwhile, or whether that folder stands there",
        sha256: "cebbbee3")
    case .gradleTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .nodeTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .detekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .gradleDetekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .refuseLines: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    }
  })

/// The SHA-256 of what `countsOfSteps` speaks for, as the test that holds it prints it.
package let hashOfWhatRunsAStep = "b9fb3399fd2e3c4ca0d0a27e9490cd0ac3fbed8ecce727ba89bdeab242fe071f"

/// What changed since the hash before this one, and why no step, or none of another count than those raised with it, could
/// fail by it that passed before, nor runs otherwise; first the first 8 digits of the hash it speaks of, by which a new hash
/// is refused that nobody wrote a sentence for.
package let whyNoOtherCountIsRaised =
  "b9fb3399: a TemporaryItems that macOS guards in the temporary folder of a run is told of once, as the run ends or by the "
  + "next, and no more by each later run; the line fails nothing, and no step is started, given, bounded or judged otherwise; "
  + "the warnings of an \"xcodebuild-test\"'s tests are read from its run's record and told, where the line said that it reads none: "
  + "the record is asked again for the tests that recorded several, an answer that does not come is said alone, and no step is judged by a warning; "
  + "a line of Swift Testing's is known by its mark of SF Symbols too, and behind the space of no width that xcodebuild sets before some: "
  + "a refusal shows why a test failed there, and the last line of a run is made whole where it was cut, so a run is passed that was refused, and none is refused that passed; "
  + "the comment on the reports of a crash names the test that holds the case of a process that crashes as it exits, and no code changed; "
  + "a text that is searched for keys piece by piece ends where more of its lines are left out than may stand in a private key "
  + "before its body, which only the look at what a push would publish does: a text that is held whole, as what a step "
  + "printed is, is read as before; "
  + "OpenedFolder and OpenedFile are added, by which no step is run, and eachPiece of a file reads by a function that takes "
  + "its descriptor, with the same bytes and the same refusals; "
  + "attemptWithErrorsApart gives a program's end to a closure too, which only a reviewer's run passes, and takes a file for "
  + "a program's standard input, which only the look at the reviewers' notes gives, and is /dev/null else as it was; "
  + "a link that git lists and that leads nowhere is a file of no text to a \"refuse-lines\", where the run ended by it before: "
  + "one that an \"except\" names passes now, and none is refused that passed; "
  + "a failure that the record of an \"xcodebuild-test\" holds more often than xcodebuild printed it is told of each test "
  + "that failed by it, in the refusal of a run that is refused already; "
  + "the function that reads a path from a folder on (fromTheRoot) stands outside the reader of the description, for the "
  + "rules on schemes too, and answers as before; "
  + "two comments on the keys in a text no longer name an alert and Telegram, and no code changed; "
  + "the path of a package's folder and a target's in it is put together by pathAsGitListsIt, which the rules on test support "
  + "call too, and a step's sources are the same files as before; "
  + "a \"swift-test\"'s refusal tells the words of an issue that swift test did not print, by the event stream its count is "
  + "raised for, or the test that has none: a run is refused by it that is refused already; "
  + "what an \"xcodebuild-test\"'s refusal tells so is found by the same function, with the same answers; "
  + "the container of a whole run has a core limit of 0, soft and hard: nothing here reads a core, the machine's own shells have that "
  + "limit, and a program that crashes ends by the same signal, so no step of these kinds that passed fails by it"
