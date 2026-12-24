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

/// The variables by which `folder`, one that `inFolder` gave, is a program's temporary folder. macOS's Foundation asks the
/// system for the user's own temporary folder and reads TMPDIR only where it has no answer. The system answers with the
/// folder in there that the other variable names, by its path from there: the run of the gate that these tests are in has
/// its own folder there, and `folder` stands in that.
public func asTheTemporaryFolder(_ folder: String) -> [String: String] {
  let variable = "DIRHELPER_USER_DIR_SUFFIX"
  let outer = ProcessInfo.processInfo.environment[variable].map { "\($0)/" } ?? ""
  return ["TMPDIR": folder, variable: outer + URL(fileURLWithPath: folder).lastPathComponent]
}

/// One whose name is refused in a public repository, by its `owner/name`.
extension PrivateRepository: ExpressibleByStringLiteral {
  public init(stringLiteral name: String) { self.init(name, nameMayBeSaid: false) }
}
