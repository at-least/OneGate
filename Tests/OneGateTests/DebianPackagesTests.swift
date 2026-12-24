import Foundation
import Testing

@testable import OneGate
@testable import OneGateSteps

/// A program whose Debian package has another name is named by that package, node by nodejs.
@Test func aProgramTheContainerLacksIsToldByItsDebianPackagesOwnName() {
  #expect(
    debianPackageToAdd(for: "node")
      == "add the Debian package nodejs, which holds node, to its apt-get install")
  #expect(
    debianPackageToAdd(for: "tree")
      == "add the Debian package that holds tree to its apt-get install (where its name is another, apt-file search "
      + "--regexp 'bin/tree$' names it)")
}

/// A repository with Python files is told to install nodejs, as the standard checks them with basedpyright on node.
/// The record's words name OneGate's version too where `one-gate.json` says what runs.
@Test(
  arguments: [(true, "curl nodejs python3"), (false, "curl python3")], ["", ", OneGate 0.36.0"])
func theDockerfileToWriteHasNodejsWhereTheRepositoryHasPython(
  _ asked: (python: Bool, packages: String), oneGate: String
) {
  let (python, packages) = asked
  let said = missingContainerFile(swift: "Linux, Swift 6.4.3\(oneGate)", python: python)
  #expect(
    said.contains(
      "FROM swift:6.4.3-trixie\nRUN apt-get update -q && apt-get install -qy --no-install-recommends \(packages) &&"
    ), "\(said)")
  #expect(said.contains("basedpyright") == python, "\(said)")
}

/// The package named for each holds its program: MachineTests follows the refusal of each of these in an image of its own.
@Test func eachProgramWithAPackageOfAnotherNameIsTriedInAnImage() {
  #expect(
    debianPackages.keys.sorted() == ["java", "node", "pgrep"],
    "name the same programs in MachineTests/Tests/MachineTests/DebianPackagesTests.swift")
}
