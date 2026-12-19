import Foundation
import Testing

@testable import OneGate

/// In a process of its own, as each sets a variable of the whole process.
@Test func aProgramIsFoundInTheContainerAsItIsOutside() async {
  await #expect(processExitsWith: .success) {
    unsafe setenv(insideVariable, "a test", 1)
    try inFolder { folder in
      try run([
        "sh", "-c", #"printf '#!/bin/sh\necho found\n' > "$1"; chmod +x "$1""#, "sh",
        "\(folder)/only-here",
      ])
      let path = ["PATH": ".:/usr/bin:/bin"]
      let printed = try answer(["only-here"], in: folder, environment: path)
      try #require(printed == "found")
      let refused = #expect(throws: Refused.self) { try run(["only-here"], environment: path) }
      let said = try #require(refused).description
      try #require(
        said.hasPrefix(
          "cannot start only-here: no folder of the PATH holds only-here (.:/usr/bin:/bin): every step of onegate test "
            + "--all runs in a container, "), "\(said)")
    }
  }
}

/// A gate among the programs would write its own place over this one's.
@Test func noProgramIsGivenTheFileOfThisGatesPlace() async {
  await #expect(processExitsWith: .success) {
    try inFolder { folder in
      unsafe setenv(placeVariable, "\(folder)/place", 1)
      let read = ProcessInfo.processInfo.environment
      try #require(read[placeVariable] != nil)
      let words = ["sh", "-c", "echo ${\(placeVariable):-none}"]
      let (bare, given) = (try answer(words), try answer(words, environment: read))
      try #require(bare == "none")
      try #require(given == "none")
    }
  }
}
