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
    case .swiftTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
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
package let hashOfWhatRunsAStep = "25cb3f8672aeaed0cf839e28361c19fb3d3c8f9a262e9d041dcb59df1288b627"

/// What changed since the hash before this one, and why no step, or none of another count than those raised with it, could
/// fail by it that passed before, nor runs otherwise; first the first 8 digits of the hash it speaks of, by which a new hash
/// is refused that nobody wrote a sentence for.
package let whyNoOtherCountIsRaised =
  "25cb3f86: more of git's variables are left out of what each step is given and of what each git of OneGate's own is "
  + "started with, for which the count of every step is raised, and a repository of OneGate's own is made with no template; "
  + "no kind's words and nothing of how what it printed is judged changed, so no kind's own count is raised beside it; "
  + "a file that a \"refuse-lines\" reads is taken for one that is gone only where the system says that nothing stands at its path: one in a folder that may not be entered, which it took for gone too, ended the run before it as the files are listed, so no step that passed meets it; "
  + "an entry of another kind than \"run\" is told of no \"prints-its-fix\" that it could take, and one that has it is told to delete it and to say its \"fix\" at once: the same descriptions are refused, in other words; "
  + "what a \"swift-test\" that hung printed is told whole, before the stacks it was asked for and after them, where all from the first line like their beginning on was taken for them: it is asked, ended and refused as before; "
  + "what the system says of an error is read in one place, on macOS into words of the call that asks for them, where two threads shared one place: the same words, and never those of another error; of several files that cannot be read the first in their order is told, where the one read last was: the run is refused as before; "
  + "a \"swift-test\" that hung is asked for its stacks once, as before, and is given until each of its test processes has printed them, where it was ended once the first had; a signal ends that wait, and a frame is of the repository where its path begins with the repository's: no run that passed hung, so what is refused is as before; "
  + "a result in macOS's log ends a question on the screen where the same tccd asked it, by which only what is said of a simctl that hangs is told: no step is judged by it; "
  + "the hold of a run's own simulator goes at its end where simctl answered each time it was asked for one, or was never asked, and one that a killed run left stays as before: a hold that stayed made later runs look for a simulator that never was, and refused none; "
  + "each git of OneGate's own, and no program of a step, is started with GIT_GRAFT_FILE, by which it reads none of the clone's info/grafts; what a program prints is read as it comes, and a question asked of one, with variables of its own where a caller gives them, which nothing that runs a step does; "
  + "the copy of git's index that the tree of the files is written by is made by a function of its own, runs no hook of the user's and leaves nothing in the repository's git folder, and that tree holds what stands on the disk outside a sparse checkout's cone too: each step is run as it was; "
  + "the warnings that a step's tests recorded are told beside its count of tests, read from what it printed as its skipped tests are, and an \"xcodebuild-test\" says that it reads none: "
  + "none fails a step; the last line of a run that counts warnings is made whole where it was cut, as that of one with issues was, so a run is passed that was refused, and none is refused that passed; "
  + "and the description of an issue ends at a warning's line, by which a refusal's words alone change"
