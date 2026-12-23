import Foundation

/// A private repository as GitHub lists it: each of its names is looked for in a public one.
package struct PrivateRepository: Sendable {
  /// `owner/name`
  let name: String
  /// Which its readers alone see on GitHub, so it may say the names the repository had (`formerNames`), where a topic's
  /// name is shown to everyone.
  let description: String
  /// Whether its topic lets its name be said, and each it had.
  let nameMayBeSaid: Bool

  package init(_ name: String, description: String = "", nameMayBeSaid: Bool) {
    self.name = name
    self.description = description
    self.nameMayBeSaid = nameMayBeSaid
  }

  /// The names it had before it was renamed, with no owner, as its description ends with them: `(formerly <name>)`, or
  /// `(formerly <name>, <name>)`. A description whose end was meant so and is written otherwise is refused, as the name
  /// would else be looked for by nobody.
  func formerNames() throws(Refused) -> [String] {
    // in any case, several one after the other, with no parenthesis at the end, or a full stop after it
    guard let meant = description.firstMatch(of: /(?i)(?:\(\s*formerly\b[^()]*\)?[\s.]*)+$/) else {
      return []
    }
    if let exact = meant.output.wholeMatch(of: /\(formerly ([^()]*)\)/) {
      let names = exact.output.1.components(separatedBy: ", ")
      if names.allSatisfy(isARepositorysName) { return names }
    }
    let names = meant.output.matches(of: /(?i)\(\s*formerly\b([^()]*)/)
      .flatMap { $0.output.1.split(separator: ",") }.map { word in
        let word = String(word).trimmingCharacters(in: .whitespaces.union([":", "."]))
        // one given with its owner
        return word.split(separator: "/").last.map(String.init) ?? word
      }
    let before = description[..<meant.range.lowerBound]
    let fix = { (names: String) in
      typedInAShell([
        "gh", "repo", "edit", name, "--description", "\(before)(formerly \(names))",
      ])
    }
    let isWhole = !names.isEmpty && names.allSatisfy(isARepositorysName)
    throw Refused(
      "the description of the private repository \(name) on GitHub ends with \(meant.output), which is to say the names "
        + "it had as (formerly <name>) or (formerly <name>, <name>), each of letters, digits, ., _ and -, so that they "
        + "are looked for as its name is: "
        + (isWhole
          ? "where they are \(names.joined(separator: " and ")), run \(fix(names.joined(separator: ", ")))"
          : "which they are is not known here: run \(fix("<name>")) with the name in <name>'s place, or, where it had no "
            + "other name, write that end of the description in other words"))
  }
}

private func isARepositorysName(_ word: some StringProtocol) -> Bool {
  String(word).wholeMatch(of: /[A-Za-z0-9._-]+/) != nil
}

/// The private repository that `name`, the `owner/name` of an origin, is of: by its name now, or by one it had, whose
/// address a clone made before the rename still has. Throws where a description that says former names does not read,
/// which is asked only where no name is `name`.
func privateRepository(named name: String, among repositories: [PrivateRepository]) throws(Refused)
  -> PrivateRepository?
{
  let name = name.lowercased()
  if let now = repositories.first(where: { $0.name.lowercased() == name }) { return now }
  for repository in repositories {
    let owner = repository.name.prefix { $0 != "/" }
    for former in try repository.formerNames() where "\(owner)/\(former)".lowercased() == name {
      return repository
    }
  }
  return nil
}

extension PrivateRepository {
  /// Says that `name`, by which `privateRepository(named:among:)` found it, is private.
  func said(of name: String) -> String {
    self.name.lowercased() == name.lowercased()
      ? "\(name) is private itself"
      : "\(name) is private itself, as the former name of \(self.name) by that one's description on GitHub"
  }
}

/// The names looked for in a public repository, in small letters, and what is said of them.
struct NamesOfPrivateRepositories: Equatable {
  /// Of each repository its name now, without its owner.
  var current: Set<String>
  /// Those they had before, but one that another has now, each with the `owner/name` now of one that had it.
  var former: [String: String]
  /// Those not looked for, as their repositories' topic says so.
  let mayBeSaid: [String]

  init(of repositories: [PrivateRepository]) throws(Refused) {
    var (current, former, open): (Set<String>, [String: String], Set<String>) = ([], [:], [])
    for repository in repositories {
      let now = String(repository.name.split(separator: "/").last ?? "").lowercased()
      let before = try repository.formerNames().map { $0.lowercased() }
      if repository.nameMayBeSaid {
        open.formUnion([now] + before)
      } else {
        current.insert(now)
        for name in before { former[name] = repository.name }
      }
    }
    self.current = current.subtracting([commonWordNeverLookedFor])
    self.former = former.filter { !current.contains($0.key) && $0.key != commonWordNeverLookedFor }
    // two owners' may share a name that one of them keeps
    mayBeSaid = open.subtracting(current).subtracting(former.keys)
      .subtracting([commonWordNeverLookedFor]).sorted()
  }

  var all: Set<String> { current.union(former.keys) }

  func without(_ ordinary: [String]) -> Self {
    var left = self
    left.current.subtract(ordinary)
    left.former = former.filter { !ordinary.contains($0.key) }
    return left
  }

  /// "none of the 2 private repositories GitHub gave", and how many former names were looked for where there are any.
  var saidThatNoneIsNamed: String {
    "none of the \(current.count) private repositories GitHub gave"
      + (former.isEmpty ? "" : ", by its name or by one of the \(former.count) former names")
  }

  /// A line for each former name that a place of `found` (`<place>: <name>`) ends with, as GitHub lists none of that name.
  func saidOfTheFormer(in found: [String]) -> String {
    former.sorted { $0.key < $1.key }.filter { name, _ in
      found.contains { $0.hasSuffix(": \(name)") }
    }.map { "\($0) is a former name of the private repository \($1)\n" }.joined()
  }
}
