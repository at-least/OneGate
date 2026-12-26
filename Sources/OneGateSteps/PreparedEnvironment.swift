import Foundation

/// The folder under the user's home where swiftly puts its `swift`, put first on the PATH only when no `swift` is
/// already there.
package let swiftlyBinInHome = ".local/share/swiftly/bin"

/// The PATH a program is looked for on where none is set: the folders each system keeps its own programs in.
package let pathWhereNoneIsSet = "/usr/bin:/bin"

/// Removes `gitVariablesThatChangeItsAnswers` from `environment`, sets a `PATH` where there is none (`pathWhereNoneIsSet`),
/// without which the library ProcessRunner starts no program named without its path, and prepends
/// `\(home)/\(swiftlyBinInHome)` to it only when no `swift` is found on it.
package func preparedEnvironment(
  _ environment: [String: String],
  home: String,
  currentDirectory: String
) -> (environment: [String: String], swift: String?) {
  var cleaned = environment
  for variable in gitVariablesThatChangeItsAnswers {
    cleaned[variable] = nil
  }
  let path = environment["PATH"] ?? pathWhereNoneIsSet
  cleaned["PATH"] = path
  if let found = findExecutable("swift", on: path, in: currentDirectory) {
    return (cleaned, found)
  }
  let swiftly = "\(home)/\(swiftlyBinInHome)"
  let withSwiftly = path.isEmpty ? swiftly : "\(swiftly):\(path)"
  cleaned["PATH"] = withSwiftly
  return (cleaned, findExecutable("swift", on: withSwiftly, in: currentDirectory))
}

/// Finds `name` on `path`, none when that is empty, returning the path of the first executable regular file.
package func findExecutable(_ name: String, on path: String, in currentDirectory: String) -> String?
{
  if path == "" { return nil }
  let entries = path.split(separator: ":", omittingEmptySubsequences: false)
  for entry in entries {
    let folder =
      entry.isEmpty
      ? currentDirectory : entry.hasPrefix("/") ? String(entry) : "\(currentDirectory)/\(entry)"
    let candidate = "\(folder)/\(name)"
    if isExecutableRegularFile(candidate) { return candidate }
  }
  return nil
}

/// Whether a file, past its links, is at the path. One that this process may not look at is none here: it could not start it
/// either, and a shell passes over it as well.
private func isRegularFile(_ path: String) -> Bool {
  var its = stat()
  return unsafe stat(path, &its) == 0 && its.st_mode & S_IFMT == S_IFREG
}

private func isExecutableRegularFile(_ path: String) -> Bool {
  isRegularFile(path) && FileManager.default.isExecutableFile(atPath: path)
}
