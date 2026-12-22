import Foundation

/// The folder of a gate that is still a package, from its repository's root, which the program `gate`, of the
/// versions before 0.36, runs.
package let gateFolder = "Gate"

/// What `onegate` takes in a subcommand's place, for each one's usage and for its own version.
let helpWords = ["help", "--help"]
let versionFlag = "--version"

/// Whether the words are a subcommand and `--help` alone: after a subcommand's own first word it may be another
/// program's, as Gradle's in `onegate gradle android --help`.
package func asksForItsUsage(_ words: [String]) -> Bool { words.dropFirst() == ["--help"] }

/// The program `onegate`: `words` are its subcommand and that one's own. One that goes by a description is run for the
/// checkout that holds `folder`, whose root becomes this process's folder; the environment is to have `swift` on its
/// PATH then. `home` is the user's home folder, HOME where it is set, which `review` reads its machine's file in.
/// `testMain` runs `test-main`, given its own words.
package func onegate(
  _ words: [String], in folder: String, home: String, testMain: ([String]) -> Int32
) -> Int32 {
  // what is asked of a program first: --version is the subcommand version
  let words = words == [versionFlag] ? ["version"] : words
  guard let name = words.first else {
    say(.failed("onegate: its subcommands are \(usage())"))
    return 1
  }
  if helpWords.contains(name) {
    // onegate help test, as onegate test --help
    let one = words.dropFirst().first
    let isKnown = one == nil || subcommands.contains { $0.name == one }
    guard isKnown, words.count <= 2 else {
      say(
        .failed(
          "onegate: onegate \(name) takes no \(isKnown ? words[2] : words[1]): it takes one subcommand, or none for all "
            + "of them: \(usage())"))
      return 1
    }
    return sayUsages(of: one)
  }
  if name == versionFlag {
    say(
      .failed(
        "onegate: onegate \(name) takes no \(words[1]): onegate \(name) alone says the version"))
    return 1
  }
  guard subcommands.contains(where: { $0.name == name }) else {
    say(.failed("onegate: OneGate \(oneGateVersion) has no subcommand \(name): \(usage())"))
    return 1
  }
  let rest = Array(words.dropFirst())
  if asksForItsUsage(words) { return sayUsages(of: name) }
  switch name {
  case "test-main": return testMain(rest)
  case "test" where rest.contains(Run.unattended):
    do {
      return runUnattended(rest, in: folder, home: home, program: try ownProgram(), say: say)
    } catch {
      say(.failed("onegate: \(error)"))
      return couldNotRun
    }
  case "due":
    return saidWhenSignalled { ending { try sayWhatIsDue(rest, from: folder, say: say) } }
  case "private-names": return privateNamesMain(rest, in: folder, say: say)
  case "review":
    return saidWhenSignalled {
      ending {
        try review(rest, in: folder, home: home, say: say)
        return 0
      }
    }
  case "trailers":
    return saidWhenSignalled {
      ending {
        try refuseCommitsWithoutTheirTrailers(rest, in: folder, say: say)
        return 0
      }
    }
  case "version", "running":
    guard rest.isEmpty else {
      say(.failed("onegate: onegate \(name) takes no \(rest[0]): \(usage(of: name))"))
      return 1
    }
    return saidWhenSignalled {
      ending {
        let lines = name == "version" ? [oneGateVersion] : try gatesRunning()
        for line in lines { say(.passed(line)) }
        return 0
      }
    }
  case "standard" where rest.first == eachClone:
    return saidWhenSignalled {
      ending {
        try holdEachCloneToTheStandard(
          Array(rest.dropFirst()), from: folder, program: try ownProgram(), say: say)
      }
    }
  default: return onegateOfTheCheckout(words, in: folder)
  }
}

/// Each way one subcommand is called, or every one of them, a line each, and where to read what they do.
private func sayUsages(of name: String?) -> Int32 {
  for line in usages(of: name) { say(.passed(line)) }
  say(
    .passed(
      "what \(name == nil ? "each" : "it") does: https://github.com/at-least/OneGate#the-subcommands"
    ))
  return 0
}

