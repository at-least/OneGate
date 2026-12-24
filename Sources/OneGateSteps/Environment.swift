import Foundation

/// The environment the gate was started in, which every program it starts inherits.
package var environmentOfTheGate: [String: String] { ProcessInfo.processInfo.environment }

/// The folder this process is in as it is asked, empty where that is gone: the one it was started in, until a subcommand
/// of a checkout has entered its root (`oneGateOfTheCheckout` in Sources/OneGate/RunOfASubcommand.swift), and from then on
/// that root.
package var folderOfTheGate: String { FileManager.default.currentDirectoryPath }

/// The words this process was started with, the name it was called by first.
package var wordsOfTheGate: [String] { CommandLine.arguments }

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

/// Has the system's own functions on macOS (`confstr`) answer with the folder of that name in the user's temporary folder
/// and with the one in the user's cache folder, in place of those two. Foundation asks them, and reads TMPDIR only where
/// they answer nothing; `swiftc` keeps its modules in the second. It is the name of one folder: with a path both answers are
/// none. `mktemp`, `getconf`, `xcrun` and other programs of the system's own do not go by it, nor does a program in a
/// simulator, which has the device's.
///
/// A program that asks while the temporary one is not there has it made by the system, with a flag (`sunlnk`) by which root
/// alone can remove it. So a run makes both before it sets this, and one that goes on after the run and asks then leaves a
/// folder that no run removes.
let variableOfTheSystemsFolders = "DIRHELPER_USER_DIR_SUFFIX"

/// Makes `folder` the temporary folder of this process and of all it starts, and where `isInTheSystems`, the folder of its
/// name in each of `foldersOfTheSystem` the system's answers. It is called before the process has a second thread, as
/// another could be reading a variable meanwhile.
func giveToAllItStarts(temporaryFolder folder: String, isInTheSystems: Bool) {
  #if os(macOS)
    // with a slash at its end, as the system writes it: a script adds a name to it with none
    unsafe setenv("TMPDIR", "\(folder)/", 1)
    if isInTheSystems {
      unsafe setenv(
        variableOfTheSystemsFolders, URL(fileURLWithPath: folder).lastPathComponent, 1)
    }
  #else
    unsafe setenv("TMPDIR", folder, 1)
  #endif
}

#if os(macOS)
  /// The user's own temporary folder and cache folder, as the system has them where no run gives others: it is asked with
  /// the variable that a run around this one set taken away, for this process and all it starts. It is called before the
  /// process has a second thread.
  func foldersOfTheSystem() -> (temporary: String?, cache: String?) {
    unsafe unsetenv(variableOfTheSystemsFolders)
    func answer(_ name: Int32) -> String? {
      var bytes = [CChar](repeating: 0, count: Int(PATH_MAX))
      // its NUL counted
      let length = unsafe confstr(name, &bytes, bytes.count)
      guard length > 0, length <= bytes.count else { return nil }
      return URL(fileURLWithPath: text(ofName: Array(bytes.prefix(length)))).path
    }
    return (answer(_CS_DARWIN_USER_TEMP_DIR), answer(_CS_DARWIN_USER_CACHE_DIR))
  }
#endif
