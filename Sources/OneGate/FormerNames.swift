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
  /// `(formerly <name>, <name>)`. `(formerly`, in any case and with any space after the parenthesis, stands in a
  /// description in that form alone, at its very end: anywhere else, or written otherwise, it is refused, as a name that
  /// was meant would be looked for by nobody.
  func formerNames() throws(Refused) -> [String] {
    guard let first = description.firstRange(of: /(?i)\(\s*formerly/) else { return [] }
    if let exact = description[first.lowerBound...].wholeMatch(of: /\(formerly ([^()]*)\)/) {
      let names = exact.output.1.components(separatedBy: ", ")
      if names.allSatisfy(isARepositorysName) { return names }
    }
    let mend =
      if let (names, others) = formerNamesMeant() {
        "where the names are \(names.joined(separator: " and ")), run "
          + editing(others + ["(formerly \(names.joined(separator: ", ")))"])
      } else {
        "which names are meant cannot be read there: run "
          + editing(["<what it is>", "(formerly <name>)"])
          + " with what the repository is and the name it had in their places"
      }
    throw Refused(
      "the description of the private repository \(name) on GitHub is \"\(description)\", where (formerly may stand in one "
        + "form alone, at the very end, for the names the repository had: (formerly <name>) or (formerly <name>, "
        + "<name>), each of letters, digits, ., _ and -, with a letter or a digit among them and neither . nor .git at its "
        + "end, so that each is looked for as the name now is: \(mend); where no former name is meant, say it in other words than "
        + "(formerly")
  }

  /// The names that a description with `(formerly` in another form or place says, and its other words, none where there
  /// are none; nil where what is a name, or what the other words are, cannot be told.
  private func formerNamesMeant() -> (names: [String], others: [String])? {
    // each with the space before it, and with the punctuation after it where the description ends there: one that is
    // joined to a word, or to a name by formerly itself, is not read
    let said = /(?i)\s*\(\s*formerly(?![a-z0-9._-])([^()]*)(?:\)+(?:[\s.,;:]*$|(?=\s))|$)/
    let owner = "\(name.prefix { $0 != "/" })/".lowercased()
    let aroundAName = /(?i)^[\s:]+|(?:\.git|[\s.])+$/
    let names = description.matches(of: said).flatMap { $0.output.1.split { ",;".contains($0) } }
      .map { String($0).replacing(aroundAName, with: "") }.filter { !$0.isEmpty }
      .map { $0.lowercased().hasPrefix(owner) ? String($0.dropFirst(owner.count)) : $0 }
    let others = description.replacing(said, with: "").replacing(/^\s+/, with: "")
    guard !names.isEmpty, names.allSatisfy(isARepositorysName),
      others.firstRange(of: /(?i)\(\s*formerly/) == nil,
      // a parenthesis around one leaves its other half
      others.count(where: { $0 == "(" }) == others.count(where: { $0 == ")" })
    else { return nil }
    return (names, others.isEmpty ? [] : [others])
  }

  private func editing(_ parts: [String]) -> String {
    typedInAShell(["gh", "repo", "edit", name, "--description", parts.joined(separator: " ")])
  }
}

/// One of a dot, `_` or `-` alone is none, and one that ends with a dot would not be found where a sentence names it. Nor
/// would `kite` be found by `kite.git`: GitHub gives no repository a name that ends so, in any case. One may begin with a
/// dot, as `.github`.
private func isARepositorysName(_ word: some StringProtocol) -> Bool {
  let word = String(word)
  return word.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil && word.contains(/[A-Za-z0-9]/)
    && !word.hasSuffix(".") && !word.lowercased().hasSuffix(".git")
}

/// The private repository that `name`, the `owner/name` of an origin, is of: by its name now, or by one it had, whose
/// address a clone made before the rename still has. Throws where a description has `(formerly` otherwise than as
/// `formerNames` reads it, which is asked only where no name is `name`.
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
  /// What `name`, by which `privateRepository(named:among:)` found it, is of this repository where it is not its name now.
  func saidOfAFormerName(_ name: String) -> String? {
    self.name.lowercased() == name.lowercased()
      ? nil : "the former name of \(self.name) by that one's description on GitHub"
  }

  /// Says that `name`, by which `privateRepository(named:among:)` found it, is private.
  func said(of name: String) -> String {
    "\(name) is private itself" + (saidOfAFormerName(name).map { ", as \($0)" } ?? "")
  }
}

/// The names looked for in a public repository, in small letters and as a look reads them in a text (`asReadInAText`), and
/// what is said of them.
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
      let now = asReadInAText(repository.name.split(separator: "/").last ?? "").lowercased()
      let before = try repository.formerNames().map { asReadInAText($0).lowercased() }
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

  /// "none of the 2 private repositories GitHub gave", and how many former names they have where there are any. It counts
  /// all, as what is said after it names those that were left out (`butFor`).
  var saidThatNoneIsNamed: String {
    "none of \(theRepositories)"
      + (former.isEmpty ? "" : ", by its name or by one of \(theFormerNames)")
  }

  /// The same of a text whose names are replaced, which may hold some.
  var saidOfWhatIsLookedFor: String {
    "the names of \(theRepositories)" + (former.isEmpty ? "" : " and \(theFormerNames)")
  }

  private var theRepositories: String { "the \(current.count) private repositories GitHub gave" }
  private var theFormerNames: String { "the \(former.count) former names" }

  /// A line for each former name that a place of `found` (`<place>: <name>`) ends with, as GitHub lists none of that name.
  func saidOfTheFormer(in found: [String]) -> String {
    former.sorted { $0.key < $1.key }.filter { name, _ in
      found.contains { $0.hasSuffix(": \(name)") }
    }.map { "\($0) is a former name of the private repository \($1)\n" }.joined()
  }
}
