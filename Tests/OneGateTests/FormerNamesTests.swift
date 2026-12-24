import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func described(_ description: String) -> PrivateRepository {
  PrivateRepository("owner/heron", description: description, nameMayBeSaid: false)
}

/// The end of its description says the names a private repository had, beside other words or alone.
@Test(
  arguments: [
    ("An app (formerly kite)", ["kite"]), ("(formerly kite)", ["kite"]),
    ("An app (of birds) (formerly Kite.js, pond_2, reed-3)", ["Kite.js", "pond_2", "reed-3"]),
    ("(formerly .github, 7)", [".github", "7"]),
    ("", []), ("An app, formerly kite", []), ("An app (of birds, formerly of fish)", []),
  ] as [(String, [String])])
func theFormerNamesAreThoseTheDescriptionEndsWith(description: String, names: [String]) throws {
  #expect(try described(description).formerNames() == names)
}

/// `(formerly` stands in one form at the very end alone: anywhere else, or written otherwise, the name would pass in
/// silence, so it is refused, with the command that mends it where the names can be read. What was meant otherwise is to
/// be said in other words.
@Test(
  arguments: [
    ("An app (formerly kite,reed)", "An app (formerly kite, reed)"),
    ("An app (formerly kite; reed)", "An app (formerly kite, reed)"),
    ("An app (Formerly kite)", "An app (formerly kite)"),
    ("An app ( formerly kite)", "An app (formerly kite)"),
    ("An app (\u{A0}formerly kite)", "An app (formerly kite)"),
    ("An app (formerly  kite)", "An app (formerly kite)"),
    ("An app (formerly: kite)", "An app (formerly kite)"),
    ("An app (formerly kite", "An app (formerly kite)"),
    ("An app (formerly kite))", "An app (formerly kite)"),
    ("An app (formerly kite) ", "An app (formerly kite)"),
    ("An app (formerly kite).", "An app (formerly kite)"),
    ("An app (formerly kite),", "An app (formerly kite)"),
    ("An app (formerly kite);", "An app (formerly kite)"),
    ("An app (formerly kite.)", "An app (formerly kite)"),
    ("An app (formerly .github,)", "An app (formerly .github)"),
    ("An app (formerly owner/kite)", "An app (formerly kite)"),
    ("An app (formerly kite.git)", "An app (formerly kite)"),
    ("An app (formerly owner/kite.git)", "An app (formerly kite)"),
    ("An app (formerly kite.GIT, reed)", "An app (formerly kite, reed)"),
    (#"A "$5" app (formerly kite,)"#, #"A "$5" app (formerly kite)"#),
    ("An app (formerly kite) (formerly reed)", "An app (formerly kite, reed)"),
    ("An app (formerly kite) of birds", "An app of birds (formerly kite)"),
    ("(formerly kite) .NET birds.", ".NET birds. (formerly kite)"),
    ("(formerly kite): of birds.", nil), ("An app (formerly kite)of birds", nil),
    ("An app (formerly part of owner/kite)", nil), ("An app (formerly kite/reed)", nil),
    ("(formerly-kite)", nil), ("(formerlykite)", nil),
    ("An app (formerly kite (old)) (formerly reed)", nil),
    ("((formerly kite) formerly reed)", nil),
    ("An app (formerly kite (old))", nil), ("An app (of birds (formerly kite))", nil),
    ("An app (formerly in PHP) of birds", nil), ("An app (formerly kite and reed)", nil),
    ("(formerly ...)", nil), ("(formerly -)", nil), ("(formerly )", nil), ("(formerly", nil),
    ("(formerly kite, )", "(formerly kite)"), ("(formerly drachen-größe)", nil),
  ] as [(String, String?)])
func formerNamesThatDoNotReadAreRefusedWithTheTextToWrite(
  description: String, mended: String?
) throws {
  let refused = #expect(throws: Refused.self) { try described(description).formerNames() }
  let text = refused?.description ?? ""
  #expect(
    text.hasPrefix(
      "the description of the private repository owner/heron on GitHub is \"\(description)\", where "
    ),
    "\(text)")
  if let mended {
    #expect(text.contains(", run gh repo edit owner/heron --description '\(mended)'; "), "\(text)")
    // what is run as it is given is refused no more
    #expect(try !described(mended).formerNames().isEmpty)
  } else {
    #expect(
      text.contains(
        "run gh repo edit owner/heron --description '<what it is> (formerly <name>)' with what the repository is and "
          + "the name it had in their places; "), "\(text)")
  }
  #expect(
    text.hasSuffix("where no former name is meant, say it in other words than (formerly"),
    "\(text)")
}

/// As jq's `@tsv` writes it: a null description is an empty field, and a tab, a line break and a backslash in one are
/// written, so no topic is taken for a description and none of it for a topic.
@Test func aLineOfGitHubsListIsReadForTheNameTheDescriptionAndTheTopics() throws {
  let none = privateRepository(listedAs: "owner/heron\t\tname-may-be-said")
  #expect(none.name == "owner/heron")
  #expect(none.description == "")
  #expect(none.nameMayBeSaid)
  let written = privateRepository(
    listedAs: #"owner/heron\#tname-may-be-said\tof\\new\nbirds (formerly kite)\#tswift"#)
  #expect(written.description == "name-may-be-said\tof\\new\nbirds (formerly kite)")
  #expect(!written.nameMayBeSaid)
  #expect(try written.formerNames() == ["kite"])
}

/// A text's words are read without the hyphens at their ends, so a name with one there, now or before, is looked for
/// without it. An origin's address has the whole name.
@Test func aNameWithAHyphenAtAnEndIsFound() throws {
  let repositories: [PrivateRepository] = [
    PrivateRepository(
      "owner/heron-", description: "(formerly -Kite-.js, pond-)", nameMayBeSaid: false),
    "owner/--",
  ]
  let names = try NamesOfPrivateRepositories(of: repositories)
  #expect(names.current == ["heron", "--"])
  #expect(names.former == ["kite.js": "owner/heron-", "pond": "owner/heron-"])
  #expect(
    privateNamesIn("of heron-, -kite-.js and pond-'s ... -- way", among: names.all)
      == ["heron", "kite.js", "pond"])
  #expect(try privateRepository(named: "owner/heron", among: repositories) == nil)
  #expect(try privateRepository(named: "owner/pond", among: repositories) == nil)
  #expect(try privateRepository(named: "owner/pond-", among: repositories)?.name == "owner/heron-")
}

/// The names now and before are counted apart, and one that another repository has now is that one's.
@Test func aFormerNameThatIsAnothersNameNowIsCountedOnce() throws {
  let names = try NamesOfPrivateRepositories(of: [
    described("(formerly Kite, reed, dotfiles)"), "owner/reed", "other/dotfiles",
  ])
  #expect(names.current == ["heron", "reed"])
  #expect(names.former == ["kite": "owner/heron"])
}
