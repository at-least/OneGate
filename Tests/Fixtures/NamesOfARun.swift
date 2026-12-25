// What a run of one-gate makes names the process that made it, by its number and when it started (`MakerOfAThing`), so that a
// later run tells what a killed one left. The tests look for such names by the shapes here alone, each an extended regular
// expression that grep -E and Swift's Regex read alike; `number` may be a shell's variable, as "${pid}", whose braces keep the
// _ behind it out of its name. MachineTests, a package of its own, has this file by a link.

/// `4711_99b1c2d3e4`, as the label one-gate.gate of a container and of an image has it.
public func shapeOfAMaker(_ number: String = "[0-9]+") -> String { "\(number)_[0-9a-z]+" }

/// `4711_99b1c2d3e4-1a2b3c4d`, in the folder .running of the reviews.
public func shapeOfAReviewsFolder(by number: String = "[0-9]+") -> String {
  "\(shapeOfAMaker(number))-[0-9a-f]{8}"
}

/// `one-gate-review-4711_99b1c2d3e4-1a2b3c4d.service`, as systemctl lists it.
public func shapeOfAReviewsUnit(by number: String = "[0-9]+") -> String {
  "one-gate-review-\(shapeOfAReviewsFolder(by: number))\\.service"
}

/// `gate-4711_99b1c2d3e4-1a2b3c4d`, a whole run's container and its folder.
public let shapeOfARunsContainer = "gate-\(shapeOfAMaker())-[0-9a-f]{8}"

/// The first name of `shape` that stands behind `before`, which is a regular expression too.
public func firstName(of shape: String, behind before: String, in text: some StringProtocol) throws
  -> String?
{
  let found = try String(text).firstMatch(of: Regex("\(before)(\(shape))\\b"))
  return found?.output[1].substring.map(String.init)
}
