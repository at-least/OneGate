/// The program that takes the place of `onegate`, and the description it reads in that of `onegate.json`. A repository
/// moves by itself, so both programs stand on a machine until each has, and this one runs nothing that goes by the
/// description of one that moved.
private let successorProgram = "one-gate"
let successorDescriptionFile = "one-gate.json"

/// Refuses `root`, a checkout that has moved, naming what to run there; `words` are those this program was given.
func refuseWhereItMoved(_ root: String, asked words: [String], has: (String) throws -> Bool) throws
{
  guard try has(successorDescriptionFile) else { return }
  let command = typedInAShell([successorProgram] + words)
  guard try has(descriptionFile) else {
    throw Refused(
      "\(root) has moved to \(successorProgram) (\(successorDescriptionFile)): run \(command)")
  }
  throw Refused(
    "\(root) has moved to \(successorProgram) (\(successorDescriptionFile)) and has \(descriptionFile) still, which \(successorProgram) "
      + "does not read: \(mendOfBoth), and run \(command)")
}

private let mendOfBoth =
  "put what was added to \(descriptionFile) since into \(successorDescriptionFile), delete \(descriptionFile) (git rm "
  + "\(descriptionFile))"

/// Why a clone is left out whose main, of which `has` is asked, has moved; nil where it has not. It is asked before what
/// GitHub's runs came to is told, as the mend would be told in the words of a program its repository no longer goes by.
package func whyLeftOutAsMoved(where has: (String) throws -> Bool) throws -> String? {
  guard try has(successorDescriptionFile) else { return nil }
  let moved = "it has moved to \(successorProgram): its main has \(successorDescriptionFile)"
  return try has(descriptionFile)
    ? "\(moved), and \(descriptionFile) still: \(mendOfBoth)" : moved
}
