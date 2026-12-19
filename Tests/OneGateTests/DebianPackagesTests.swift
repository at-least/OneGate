import Foundation
import Testing

@testable import OneGate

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
/// The record's words name OneGate's version too where `onegate.json` says what runs.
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

#if os(Linux)
  /// Each package the refusal names is installed in the image a Dockerfile starts from, and holds its program.
  @Test func theDebianPackagesARefusalNamesHoldTheirPrograms() throws {
    let swift = try #require(
      try answer(["swift", "--version"]).split(separator: " ").first { $0.first?.isNumber == true })
    let packages = debianPackages.values.sorted().joined(separator: " ")
    let programs = debianPackages.keys.sorted().map { "command -v \($0)" }.joined(separator: " && ")
    let found = try answer(
      [
        "docker", "run", "--rm", "swift:\(swift)-trixie", "sh", "-c",
        "apt-get update -q >/dev/null && apt-get install -qy --no-install-recommends \(packages) >/dev/null && \(programs)",
      ], stoppingAfter: 900)
    #expect(found.split(separator: "\n").count == debianPackages.count, "\(found)")
  }
#endif
