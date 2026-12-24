// The counts a step's pass is of, and the hash of the sources they speak for. This file and Version.swift are left out of
// that hash, and hold nothing else.
//
// A change of any other file of this target, or of the version of a package it is built of, is refused by the test
// `aChangeOfWhatRunsAStepIsCountedOrSaidToBeNone` until one of two things is done here:
// - Where a step that passed before could fail now, or is run otherwise, its count is raised by one, with what is stricter
//   now in place of the words that stand there: `everyStep` for what each step goes through, whatever it runs (its
//   environment, its simulator, the program it is `"under"`, how a program is started, bounded and ended, how its entry
//   is read, the form of the records), and a kind's own for what is done of that kind (its words, and how what it printed
//   or wrote is judged), or each one's where several share it, as Detekt's. Then the hash is written anew too. Every pass
//   of those steps is void with it.
// - Where no step that passed before could fail now and none is run otherwise, as for a refusal's words, the hash alone is
//   written anew.
// A count left as it was by mistake is met by the next `one-gate test --all`, whose own pass is of one version alone.

package let countsOfSteps = CountsOfSteps(
  everyStep: StepCount(1, "nothing, as this is its first count"),
  ofItsKind: {
    switch $0 {
    case .run: StepCount(1, "nothing, as this is its first count")
    case .swiftTest: StepCount(1, "nothing, as this is its first count")
    case .xcodebuildTest:
      StepCount(
        2,
        "a run is refused where a test failed in one of its runs and was skipped, or failed as it is expected to, in "
          + "another; and one whose tests all passed, where macOS dated an old report of a crash of the tests' program "
          + "anew since it began, a report of a crash since then names a library or a tool that the build left, or there is "
          + "one and a test bundle has no UUID for each processor or what Xcode copied into the build is not known"
      )
    case .gradleTest: StepCount(1, "nothing, as this is its first count")
    case .nodeTest: StepCount(1, "nothing, as this is its first count")
    case .detekt: StepCount(1, "nothing, as this is its first count")
    case .gradleDetekt: StepCount(1, "nothing, as this is its first count")
    case .refuseLines: StepCount(1, "nothing, as this is its first count")
    }
  })

/// The SHA-256 of what `countsOfSteps` speaks for, as the test that holds it prints it.
package let hashOfWhatRunsAStep = "e32d59c9f985a14f35fb1769409e8c77e3bfe1044c068e331448141397ebd9b8"
