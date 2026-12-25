let noRuleIsComing =
  "no rule is coming: OneGate \(oneGateVersion) refuses what each of its rules finds"

private func names(_ rules: [SwiftRule]) -> String {
  rules.map(\.rawValue).joined(separator: " and ")
}

func noPlaceIsLeft(for rules: [SwiftRule]) -> String {
  "no place is left that a later version refuses by a rule that is coming (\(names(rules)))"
}

/// `one-gate standard --coming`, once the standard was looked at: `refusal` is what it refused. Holds the files to
/// `rules`, those that are coming, whatever the record says of the tree, as its pass is the standard's without them.
/// The last line, which says how many places are left, is what it answers, or what its refusal ends with.
func placesLeft(
  by rules: [SwiftRule], afterTheStandard refusal: Refused?, repository: String,
  systems: [GateSystem], frozen: Set<String>, describedBy packages: PackagesDescribed
) throws -> String {
  let found: [String]
  do {
    // one that is no text in UTF-8 is refused by the standard
    found =
      rules.isEmpty
      ? []
      : try whatTheSwiftRulesFind(
        rules,
        in: try filesWrittenByHand(endingIn: [".swift"], repository: repository, frozen: frozen),
        repository: repository, builtOnMacOS: systems.contains(.macOS), describedBy: packages
      ).findings
        + (rules.contains(.skipSaysWhy)
          ? testsOfOtherLanguagesLeftOutWithNoWords(repository: repository, frozen: frozen) : [])
  } catch let unread as NotRead where unread.isGone {
    // what the standard refused is told all the same, as this look is a later one of the files
    let went = RefusedAsFilesWent(refused: [refusal].compactMap(\.self), gone: [unread.path])
    throw Refused(went.told(in: repository), end: refusal?.end)
  }
  let (places, them) =
    found.count == 1 ? ("1 place is", "it") : ("\(found.count) places are", "them")
  let left =
    rules.isEmpty
    ? noRuleIsComing
    : found.isEmpty
      ? noPlaceIsLeft(for: rules)
      : "\(places) left that a later version refuses by a rule that is coming (\(names(rules))), as said above: "
        + "one-gate test does not refuse \(them) yet"
  if found.isEmpty, refusal == nil { return left }
  let said = [refusal?.description, found.isEmpty ? nil : found.joined(separator: "\n")]
  throw Refused(
    said.compactMap(\.self).joined(separator: "\n\n") + "\n" + left
      + (refusal == nil ? "" : "; the standard is not met, for what is said first"),
    end: refusal?.end)
}
