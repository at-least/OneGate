import Foundation

/// The environment the gate was started in, which every program it starts inherits.
package var environmentOfTheGate: [String: String] { ProcessInfo.processInfo.environment }

/// The folder this process is in as it is asked, empty where that is gone: the one it was started in, until a subcommand
/// of a checkout has entered its root (`oneGateOfTheCheckout` in Sources/OneGate/RunOfASubcommand.swift), and from then on
/// that root.
package var folderOfTheGate: String { FileManager.default.currentDirectoryPath }

/// Whether the gate runs on a machine of GitHub's, which has no file git ignores and keeps nothing after the run.
package var isOnGitHub: Bool { environmentOfTheGate["GITHUB_ACTIONS"] == "true" }

/// `env` with the words that take away each variable of the gate's environment that starts with a prefix, but those kept:
/// a tool's own variables change what it reports, and the repository does not hold them.
package func withoutVariables(startingWith prefix: String, but kept: [String] = []) -> [String] {
  let left = environmentOfTheGate.keys.filter { $0.hasPrefix(prefix) && !kept.contains($0) }
  return ["env"] + left.sorted().flatMap { ["-u", $0] }
}

/// Makes this process's environment and limits those of all it starts, each step's too: how many files may be open at once
/// (`raiseOpenFiles`), and of the variables it was `given` what `preparedEnvironment` makes. Answers where `swift` is, nil
/// where there is none.
package func prepareThisProcess(
  given: [String: String], home: String, in folder: String, say: (Line) -> Void
) -> String? {
  do { try raiseOpenFiles() } catch { say(.failed("one-gate: \(error)")) }
  let (environment, swift) = preparedEnvironment(given, home: home, currentDirectory: folder)
  for name in given.keys where environment[name] == nil { unsafe unsetenv(name) }
  for (name, value) in environment where given[name] != value { unsafe setenv(name, value, 1) }
  return swift
}

/// Has the system's own functions on macOS answer with a folder of that name in the user's temporary folder, in place of
/// that folder: Foundation asks them, and reads TMPDIR only where they answer nothing.
let variableOfTheSystemsFolder = "DIRHELPER_USER_DIR_SUFFIX"

/// Makes `folder`, which stands in the system's temporary folder `machines`, the temporary folder of this process and of
/// all it starts. It is called before the process has a second thread, as another could be reading a variable meanwhile.
func giveToAllItStarts(temporaryFolder folder: String, in machines: String) {
  unsafe setenv("TMPDIR", folder, 1)
  #if os(macOS)
    // inside another run's folder the system has that one's name before this one's
    let outer = environmentOfTheGate[variableOfTheSystemsFolder].map { "\($0)/" } ?? ""
    unsafe setenv(
      variableOfTheSystemsFolder, outer + folder.dropFirst(machines.count + 1), 1)
  #endif
}
