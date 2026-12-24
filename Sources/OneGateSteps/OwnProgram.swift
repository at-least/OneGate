import Foundation

/// The file of the program this process runs, past any link: the run in the container is by the same version.
package func ownProgram() throws -> String {
  guard let path = Bundle.main.executablePath else {
    throw Refused(
      "the system does not say which file this program runs from: start one-gate by its whole path"
    )
  }
  return URL(fileURLWithPath: path).resolvingSymlinksInPath().path
}

/// The start of the program's own SHA-256, read once for the process: two builds of one version, as of a commit that is
/// not tagged yet, may hold the files to another standard and run other checks. A step's line names it, compared with
/// nothing, so that the passes of a build that turns out faulty are found beside those of the tag of its version.
package let hashOfTheProgram = Result { String(try sha256(of: try ownProgram()).prefix(12)) }
