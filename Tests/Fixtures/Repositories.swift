import Foundation
import OneGate

/// A repository of its own, on main, holding `files` in one commit, for `work` to gate: in a folder of a folder of
/// its own, where a worktree can go beside it.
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

/// git in `folder`, whatever repository a hook that runs these tests names. Named by -C as well as started there: a
/// fault of OneGate's folder would otherwise commit in the checkout that runs the tests.
public func git(_ words: [String], in folder: String) throws {
  try run(gitWords(words, in: folder), in: folder)
}

public func gitAnswer(_ words: [String], in folder: String) throws -> String {
  try answer(gitWords(words, in: folder), in: folder)
}

private func gitWords(_ words: [String], in folder: String) -> [String] {
  ["env", "-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "git", "-C", folder]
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
