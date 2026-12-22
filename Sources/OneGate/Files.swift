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

/// A file whose bytes the system did not give, with the system's own words, which alone tell the cause (its rights, the
/// volume it is on): the machine is to be mended and no file, so it ends the run and is no finding about the file.
struct NotRead: Error, CustomStringConvertible {
  let path: String
  let why: String

  var description: String {
    "\(path) was not read, as the system answered \(why): nothing is known of what the file holds, so mend what keeps this "
      + "process from it, its rights or the volume it is on, and run the command again"
  }
}

func bytes(ofFile path: String) throws(NotRead) -> Data {
  do { return try Data(contentsOf: URL(fileURLWithPath: path)) } catch {
    let cause = (error as? CocoaError)?.underlying as? POSIXError
    throw NotRead(
      path: path,
      why: cause.map { unsafe String(cString: strerror($0.code.rawValue)) } ?? "\(error)")
  }
}

/// The text of a file, nil where its bytes are no UTF-8.
func textInUTF8(ofFile path: String) throws(NotRead) -> String? {
  String(data: try bytes(ofFile: path), encoding: .utf8)
}
