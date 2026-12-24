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
    3,
    "its program may start no one-gate test of the checkout it runs in, which the run holds to its end; its temporary "
      + "folder is the run's own, a folder of its own name in the machine's, empty as the run starts and gone with it, so "
      + "nothing is there that an earlier run or another program left; and a step that removes that folder fails",
    sha256: "dfd0e53c"),
  ofItsKind: {
    switch $0 {
    case .run: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .swiftTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .xcodebuildTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .gradleTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .nodeTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .detekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .gradleDetekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .refuseLines: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    }
  })

/// The SHA-256 of what `countsOfSteps` speaks for, as the test that holds it prints it.
package let hashOfWhatRunsAStep = "1ff8ee179d58b6398a0c6b50ba057a924b877f599d7050040e44e70bba83ab30"

/// What changed since the hash before this one, and why no step, or none of another count than those raised with it, could
/// fail by it that passed before, nor runs otherwise; first the first 8 digits of the hash it speaks of, by which a new hash
/// is refused that nobody wrote a sentence for.
package let whyNoOtherCountIsRaised =
  "1ff8ee17: a run holds its checkout, and has a temporary folder of its own, on macOS one of the same name in the user's "
  + "cache folder too, for both of which the count of every step is raised, and there a step that names TMPDIR is started "
  + "without the variable that names the run's folder to the system, as Gradle is, which so has the folder it had before; beside the first, whoever waits for a lock is told who "
  + "holds it, and is given it in the order they began to wait, the wait is told apart from the step's work in its line and "
  + "its times, as are the build, the list and the tests of Xcode's, and the variable by which the tries of an unattended "
  + "run find their checkout held is taken from what a step's program is given, as the others of OneGate's are; beside the "
  + "second, a folder is removed by this process with no chmod and only where it is the one that is meant, a part says "
  + "which of its steps left many entries in the run's folder, and nested work leaves a signal's last line to the outermost: "
  + "how a program of any one kind is started, bounded, ended and judged is as before"
