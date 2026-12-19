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

      // a repository that moved to the program onegate is told its words, not to write a package
      try Data("{}".utf8).write(to: URL(fileURLWithPath: "\(folder)/onegate.json"))
      for (words, run) in [(["test", "--all"], "onegate test --all"), ([], "onegate")] {
        var movedErrors = ""
        let moved = launchGate(
          words: words, environment: ["PATH": bin], home: home, currentDirectory: folder
        ) { movedErrors += $0 }
        #expect(moved == 1)
        #expect(
          movedErrors.hasSuffix(
            "gate: \(root) has its gate in onegate.json, which another program runs: run \(run)\n"),
          "\(movedErrors)")
      }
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

@Test func gateAloneOutsideACheckoutWithGateListsLauncherCommandsAndSaysNoRepository() throws {
  let gitPath = try programOnPath("git")
  try inFolder { empty in
    let gitOnly = "\(empty)/git-only"
    try FileManager.default.createDirectory(atPath: gitOnly, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      atPath: "\(gitOnly)/git", withDestinationPath: gitPath)

    // outside any git repo (with git on PATH, no swift)
    var outsideErrors = ""
    let outside = launchGate(
      words: [], environment: ["PATH": gitOnly], home: empty, currentDirectory: empty
    ) { outsideErrors += $0 }
    #expect(outside == 1)
    let lines = outsideErrors.split(separator: "\n")
    try #require(lines.count == 2, "\(outsideErrors)")
    #expect(lines[0].hasPrefix("gate: the launcher's commands are gate test-main "), "\(lines[0])")
    #expect(
      lines[1]
        == "gate: there is no repository with a Gate/ here (\(empty)), so no repository command",
      "\(lines[1])")

    // missing git on PATH is reported, not hidden as "no repository here"
    var missingGitErrors = ""
    let missingGit = launchGate(
      words: [], environment: ["PATH": "\(empty)/none"], home: empty, currentDirectory: empty
    ) { missingGitErrors += $0 }
    #expect(missingGit == 1)
    #expect(missingGitErrors.contains("gate: the launcher's commands are gate test-main "))
    #expect(missingGitErrors.contains("no git on the PATH"), "\(missingGitErrors)")
  }
  try inRepository(["a": "1"]) { folder in
    var noGateErrors = ""
    let noGate = launchGate(
      words: [], environment: ["PATH": "/usr/bin:/bin"], home: folder, currentDirectory: folder
    ) { noGateErrors += $0 }
    #expect(noGate == 1)
    let lines = noGateErrors.split(separator: "\n")
    try #require(lines.count == 2, "\(noGateErrors)")
    #expect(lines[0].hasPrefix("gate: the launcher's commands are gate test-main "), "\(lines[0])")
    #expect(
      lines[1]
        == "gate: there is no repository with a Gate/ here (\(folder)), so no repository command",
      "\(lines[1])")

    // broken .git reports git's refusal and exit 128 rather than "no repository here"
    let moved = "\(folder)/moved"
    try FileManager.default.createDirectory(atPath: moved, withIntermediateDirectories: false)
    try Data("gitdir: /nowhere/x\n".utf8).write(to: URL(fileURLWithPath: "\(moved)/.git"))
    var brokenErrors = ""
    let broken = launchGate(
      words: [], environment: ["PATH": "/usr/bin:/bin"], home: folder, currentDirectory: moved
    ) { brokenErrors += $0 }
    #expect(broken == 128)
    #expect(brokenErrors.contains("gate: the launcher's commands are gate test-main "))
    #expect(brokenErrors.contains("fatal: not a git repository"), "\(brokenErrors)")
    #expect(brokenErrors.contains("git rev-parse --show-toplevel ended with 128"))
  }
  try inRepository(["Gate/Package.swift": ""]) { folder in
    try inFolder { home in
      let gitOnly = "\(home)/git-only"
      try FileManager.default.createDirectory(atPath: gitOnly, withIntermediateDirectories: true)
      try FileManager.default.createSymbolicLink(
        atPath: "\(gitOnly)/git", withDestinationPath: gitPath)
      var noSwiftErrors = ""
      let noSwift = launchGate(
        words: [], environment: ["PATH": gitOnly], home: home, currentDirectory: folder
      ) { noSwiftErrors += $0 }
      #expect(noSwift == 1)
      #expect(noSwiftErrors.contains("gate: the launcher's commands are gate test-main "))
      #expect(noSwiftErrors.contains("gate: no swift on the PATH:"), "\(noSwiftErrors)")
    }
  }
}

/// git's words are read for whether a checkout is here, so git is asked for them in English whatever the caller's
/// language: here a git that answers in another one unless it is told to, as one with its translations installed does.
@Test func gateAloneOutsideACheckoutSaysSoInAnyLanguage() throws {
  try inFolder { folder in
    let script = """
      #!/bin/sh
      if [ "$LC_ALL" = C ]; then
        echo 'fatal: not a git repository (or any of the parent directories): .git' >&2
      else
        echo '致命錯誤: 不是一個 git 版本庫（或者任何父目錄）：.git' >&2
      fi
      exit 128

      """
    try #require(
      FileManager.default.createFile(
        atPath: "\(folder)/git", contents: Data(script.utf8),
        attributes: [.posixPermissions: 0o755]))
    var errors = ""
    let status = launchGate(
      words: [],
      environment: ["PATH": folder, "LC_ALL": "zh_TW.UTF-8", "LANGUAGE": "zh_TW"],
      home: folder, currentDirectory: folder
    ) { errors += $0 }
    #expect(status == 1)
    #expect(
      errors.hasSuffix(
        "\ngate: there is no repository with a Gate/ here (\(folder)), so no repository command\n"),
      "\(errors)")
  }
}

@Test func launcherCommandsRunBeforeLookingForACheckoutOrSwift() throws {
  try inFolder { empty in
    for command in launcherCommands {
      var errors = ""
      let status = launchGate(
        words: [command], environment: ["PATH": "\(empty)/none"], home: empty,
        currentDirectory: empty
      ) { errors += $0 }
      #expect(status == 1)
      #expect(errors.contains("gate \(command) "), "\(errors)")
      #expect(!errors.contains("no swift on the PATH"), "\(errors)")
      #expect(!errors.contains("rev-parse"), "\(errors)")
    }
  }
}
