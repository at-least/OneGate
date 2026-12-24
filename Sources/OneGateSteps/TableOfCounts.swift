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
        3,
        "a run whose tests all passed is refused where macOS's log tells of a crash of a process that ran them, or may have, "
          + "of which macOS saved no report; and where macOS dated an old report of a crash of the tests' program anew "
          + "since it began, however few reports of that name stand there, as macOS counts those deleted too, but where the "
          + "log tells of that crash itself",
        sha256: "88cf473b"
      )
    case .gradleTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .nodeTest: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .detekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .gradleDetekt: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    case .refuseLines: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f")
    }
  })

/// The SHA-256 of what `countsOfSteps` speaks for, as the test that holds it prints it.
package let hashOfWhatRunsAStep = "084c66c0e665737868b785b4866dc9947e7db1a1b5c6ebf147d6870dcc859b3e"

/// What changed since the hash before this one, and why no step, or none of another count than those raised with it, could
/// fail by it that passed before, nor runs otherwise; first the first 8 digits of the hash it speaks of, by which a new hash
/// is refused that nobody wrote a sentence for.
package let whyNoOtherCountIsRaised =
  "084c66c0: which run of \"xcodebuild-test\" is refused for a crash that macOS's log tells of, or for an old report dated "
  + "anew, is as its raised count says; beside it no such run waits for a report of macOS's before its tests, as one that "
  + "comes late tells of its crash's time, and the reader of a program's lines takes a bound of their length, which the "
  + "reader of that log alone gives: no step of another kind asks macOS for its reports or its log"
