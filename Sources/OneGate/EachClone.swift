import Foundation

let eachClone = "--each"

/// A worktree's .git is a file, and its clone is looked at itself.
package func isClone(_ path: String) -> Bool { isFolder("\(path)/.git") }

/// `onegate standard --each <folder>`: the tip of origin's main of each clone in the folder held to this version's
/// standard, so that what an upgrade refuses is met before it is installed. Each is looked at in a copy made here, so no
/// clone is written into; `program` is the file that holds them. 0 where every one that has an `onegate.json` meets it.
func holdEachCloneToTheStandard(
  in folder: String, program: String, say: (Line) -> Void
) throws -> Int32 {
  let names = try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
    .filter { isClone("\(folder)/\($0)") }
  guard !names.isEmpty else {
    throw Refused(
      "\(folder) holds no clone: give onegate standard \(eachClone) the folder they are in")
  }
  var met: [String] = []
  var found: [String] = []
  for name in names {
    try refuseIfInterrupted()
    let began = ContinuousClock.now
    do {
      switch try inFolder({ copy in
        try endOfTheStandard(ofTheTipOf: "\(folder)/\(name)", copiedTo: copy, program: program)
      }) {
      case .leftOut(let why): say(.passed("gate: \(name): left out, as \(why)"))
      case .met(let tip):
        met.append(name)
        say(.passed("gate: \(name): main at \(tip) meets the standard (\(seconds(since: began))s)"))
      case .refused(let tip, let text):
        found.append(name)
        say(.failed("gate: \(name): main at \(tip) does not meet the standard:\n\(text)"))
      }
    } catch {
      try refuseIfInterrupted()
      found.append(name)
      say(.failed("gate: \(name): not looked at: \(error)"))
    }
  }
  guard found.isEmpty else {
    say(
      .failed(
        "gate: OneGate \(oneGateVersion) refuses \(found.joined(separator: " ")), for what each says above"
      ))
    return 1
  }
  say(
    .passed(
      met.isEmpty
        ? "gate: no clone in \(folder) has an \(descriptionFile) on main, so none was held to the standard"
        : "gate: \(met.joined(separator: " ")) meet the standard of OneGate \(oneGateVersion)"))
  return 0
}

private enum EndOfTheStandard {
  case leftOut(String)
  case met(tip: String)
  case refused(tip: String, String)
}

private func endOfTheStandard(
  ofTheTipOf clone: String, copiedTo copy: String, program: String
) throws -> EndOfTheStandard {
  guard let origin = try answerWhereItPasses(git(["remote", "get-url", "origin"]), in: clone)
  else {
    return .leftOut("it has no origin")
  }
  // the clone's objects are read where they are, and what origin has beyond them goes into the copy
  _ = try answer(git(["clone", "--quiet", "--shared", "--no-checkout", "--no-tags", clone, copy]))
  _ = try answer(git(["remote", "set-url", "origin", origin]), in: copy)
  _ = try answer(
    git([
      "fetch", "--quiet", "--no-tags", "origin", "+refs/heads/main:refs/remotes/origin/main",
    ]), in: copy, stoppingAfter: 120)
  let tip = try answer(git(["rev-parse", "--short=12", "refs/remotes/origin/main"]), in: copy)
  func has(_ path: String) throws -> Bool {
    try answerWhereItPasses(git(["cat-file", "-e", "\(tip):\(path)"]), in: copy) != nil
  }
  guard try has(descriptionFile) else {
    return .leftOut(
      try has("\(gateFolder)/Package.swift")
        ? "its gate on main is still the package \(gateFolder)/, held by the OneGate it pins"
        : "its main has no \(descriptionFile)")
  }
  _ = try answer(git(["checkout", "--quiet", "--detach", tip]), in: copy)
  let (end, text) = try attempt([program, "standard"], in: copy)
  // a signal ended it too, which says nothing of the clone
  try refuseIfInterrupted()
  return end == .exited(0) ? .met(tip: tip) : .refused(tip: tip, text)
}
