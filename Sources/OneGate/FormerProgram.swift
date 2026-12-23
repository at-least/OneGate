/// The program that `one-gate` takes the place of, and the description it reads in that of `one-gate.json`. A repository
/// moves by itself, so both programs stand on a machine until each has, and this one runs nothing that goes by a
/// description where the former one's stands, but for `one-gate format`, which moves it (`moveFromTheFormerProgram`).
let formerProgram = "onegate"
package let formerDescriptionFile = "onegate.json"
let formerContainerFile = "onegate.Dockerfile"
/// OneGate's address on GitHub, and the one it had, which GitHub sends on for a clone and for a page, and for no
/// workflow.
let addressOnGitHub = "at-least/one-gate"
let formerAddressOnGitHub = "at-least/OneGate"

/// Whether a tree, of which `has` is asked, is one the former program runs still: it holds that one's description, and
/// none of this one's.
func hasNotMoved(where has: (String) throws -> Bool) rethrows -> Bool {
  try has(formerDescriptionFile) && !has(descriptionFile)
}

/// Refuses `root`, a checkout that holds the former program's description, naming what to run there; `words` are those
/// this program was given.
func refuseTheFormerDescription(
  in root: String, asked words: [String], has: (String) throws -> Bool
) throws {
  guard try has(formerDescriptionFile) else { return }
  let former = "the description of \(formerProgram), the program before one-gate"
  guard try has(descriptionFile) else {
    throw Refused(
      "\(root) has \(formerDescriptionFile), \(former): run one-gate format, which moves this repository, then "
        + "one-gate test. A branch that is not to move yet is run by \(formerProgram): "
        + typedInAShell([formerProgram] + words))
  }
  throw Refused(
    "\(root) has \(descriptionFile), and \(formerDescriptionFile) still, \(former); one-gate does not read that one: "
      + "\(mendOfBoth), and run \(typedInAShell(["one-gate"] + words))")
}

private let mendOfBoth =
  "put what was added to \(formerDescriptionFile) since into \(descriptionFile), delete \(formerDescriptionFile) (git rm "
  + "\(formerDescriptionFile))"

/// Why a clone whose main holds the former program's description is left out.
package enum LeftOutForTheFormerDescription: CustomStringConvertible {
  /// A state that passes: the former program runs what is due there.
  case hasNotMoved
  /// A mistake somebody has to mend, as neither program runs anything there. `one-gate test` refuses both files, so a
  /// push of main past a gate alone brings it.
  case holdsBoth

  package var description: String {
    switch self {
    case .hasNotMoved: "it has not moved to one-gate yet: its main has \(formerDescriptionFile)"
    case .holdsBoth:
      "it has moved to one-gate: its main has \(descriptionFile), and \(formerDescriptionFile) still: \(mendOfBoth)"
    }
  }
}

/// Why a clone is left out whose main, of which `has` is asked, holds the former program's description; nil where it holds
/// none. It is asked before what GitHub's runs came to is told, as the mend would be told in the words of a program that
/// runs nothing there.
package func whyLeftOutForTheFormerDescription(
  where has: (String) throws -> Bool
) throws -> LeftOutForTheFormerDescription? {
  guard try has(formerDescriptionFile) else { return nil }
  return try has(descriptionFile) ? .holdsBoth : .hasNotMoved
}
