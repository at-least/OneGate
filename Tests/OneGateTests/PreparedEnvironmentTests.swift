import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// However many variables are unset for it, a refusal says which git it was.
@Test func aGitIsNamedByItsOwnWords() {
  #expect(named(git(["rev-parse", "HEAD"])) == "git --no-replace-objects rev-parse HEAD")
  #expect(
    named(git(["write-tree"], index: "/an/index"))
      == "GIT_INDEX_FILE=/an/index git --no-replace-objects write-tree")
  #expect(named(["env", "-u", "A", "make"]) == "env -u A make")
}

@Test func preparedEnvironmentUnsetsWhatChangesGitsAnswersAndAddsSwiftlyOnlyWhenNoSwiftIsFound()
  throws
{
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
    for variable in gitVariablesThatChangeItsAnswers {
      hookEnvironment[variable] = "/other"
    }
    let withSwift = preparedEnvironment(
      hookEnvironment, home: "\(folder)/home", currentDirectory: folder)
    for variable in gitVariablesThatChangeItsAnswers {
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

    // where the system keeps a swift among its own programs, as macOS does, swiftly's is not needed
    let noPath = preparedEnvironment([:], home: "\(folder)/home", currentDirectory: folder)
    let systemsOwn = findExecutable("swift", on: pathWhereNoneIsSet, in: folder)
    #expect(
      noPath.environment["PATH"]
        == (systemsOwn == nil ? "\(swiftlyBin):" : "") + pathWhereNoneIsSet)
    #expect(noPath.swift == systemsOwn ?? "\(swiftlyBin)/swift")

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
