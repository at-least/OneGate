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
        "the list of a package's tests, by which a test that no entry runs is refused, stands for each "
          + "\"swift-test\" of the package, where the pass of one build system's list outlasted the entry by another "
          + "that was taken out of one-gate.json",
        sha256: "2f61cdb4")
    case .xcodebuildTest:
      StepCount(
        7,
        "a folder of the run's record tells the numbers of the processes of the bundle alone whose name stands before a "
          + "hyphen and the run's UUID, where one of a bundle that has no result counted for another whose name begins its own, "
          + "and a run passed with the numbers of that one missing",
        sha256: "a146f925")
    case .gradleTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .nodeTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .detekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .gradleDetekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .refuseLines: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    }
  })

/// The SHA-256 of what `countsOfSteps` speaks for, as the test that holds it prints it.
package let hashOfWhatRunsAStep = "28ed992459576dda4d554ce1af939aecaae6e2f9f7ff1d97e6a5fd20a8bb78bc"

/// What changed since the hash before this one, and why no step, or none of another count than those raised with it, could
/// fail by it that passed before, nor runs otherwise; first the first 8 digits of the hash it speaks of, by which a new hash
/// is refused that nobody wrote a sentence for.
package let whyNoOtherCountIsRaised =
  "28ed9924: a failure of a step counts whatever system, Swift and tools it came with, so a step runs again "
  + "that a pass of before had skipped: how one is run and judged is as before; a later pass that came with "
  + "the system, the Swift and the tools of a failure ends it, so a step goes then by its passes as one that "
  + "never failed does: it may be skipped, and no pass serves it that did not before; "
  + "the entries that the pass of a list of tests is kept for are those of its package, for which the count "
  + "of \"swift-test\" is raised, and no other kind lists tests; the end of a text that is not read whole has "
  + "its keys masked before what may be the rest of one is left out, by a function that what is told of a "
  + "whole run's log calls alone: what a step printed is masked as before; an old report dated anew is "
  + "accounted for by a crash shortly before its date alone, for which the count of \"xcodebuild-test\" is "
  + "raised, and no other kind asks for reports; a folder of the numbers of the tests' processes belongs to "
  + "the bundle alone that its name holds before the run's UUID, for which that count is raised twice more; "
  + "a build in a folder named swift, to which env -C "
  + "goes in a shell's line, is seen as one-gate.json is read: a description is refused by it before any step "
  + "begins, and no step is run or judged otherwise"
