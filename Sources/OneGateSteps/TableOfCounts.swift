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
// alone. A new version starts none: the schedule leaves a commit of main that a run has ended for, on the machine or on
// GitHub, whatever version ran it, so the next comes once main moves or somebody starts it.

package let countsOfSteps = CountsOfSteps(
  everyStep: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f"),
  ofItsKind: {
    switch $0 {
    case .run: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .swiftTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .xcodebuildTest:
      StepCount(
        2,
        "a run is refused where a test failed in one of its runs and was skipped, or failed as it is expected to, in "
          + "another; and one whose tests all passed, where macOS dated an old report of a crash of the tests' program "
          + "anew since it began, a report of a crash since then names a library or a tool that the build left, or there is "
          + "one and a test bundle has no UUID for each processor or what Xcode copied into the build is not known",
        sha256: "45e3a2fe"
      )
    case .gradleTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .nodeTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .detekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .gradleDetekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .refuseLines: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    }
  })

/// The SHA-256 of what `countsOfSteps` speaks for, as the test that holds it prints it.
package let hashOfWhatRunsAStep = "88e5acdf672aaa7dc22a34cbfd4818a5a0c68b3934a18e30842d15d9a2f10c88"

/// What changed since the hash before this one, and why no step, or none of another count than those raised with it, could
/// fail by it that passed before, nor runs otherwise; first the first 8 digits of the hash it speaks of, by which a new hash
/// is refused that nobody wrote a sentence for.
package let whyNoOtherCountIsRaised =
  "88e5acdf: whose crash failed the tests of a step of \"xcodebuild-test\" is told beside the refusal, "
  + "by one reading of what Xcode holds, which is read only where macOS wrote or dated a report since the "
  + "tests began, and with the libraries of a simulator left out, and which run is refused is as the "
  + "raised count says; a check has reads and passes of its own beside the steps, a part that every check "
  + "and step of has passed is left out whole, the refuse-lines that stand together run at once, on "
  + "threads of their own, on the files listed after the check before them, the list of a package's tests "
  + "is kept by all that a step reads, and what they read is asked in a build folder of the call's own; "
  + "an entry that runs on a build which a step it does not need, one after it or another part makes, and "
  + "may not have made of these files, by the words of each, those of what it runs under and of what it "
  + "is given, and the folder that a line or env goes to, within a substitution and for what it is handed "
  + "too, a program with no name told being of any build there, is refused as the description is read, "
  + "one of a run of all too; the paths that no reviewer is asked about are read with the description, "
  + "which refuses a mistake in them before a step runs, and no step is given them; OneGate's own work "
  + "starts no more programs at once than there are processors, and the folder the gate is in is asked in "
  + "Environment.swift alone; the wait for a lock that a review holds names a thread or a program, and no "
  + "step takes one; a step that runs is started, ended and judged as before, for the same "
  + "reads, words, counts and tools"
