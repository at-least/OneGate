import OneGateFixtures
import Testing

@testable import OneGate

private func described(_ description: String) -> PrivateRepository {
  PrivateRepository("owner/heron", description: description, nameMayBeSaid: false)
}

/// The end of its description says the names a private repository had, beside other words or alone.
@Test(
  arguments: [
    ("An app (formerly kite)", ["kite"]), ("(formerly kite)", ["kite"]),
    ("An app (of birds) (formerly Kite.js, pond_2, reed-3)", ["Kite.js", "pond_2", "reed-3"]),
    ("", []), ("An app, formerly kite", []), ("An app (formerly in PHP) of birds", []),
    ("An app (of birds)", []),
  ] as [(String, [String])])
func theFormerNamesAreThoseTheDescriptionEndsWith(description: String, names: [String]) throws {
  #expect(try described(description).formerNames() == names)
}

/// An end that is meant so and does not read would let the name pass, so it is refused with the command that mends it,
/// whole where the names can be told.
@Test(
  arguments: [
    ("An app (formerly kite,reed)", "(formerly kite,reed)", "An app (formerly kite, reed)"),
    ("An app (Formerly kite)", "(Formerly kite)", "An app (formerly kite)"),
    ("An app (formerly: kite)", "(formerly: kite)", "An app (formerly kite)"),
    ("An app (formerly kite).", "(formerly kite).", "An app (formerly kite)"),
    ("An app (formerly kite", "(formerly kite", "An app (formerly kite)"),
    ("An app (formerly owner/kite)", "(formerly owner/kite)", "An app (formerly kite)"),
    (
      #"A "$5" app (formerly kite,)"#, "(formerly kite,)", #"A "$5" app (formerly kite)"#
    ),
    (
      "An app (formerly kite) (formerly reed)", "(formerly kite) (formerly reed)",
      "An app (formerly kite, reed)"
    ),
    ("An app (formerly kite and reed)", "(formerly kite and reed)", nil),
    ("(formerly )", "(formerly )", nil),
    ("(formerly drachen-größe)", "(formerly drachen-größe)", nil),
  ] as [(String, String, String?)])
func formerNamesThatDoNotReadAreRefusedWithTheTextToWrite(
  description: String, end: String, mended: String?
) {
  let refused = #expect(throws: Refused.self) { try described(description).formerNames() }
  let text = refused?.description ?? ""
  #expect(
    text.hasPrefix(
      "the description of the private repository owner/heron on GitHub ends with \(end), which"),
    "\(text)")
  if let mended {
    #expect(
      text.hasSuffix(", run gh repo edit owner/heron --description '\(mended)'"), "\(text)")
  } else {
    #expect(text.contains("which they are is not known here: run gh repo edit"), "\(text)")
    #expect(text.contains("(formerly <name>)' with the name in <name>'s place"), "\(text)")
    #expect(text.hasSuffix("write that end of the description in other words"), "\(text)")
  }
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

/// The names now and before are counted apart, and one that another repository has now is that one's.
@Test func aFormerNameThatIsAnothersNameNowIsCountedOnce() throws {
  let names = try NamesOfPrivateRepositories(of: [
    described("(formerly Kite, reed, dotfiles)"), "owner/reed", "other/dotfiles",
  ])
  #expect(names.current == ["heron", "reed"])
  #expect(names.former == ["kite": "owner/heron"])
}
