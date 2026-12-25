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
  everyStep: StepCount(
    2,
    "its program may start no one-gate test of the checkout it runs in, which the run holds to its end; its temporary "
      + "folder is the run's own, a folder of its own name in the machine's, empty as the run starts and gone with it, so "
      + "nothing is there that an earlier run or another program left; and a step that removes that folder fails",
    sha256: "dfd0e53c"),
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
package let hashOfWhatRunsAStep = "bf56e57ad61f475c79dcf21ac12b3c16c9041bcbb0ceed1e835bea5e40394a88"

/// What changed since the hash before this one, and why no step, or none of another count than those raised with it, could
/// fail by it that passed before, nor runs otherwise; first the first 8 digits of the hash it speaks of, by which a new hash
/// is refused that nobody wrote a sentence for.
package let whyNoOtherCountIsRaised =
  "bf56e57a: a run holds its checkout, and has a temporary folder of its own, on macOS one of the same name in the "
  + "user's cache folder too, for both of which the count of every step is raised, and there a step that names TMPDIR"
  + " is started without the variable that names the run's folder to the system, as Gradle is, which so has the "
  + "folder it had before; beside the first, whoever waits for a lock is told who holds it, and is given it in the "
  + "order they began to wait, the wait is told apart from the step's work in its line and its times, as are the "
  + "build, the list and the tests of Xcode's and the look at macOS's reports of crashes before them, and the "
  + "variable by which the tries of an unattended run find their checkout held is taken from what a step's program is"
  + " given, as the others of OneGate's are; beside the second, a folder is removed by this process with no chmod and"
  + " only where it is the one that is meant, a part says which of its steps left many entries in the run's folder, "
  + "those of the Swift toolchain's own not counted, "
  + "and nested work leaves a signal's last line to the outermost: how a program of any one kind but "
  + "\"xcodebuild-test\" is started, bounded, ended and judged is as before; whose crash failed the tests of a step "
  + "of \"xcodebuild-test\" is told beside the refusal, by one reading of what Xcode holds, which is read only where "
  + "macOS wrote or dated a report since the tests began, and with the libraries of a simulator left out, and which "
  + "run is refused is as the raised count says, and the command that makes room for more reports is said to do so once "
  + "the Mac has been restarted; a check has reads and passes of its own beside the steps, a part "
  + "that every check and step of has passed is left out whole, the refuse-lines that stand together run at once, on "
  + "threads of their own, each of which has the run's folder, the time of its step and the place a signal names as "
  + "the thread that began it has them, but that a thread of a review names no place, and no step runs on one, on the "
  + "files listed after the check before them, the list of a package's "
  + "tests is kept by all that a step reads, and what they read is asked in a build folder of the call's own; an "
  + "entry that runs on a build which a step it does not need, one after it or another part makes, and may not have "
  + "made of these files, by the words of each, those of what it runs under and of what it is given, and the folder "
  + "that a line or env goes to, within a substitution and for what it is handed too, a program with no name told "
  + "being of any build there, is refused as the description is read, one of a run of all too; the paths that no "
  + "reviewer is asked about are read with the description, which refuses a mistake in them before a step runs, and no "
  + "step is given them; OneGate's own work "
  + "starts no more programs at once than there are processors, and the folder the gate is in and the "
  + "words it was started with are asked in Environment.swift alone; what a program printed is searched for the end of a line by the system's memchr, which "
  + "finds the same end, and a reader may name the most bytes of a line, which one-gate reads does of strace's log and "
  + "no step's work does: every line is given to who reads it as before; a step that runs is "
  + "started, ended and judged as before, for the same reads, words, counts and tools; "
  + "what a program printed may be read from its file's end too, and a line of it by its first bytes alone, which only what tells of a run's end does, and no step's work; "
  + "a record of a step that cannot be read stops its part as one whose tools cannot be asked does, where it was taken for none, which no step that runs meets, and the ends of the other steps are recorded all the same; "
  + "an error of a git that gave no answer holds how that git ended, which no step's work asks; "
  + "that a run gives way is a value handed to each lock it takes, in place of an atomic it was set in, and the other locks of the process say above them why they stay, so every lock is taken, held and given up as before; "
  + "whether a run records the passes of steps is said by each that makes their record, which no step's work asks; "
  + "the second try of a whole gate on Linux runs the steps that failed in a new container, where a step with reads that is not named is skipped, and it records no pass there nor here, so no pass that stood is of a step that runs otherwise, and each step that runs is started, bounded and judged as in the first try; "
  + "the folder of a swift build that failed in the first try is deleted before a second in the checkout: no step that passed could fail for it; "
  + "a file, and a text that is searched for keys, may be read piece by piece, which only the checks of the standard and the look at what a push would publish do: a text that is held whole, as what a step printed is, has the same keys masked in it as before; "
  + "the threads that the steps running at once are on are given the run's folder, the step's time and the place that a signal names for each work they take, where they were given them once for all their works, and each work has them as before; "
  + "what is found of the keys in a text that is read piece by piece may be taken as it is found, which only the look at what a push would publish does"
