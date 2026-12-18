import Foundation
import GateLauncher
import OneGate
import OneGateFixtures
import Testing

@Test func preparedEnvironmentUnsetsGitHookVariablesAndAddsSwiftlyOnlyWhenNoSwiftIsFound() throws {
  try inFolder { folder in
    let existingBin = "\(folder)/existing"
    let swiftlyBin = "\(folder)/home/\(swiftlyBinInHome)"
    try FileManager.default.createDirectory(atPath: existingBin, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(atPath: swiftlyBin, withIntermediateDirectories: true)
    for bin in [existingBin, swiftlyBin] {
      try #require(
        FileManager.default.createFile(
          atPath: "\(bin)/swift", contents: Data("#!/bin/sh\n".utf8),
          attributes: [.posixPermissions: 0o755]))
    }

    var hookEnvironment: [String: String] = ["PATH": existingBin, "KEEP": "yes"]
    for variable in gitVariablesOfAHook {
      hookEnvironment[variable] = "/other"
    }
    let withSwift = preparedEnvironment(
      hookEnvironment, home: "\(folder)/home", currentDirectory: folder)
    for variable in gitVariablesOfAHook {
      #expect(withSwift.environment[variable] == nil)
    }
    #expect(withSwift.environment["KEEP"] == "yes")
    #expect(withSwift.environment["PATH"] == existingBin)
    #expect(withSwift.swift == "\(existingBin)/swift")

    let withoutSwift = preparedEnvironment(
      ["PATH": "\(folder)/empty"], home: "\(folder)/home", currentDirectory: folder)
    #expect(withoutSwift.environment["PATH"] == "\(swiftlyBin):\(folder)/empty")
    #expect(withoutSwift.swift == "\(swiftlyBin)/swift")

    let emptyPath = preparedEnvironment(
      ["PATH": ""], home: "\(folder)/home", currentDirectory: folder)
    #expect(emptyPath.environment["PATH"] == swiftlyBin)
    #expect(emptyPath.swift == "\(swiftlyBin)/swift")

    // a directory or non-executable file named swift on PATH is skipped so swiftly is tried
    let notExecutable = "\(folder)/not-executable"
    let directory = "\(folder)/directory"
    try FileManager.default.createDirectory(
      atPath: notExecutable, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
      atPath: "\(directory)/swift", withIntermediateDirectories: true)
    try #require(
      FileManager.default.createFile(
        atPath: "\(notExecutable)/swift", contents: Data("#!/bin/sh\n".utf8),
        attributes: [.posixPermissions: 0o644]))
    let skipped = preparedEnvironment(
      ["PATH": "\(notExecutable):\(directory)"], home: "\(folder)/home", currentDirectory: folder)
    #expect(skipped.swift == "\(swiftlyBin)/swift")

    let missingEverywhere = preparedEnvironment(
      ["PATH": "\(folder)/empty"], home: "\(folder)/other-home", currentDirectory: folder)
    #expect(missingEverywhere.swift == nil)
  }
}

@Test func launchGateReportsMissingSwiftAndMissingGateManifestThroughWriteError() throws {
  try inRepository(["a": "1"]) { folder in
    try inFolder { home in
      var noSwiftErrors = ""
      let noSwift = launchGate(
        words: ["test"],
        environment: ["PATH": "\(home)/empty"],
        home: home,
        currentDirectory: folder
      ) { noSwiftErrors += $0 }
      #expect(noSwift == 1)
      #expect(
        noSwiftErrors
          == "gate: no swift on the PATH: install a Swift toolchain (swiftly on Linux, Xcode on macOS)\n"
      )

      let bin = "\(home)/bin"
      try FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
      try #require(
        FileManager.default.createFile(
          atPath: "\(bin)/swift", contents: Data("#!/bin/sh\n".utf8),
          attributes: [.posixPermissions: 0o755]))
      let gitPath = try programOnPath("git")
      try FileManager.default.createSymbolicLink(
        atPath: "\(bin)/git", withDestinationPath: gitPath)
      var noGateErrors = ""
      let noGate = launchGate(
        words: ["test"],
        environment: ["PATH": bin],
        home: home,
        currentDirectory: folder
      ) { noGateErrors += $0 }
      #expect(noGate == 1)
      let root = try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)
      #expect(
        noGateErrors
          == "gate: \(root) holds no Gate/Package.swift: a repository's gate is a Swift package on OneGate at Gate/\n"
      )
    }
  }
}

@Test func buildFailureMessageFormatsOutputSilentFailureAndModuleCacheHint() {
  let withOutput = buildFailureMessage(status: 1, output: "error: nope", root: "/repo")
  #expect(
    withOutput
      == "error: nope\ngate: swift build --package-path Gate --product gate --build-system native ended with 1, saying "
      + "the above, so no gate ran\n")

  let silent = buildFailureMessage(status: 137, output: "", root: "/repo")
  #expect(
    silent
      == "gate: swift build ended with 137 and said nothing (a signal, when over 128), so no gate ran: to see more, "
      + "run swift build --package-path Gate --product gate --build-system native in /repo\n")

  let cache = buildFailureMessage(
    status: 1, output: "error: 'a.pcm' was compiled with module cache path '/old'", root: "/repo")
  #expect(
    cache.hasSuffix(
      "gate: Gate/.build was built in another folder (a gate moved to Gate/): remove Gate/.build and run gate again\n"
    ))
}

@Test(arguments: [
  (SIGHUP, "SIGHUP", Int32(129)), (SIGINT, "SIGINT", Int32(130)), (SIGTERM, "SIGTERM", Int32(143)),
])
func buildInterruptedMessageNamesSignalAndStatus(signal: Int32, name: String, status: Int32) {
  #expect(
    buildInterruptedMessage(signal: signal)
      == "gate: ended by \(name), exit status \(status), while its program was built, and the build with it: no check "
      + "and no step ran\n")
}
