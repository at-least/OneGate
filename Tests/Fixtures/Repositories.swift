import Foundation
package import OneGate

/// The repository sits a folder deep, so a worktree can go beside it.
public func inRepository<Result>(
  _ files: [String: String], _ work: (String) throws -> Result
) throws -> Result {
  try inFolder { folder in
    let repository = "\(folder)/repository"
    try FileManager.default.createDirectory(atPath: repository, withIntermediateDirectories: false)
    try git(["init", "--quiet", "--initial-branch=main"], in: repository)
    try write(files, in: repository)
    try commit("first", in: repository)
    return try work(repository)
  }
}

/// Named by -C as well as started there: a fault of OneGate's folder would otherwise commit in the checkout that
/// runs the tests.
public func git(_ words: [String], in folder: String) throws {
  try run(gitWords(words, in: folder), in: folder, output: .ofThisProcess, errors: .ofThisProcess)
}

public func gitAnswer(_ words: [String], in folder: String) throws -> String {
  try answer(gitWords(words, in: folder), in: folder)
}

/// How a git ended that is to stop with work left, as at a conflict.
package func gitAttempt(
  _ words: [String], in folder: String
) throws -> (end: End, text: OutputAndErrors) {
  try attempt(gitWords(words, in: folder), in: folder)
}

private func gitWords(_ words: [String], in folder: String) -> [String] {
  // the variables of a hook unset as OneGate unsets them, so a test's repository is the folder's
  ["env"] + gitVariablesOfAHook.flatMap { ["-u", $0] } + ["git", "-C", folder]
    + ["-c", "user.name=gate", "-c", "user.email=gate@example.com", "-c", "commit.gpgsign=false"]
    + words
}

public func commit(_ message: String, in folder: String) throws {
  try git(["add", "--all"], in: folder)
  try git(["commit", "--quiet", "--message", message], in: folder)
}

public func write(_ files: [String: String], in folder: String) throws {
  for (path, text) in files {
    let file = URL(fileURLWithPath: "\(folder)/\(path)")
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
  }
}

/// A build folder inside `folder`, as SwiftPM leaves one, and the lock files SwiftPM writes for it in the temporary
/// folder, named by its path.
public func swiftPMLocks(beside folder: String) throws -> [String] {
  let build = "\(folder)/linux/.build"
  try FileManager.default.createDirectory(atPath: build, withIntermediateDirectories: true)
  try Data().write(to: URL(fileURLWithPath: "\(build)/workspace-state.json"))
  let temporary = FileManager.default.temporaryDirectory.path
  // on macOS the folder's path begins with it already
  let bare = build.hasPrefix("/private/") ? String(build.dropFirst("/private".count)) : build
  let locks = [bare, "/private\(bare)"].flatMap { path in
    let mangled = path.replacingOccurrences(of: "/", with: "_")
    return ["\(temporary)/\(mangled).lock", "\(temporary)/\(mangled)_workspace-state.json.lock"]
  }
  for lock in locks { try Data().write(to: URL(fileURLWithPath: lock)) }
  return locks
}

/// One whose name is refused in a public repository, by its `owner/name`.
extension PrivateRepository: ExpressibleByStringLiteral {
  public init(stringLiteral name: String) { self.init(name, nameMayBeSaid: false) }
}
