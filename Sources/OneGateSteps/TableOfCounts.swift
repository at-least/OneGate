// The counts a step's pass is of, and the hash of the sources they speak for. This file and Version.swift are left out of
// that hash, and hold nothing else.
//
// A change of any other file of this target, or of the version of a package it is built of, is refused by the test
// `aChangeOfWhatRunsAStepIsCountedOrSaidToBeNone` until one of two things is done here:
// - Where a step that passed before could fail now, or is run otherwise, its count is raised by one, with what is stricter
//   now in place of the words that stand there, and the digits of those words' SHA-256 that their test prints: `everyStep` for what each step goes through, whatever it runs (its
//   environment, its simulator, the program it is `"under"`, how a program is started, bounded and ended, how its entry
//   is read, the form of the records), and a kind's own for what is done of that kind (its words, and how what it printed
//   or wrote is judged), or each one's where several share it, as Detekt's. Then the hash is written anew too. Every pass
//   of those steps is void with it, and of each that rests on one of them (`kinds(of:)` in DescribedParts.swift).
// - Where no step that passed before could fail now and none is run otherwise, as for a refusal's words, the hash alone is
//   written anew.
// A count left as it was by mistake is met by the next `one-gate test --all`, whose own pass is of one version alone.

package let countsOfSteps = CountsOfSteps(
  everyStep: StepCount(1, "nothing, as this is its first count", sha256: "a7b39e7f"),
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
package let hashOfWhatRunsAStep = "ecdb85547239071a489d0d980e12c705deb4ae35b20f1dcfd828780d824dd217"
