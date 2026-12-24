import Foundation
import Testing

@testable import OneGate
@testable import OneGateSteps

/// In a process of its own, as each sets a variable of the whole process.
@Test func aProgramIsFoundInTheContainerAsItIsOutside() async {
  await #expect(processExitsWith: .success) {
    unsafe setenv(insideVariable, "a test", 1)
    try inFolder { folder in
      try run(
        [
          "sh", "-c", #"printf '#!/bin/sh\necho found\n' > "$1"; chmod +x "$1""#, "sh",
          "\(folder)/only-here",
        ], output: .ofThisProcess, errors: .ofThisProcess)
      let path = ["PATH": ".:/usr/bin:/bin"]
      let printed = try answer(["only-here"], in: folder, environment: .ofThisProcess(adding: path))
      try #require(printed == "found")
      let refused = #expect(throws: Refused.self) {
        try run(
          ["only-here"], environment: .ofThisProcess(adding: path), output: .ofThisProcess,
          errors: .ofThisProcess)
      }
      let said = try #require(refused).description
      try #require(
        said.hasPrefix(
          "cannot start only-here: no folder of the PATH holds only-here (.:/usr/bin:/bin): every step of one-gate test "
            + "--all runs in a container, "), "\(said)")
    }
  }
}

/// The container's refusal of a program that is not found is in words of its own; the question for a tool's version is
/// answered as it is outside.
@Test func aToolThatIsNotFoundInTheContainerIsNotTakenForOneOfNoKnownVersion() async {
  await #expect(processExitsWith: .success) {
    unsafe setenv(insideVariable, "a test", 1)
    let tools = [
      ("p/lint", ["no-such-java", "-version"]), ("p/unit", ["/no/bin/java", "-version"]),
    ]
    .map {
      ToolOfAStep(.java, for: $0.0, askedBy: $0.1, environment: [:], in: nil)
    }
    let here = try VersionsOfTools(root: "/").here(Set(tools))
    try #require(here.notFound == ["p/lint's java", "p/unit's java"], "\(here)")
    try #require(here.unknown == [:], "\(here)")
  }
}

/// A gate among the programs would write its own place and its own end over this one's, and in a second try take itself
/// for one too.
@Test func noProgramIsGivenWhatThisGateAloneWasTold() async {
  await #expect(processExitsWith: .success) {
    try inFolder { folder in
      for variable in [
        placeVariable, whereItStoppedVariable, secondTryVariable, holdsTheCheckoutVariable,
      ] {
        unsafe setenv(variable, "\(folder)/said", 1)
        let read = ProcessInfo.processInfo.environment
        try #require(read[variable] != nil)
        let words = ["sh", "-c", "echo ${\(variable):-none}"]
        let (bare, given) = (
          try answer(words), try answer(words, environment: .ofThisProcess(adding: read))
        )
        try #require(bare == "none")
        try #require(given == "none")
      }
    }
  }
}
