import Foundation

/// The files under `folders` of `repository` whose names end in `suffix`, each as a path in `repository`: those git
/// tracks and those it would add, so what a .gitignore holds (a build's folders, node_modules) is never among them. A
/// folder may be a file itself. A build's output, Gradle's JUnit reports among it, is never listed: it is read where
/// the build wrote it.
package func files(under folders: [String], endingIn suffix: String, repository: String) throws
  -> [String]
{
  for folder in folders where !FileManager.default.fileExists(atPath: "\(repository)/\(folder)") {
    throw Refused("\(folder) is not in \(repository): give the gate the path it moved to")
  }
  // git lists every file where it is given no folder
  if folders.isEmpty { return [] }
  let listed = try answer(
    git(
      ["--literal-pathspecs", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--"]
        + folders),
    in: repository)
  return Set(listed.split(separator: "\0").map(String.init))
    // a file deleted and not yet committed is listed too
    .filter {
      $0.hasSuffix(suffix) && FileManager.default.fileExists(atPath: "\(repository)/\($0)")
    }
    .sorted()
}