/// The status `work` answers; an error it throws is said, unless a signal ended it, and ends with 1.
private func ending(_ work: () throws -> Int32) -> Int32 {
  do {
    return try work()
  } catch {
    if let status = interruptedStatus { return status }
    say(.failed("onegate: \(error)"))
    return 1
  }
}

private func onegateOfTheCheckout(_ words: [String], in folder: String) -> Int32 {
  ending {
    let root = try Repository(holding: folder).root
    guard FileManager.default.changeCurrentDirectoryPath(root) else {
      throw Refused("cannot enter \(root), the checkout's root")
    }
    let described = try looking(at: .description) {
      try descriptionOfTheGate(in: root, asked: words)
    }
    if words.first == "test" {
      say(.passed("gate: onegate \(oneGateVersion) runs what \(root)/\(descriptionFile) says"))
    }
    if let byHand = try RunByHand(asked: words, of: described) {
      return saidWhenSignalled { byHand.run(in: root, lock: described.lock) }
    }
    if words == ["passed", RunByHand.here] {
      return saidWhenSignalled {
        ending { try refuseUnlessPassedHere(described.parts.map(\.name), in: root) }
      }
    }
    return gateRun(
      words, on: described.systems, frozen: described.frozen,
      simulatorKeepers: described.simulatorKeepers, repository: root
    ) {
      // before the first part, as each shares the machine with another run of it
      if let lock = described.lock { try holdTheGateLock(named: lock) }
      // the pass is recorded for the files as they stand after the wait for memory and for that lock
      let now = try looking(at: .description) { try descriptionOfTheGate(in: root, asked: words) }
      guard now == described else {
        throw Refused(
          "\(descriptionFile) was changed while this run waited for its turn: run it again, onegate "
            + words.joined(separator: " "))
      }
      return described.gateParts()
    }
  }
}

/// What the description says under a key, as a refusal names it.
func said(_ key: DescriptionKey) -> String { "\"\(key.rawValue)\" of \(descriptionFile)" }

/// What `onegate.json` at `root` says. A checkout whose gate is still a package is the program `gate`'s to run.
func descriptionOfTheGate(in root: String, asked words: [String]) throws -> Description {
  let hasPackage = FileManager.default.fileExists(atPath: "\(root)/\(gateFolder)/Package.swift")
  guard let text = FileManager.default.contents(atPath: "\(root)/\(descriptionFile)") else {
    if hasPackage {
      throw Refused(
        "\(root) has its gate in \(gateFolder)/, a package, and no \(descriptionFile): run "
          + "\((["gate"] + words).joined(separator: " "))")
    }
    throw Refused(
      "\(root) holds no \(descriptionFile), which says what its gate runs: write it at the root, as\n"
        + exampleOfADescription)
  }
  if hasPackage { throw gateTwice(in: root) }
  return try description(reading: text, files: try Repository(holding: root).files())
}

/// Said of `place`, a checkout or main, that holds a description and the package it took the place of.
func gateTwice(in place: String) -> Refused {
  Refused(
    "\(place) has its gate twice, in \(descriptionFile) and in \(gateFolder)/, and one alone is run: delete the folder, "
      + "git rm -r \(gateFolder)")
}

/// What a repository with no description is told to write: a test holds that it is read, and laid out.
let exampleOfADescription = """
  {
    "systems": ["linux"],
    "parts": [
      {
        "part": "server",
        "checks": [
          {
            "check": "build",
            "run": ["swift", "build", "--build-tests"],
            "in": "server",
            "fix": "mend what the compiler says above"
          }
        ],
        "steps": [
          {
            "step": "unit",
            "run": ["swift", "test", "--skip-build"],
            "in": "server",
            "reads": ["server"],
            "fix": "mend the test, or what it tests"
          }
        ]
      }
    ]
  }

  """
