import Foundation

/// The program `onegate`: `words` are its subcommand and that one's own, run for the checkout that holds `folder`, whose
/// root becomes this process's folder. The environment is to have `swift` on its PATH already.
package func onegate(_ words: [String], in folder: String) -> Int32 {
  TheGate.runFromTheDescription()
  if words == ["version"] {
    say(.passed(oneGateVersion))
    return 0
  }
  do {
    let root = try Repository(holding: folder).root
    guard FileManager.default.changeCurrentDirectoryPath(root) else {
      throw Refused("cannot enter \(root), the checkout's root")
    }
    let described = try descriptionOfTheGate(in: root, asked: words)
    if words.first == "test" {
      say(.passed("gate: onegate \(oneGateVersion) runs what \(root)/\(descriptionFile) says"))
    }
    if let byHand = try RunByHand(asked: words, of: described) {
      return saidWhenSignalled { byHand.run(in: root, lock: described.lock) }
    }
    if words == ["passed", RunByHand.here] {
      return try refuseUnlessPassedHere(described.parts.map(\.name), in: root)
    }
    return gateRun(
      words, on: described.systems, frozen: described.frozen,
      simulatorKeepers: described.simulatorKeepers,
      test: TestCommand { _ in
        // before the first part, as each shares the machine with another run of it
        if let lock = described.lock { try holdTheGateLock(named: lock) }
        // the pass is recorded for the files as they stand after the wait for memory and for that lock
        guard try descriptionOfTheGate(in: root, asked: words) == described else {
          throw Refused(
            "\(descriptionFile) was changed while this run waited for its turn: run it again, onegate "
              + words.joined(separator: " "))
        }
        return described.gateParts()
      }, commands: [])
  } catch {
    if let status = interruptedStatus { return status }
    say(.failed("onegate: \(error)"))
    return 1
  }
}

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
  if hasPackage {
    throw Refused(
      "\(root) has its gate twice, in \(descriptionFile) and in \(gateFolder)/, and one alone is run: delete the folder, "
        + "git rm -r \(gateFolder)")
  }
  return try description(reading: text, files: try Repository(holding: root).files())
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
