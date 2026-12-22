import Foundation

/// The folder under the user's home where swiftly puts its `swift`, put first on the PATH only when no `swift` is
/// already there.
package let swiftlyBinInHome = ".local/share/swiftly/bin"

/// The PATH a program is looked for on where none is set: the folders each system keeps its own programs in.
let pathWhereNoneIsSet = "/usr/bin:/bin"

/// Removes git hook variables from `environment`, and prepends `\(home)/\(swiftlyBinInHome)` to `PATH` only when no
/// `swift` is found on the PATH as given.
package func preparedEnvironment(
  _ environment: [String: String],
  home: String,
  currentDirectory: String
) -> (environment: [String: String], swift: String?) {
  var cleaned = environment
  for variable in gitVariablesOfAHook {
    cleaned[variable] = nil
  }
  if let found = findExecutable("swift", on: cleaned["PATH"], in: currentDirectory) {
    return (cleaned, found)
  }
  let swiftly = "\(home)/\(swiftlyBinInHome)"
  if let existing = cleaned["PATH"] {
    cleaned["PATH"] = existing.isEmpty ? swiftly : "\(swiftly):\(existing)"
  } else {
    cleaned["PATH"] = "\(swiftly):\(pathWhereNoneIsSet)"
  }
  return (cleaned, findExecutable("swift", on: cleaned["PATH"], in: currentDirectory))
}

/// Finds `name` on `path` (`pathWhereNoneIsSet` when `path` is nil, none when empty), returning the path of the first
/// executable regular file.
func findExecutable(_ name: String, on path: String?, in currentDirectory: String) -> String? {
  if path == "" { return nil }
  let entries = (path ?? pathWhereNoneIsSet).split(separator: ":", omittingEmptySubsequences: false)
  for entry in entries {
    let folder =
      entry.isEmpty
      ? currentDirectory : entry.hasPrefix("/") ? String(entry) : "\(currentDirectory)/\(entry)"
    let candidate = "\(folder)/\(name)"
    if isExecutableRegularFile(candidate) { return candidate }
  }
  return nil
}

private func isRegularFile(_ path: String) -> Bool {
  let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
  let kind =
    try? FileManager.default.attributesOfItem(atPath: resolved)[.type] as? FileAttributeType
  return kind == .typeRegular
}

private func isExecutableRegularFile(_ path: String) -> Bool {
  isRegularFile(path) && FileManager.default.isExecutableFile(atPath: path)
}
