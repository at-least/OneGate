import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// A finding's file as the repository of findings holds it.
private func findingFile(
  kind: String = "range", raised: String, title: String, state: String = "open"
) -> String {
  """
  ---
  state: \(state)
  kind: \(kind)
  repository: kite
  reviewer: agy
  model: a-model
  reviewed: 1111111..2222222
  point: 1 of 1
  machine: linux-box
  system: linux
  raised: \(raised)
  ---
  # \(title)

  The point's words.

  ## Its proof

  A run that shows it.

  """
}

/// The folders of a run: the checkout of `kite`, the bare origin of the findings and the home folder.
private struct Folders {
  let checkout: String
  let origin: String
  let home: String
}

/// The words onegate review said, what it refused, and the text of `readBack` in origin's main after it, run with
/// `words` in a checkout of `kite` whose findings' origin holds `findings` (paths under it, and their text): `prepare`
/// gets the folders before it runs, and `after` once it ran, before origin is read.
private func reviewed(
  _ words: [String], findings: [String: String], readBack: String? = nil,
  prepare: (Folders) throws -> Void = { _ in }, after: (Folders) throws -> Void = { _ in }
) throws -> (said: [String], refused: String?, readBack: String) {
  try inRepository(["README.md": "kite\n"]) { checkout in
    let folder = (checkout as NSString).deletingLastPathComponent
    let origin = "\(folder)/findings.git"
    let home = "\(folder)/home"
    let seed = "\(folder)/seed"
    try git(["init", "--quiet", "--bare", "--initial-branch=main", origin], in: folder)
    try git(["init", "--quiet", "--initial-branch=main", seed], in: folder)
    try write(findings.merging(["README.md": "findings\n"]) { a, _ in a }, in: seed)
    try commit("findings", in: seed)
    try git(["push", "--quiet", origin, "main"], in: seed)
    try write([".config/onegate/review.json": "{\"findings\": \"\(origin)\"}\n"], in: home)
    let kite = "\(folder)/kite.git"
    try git(["init", "--quiet", "--bare", "--initial-branch=main", kite], in: folder)
    try git(["remote", "add", "origin", kite], in: checkout)
    try git(["push", "--quiet", "origin", "main"], in: checkout)
    let folders = Folders(checkout: checkout, origin: origin, home: home)
    try prepare(folders)
    var said: [String] = []
    let say: (Line) -> Void = {
      if case .passed(let text) = $0 {
        said.append(text)
      } else if case .failed(let text) = $0 {
        said.append(text)
      }
    }
    var refused: String?
    do {
      try review(words, in: checkout, home: home, say: say)
    } catch let error as Refused {
      refused = error.description
    }
    try after(folders)
    // the file whole, as answer trims the end of what git prints
    let back = try readBack.map {
      try gitAnswer(["--git-dir", origin, "show", "main:\($0)"], in: folder) + "\n"
    }
    return (said, refused, back ?? "")
  }
}

/// A session is shown the open findings of its own repository, each by its id, kind, system and time, the points newest
/// first and a review that failed after them, as its fault is the review's, and how each is closed; another repository's and a closed one are not shown.
@Test func aSessionIsShownTheOpenFindingsOfItsRepositoryAlone() throws {
  let (said, refused, _) = try reviewed(
    ["findings"],
    findings: [
      "kite/range-a-agy-1.md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older"),
      "kite/range-b-agy-1.md": findingFile(raised: "2026-12-21T10:00:00+0800", title: "Newer"),
      "kite/range-c-agy.md": findingFile(
        kind: "failed", raised: "2026-12-01T10:00:00+0800", title: "A review failed"),
      "kite/range-d-agy-1.md": findingFile(
        raised: "2026-12-21T11:00:00+0800", title: "Closed", state: "closed"),
      "reed/range-e-agy-1.md": findingFile(raised: "2026-12-21T12:00:00+0800", title: "Of reed"),
    ])
  #expect(refused == nil)
  let lines = said.joined(separator: "\n").split(separator: "\n").map(String.init)
  #expect(lines.first?.contains("3 open findings of kite in ") == true)
  #expect(lines.first?.contains("onegate review close <id> mended <commit>") == true)
  #expect(
    Array(lines.dropFirst()) == [
      "- kite/range-b-agy-1 (range, linux, raised 2026-12-21T10:00:00+0800): Newer",
      "- kite/range-a-agy-1 (range, linux, raised 2026-12-20T10:00:00+0800): Older",
      "- kite/range-c-agy (failed, linux, raised 2026-12-01T10:00:00+0800): A review failed",
    ])
}

/// Up to `findingsShownWhole` open findings a session is shown each; past that their number, the newest
/// `findingsShownPastTheMost` and the command that lists them all, which lists all: a long list at a session's start
/// buries the work it is started for.
@Test(arguments: [
  (findingsShownWhole, ["findings"], findingsShownWhole),
  (findingsShownWhole + 1, ["findings"], findingsShownPastTheMost + 1),
  (findingsShownWhole + 1, ["findings", "--all"], findingsShownWhole + 1),
])
func pastTheMostASessionIsShownTheNewest(open: Int, words: [String], lines: Int) throws {
  let many = Dictionary(
    uniqueKeysWithValues: (1...open).map { day in
      (
        "kite/range-\(day)-agy-1.md",
        findingFile(raised: "2026-12-\(10 + day)T10:00:00+0800", title: "Of day \(10 + day)")
      )
    })
  let (said, refused, _) = try reviewed(words, findings: many)
  #expect(refused == nil)
  let shown = said.joined(separator: "\n").split(separator: "\n").dropFirst()
  #expect(shown.first?.hasSuffix("Of day \(10 + open)") == true)
  #expect(shown.count == lines)
  if lines < open {
    #expect(
      shown.last
        == "- and \(open - findingsShownPastTheMost) more: onegate review findings --all lists them all"
    )
  }
}

/// A file a killed run wrote in OneGate's clone, which origin changed since, is put back as origin has it, and so is a
/// file of nobody's.
@Test func whatAKilledRunLeftInTheCloneGivesWayToOrigin() throws {
  let id = "kite/range-a-agy-1"
  let (said, refused, _) = try reviewed(
    ["findings"],
    findings: ["\(id).md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")],
    prepare: { folders in
      try review(["findings"], in: folders.checkout, home: folders.home, say: { _ in })
      let clone = "\(folders.home)/\(findingsCloneInHome)"
      try write(
        ["\(id).md": "left by a run that was killed\n", "kite/stray.md": "a stray\n"], in: clone)
      let seed = "\(folders.home)/../seed"
      try write(
        ["\(id).md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Renamed")], in: seed)
      try commit("renamed", in: seed)
      try git(["push", "--quiet", folders.origin, "main"], in: seed)
    })
  #expect(refused == nil, "\(refused ?? "")")
  #expect(said.last?.contains("): Renamed") == true, "\(said)")
}

/// A file of the repository of findings that is no finding is refused by its path, not passed over.
@Test func aFileThatIsNoFindingIsRefusedByItsPath() throws {
  let (_, refused, _) = try reviewed(
    ["findings"], findings: ["kite/range-a-agy-1.md": "state: open\n# A title\n"])
  #expect(refused?.contains("/kite/range-a-agy-1.md, in ") == true, "\(refused ?? "no refusal")")
  #expect(refused?.contains("is no finding: a finding's file is a line ---") == true)
}

/// OneGate's clone of another repository than the machine's file names is refused, with what to delete.
@Test func aCloneOfAnotherOriginIsRefused() throws {
  var first = ""
  let (_, refused, _) = try reviewed(["findings"], findings: [:]) { folders in
    try review(["findings"], in: folders.checkout, home: folders.home, say: { _ in })
    first = folders.origin
    try write(
      [".config/onegate/review.json": "{\"findings\": \"\(folders.origin)-other\"}\n"],
      in: folders.home)
  }
  #expect(
    refused?.contains(
      "is a clone of \(first), and the machine's file \(reviewFileInHome) names \(first)-other")
      == true,
    "\(refused ?? "no refusal")")
  #expect(refused?.hasSuffix("which onegate makes again") == true)
}

/// A finding is closed by its id, or by the path of its file in OneGate's clone, as a session reads it there.
@Test(arguments: [
  "kite/range-a-agy-1.md", "/home/someone/\(findingsCloneInHome)/kite/range-a-agy-1.md",
])
func aFindingIsClosedByThePathOfItsFile(given: String) throws {
  let (said, refused, _) = try reviewed(
    ["close", given, "no-fault", "why"],
    findings: [
      "kite/range-a-agy-1.md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")
    ])
  #expect(refused == nil, "\(refused ?? "")")
  #expect(said.last?.contains("closed kite/range-a-agy-1 as no-fault") == true)
}

/// Closing a finding as mended by a commit of the checkout writes its state, its outcome with the commit whole, the
/// time and the words of its end, and pushes that to origin's main.
@Test func aFindingClosedAsMendedIsPushedWithTheCommitWhole() throws {
  let id = "kite/range-a-agy-1"
  let file = findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")
  var mending = ""
  let (said, refused, back) = try reviewed(
    ["close", id, "mended", "HEAD"], findings: ["\(id).md": file], readBack: "\(id).md"
  ) { folders in mending = try gitAnswer(["rev-parse", "HEAD"], in: folders.checkout) }
  #expect(refused == nil, "\(refused ?? "")")
  #expect(said.last?.contains("closed \(id) as mended \(mending), pushed to ") == true)
  let closedAt = try #require(
    back.firstMatch(of: /\nclosed: (\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d[+-]\d{4})\n/))
  #expect(
    back
      == file.replacingOccurrences(of: "state: open", with: "state: closed")
      .replacingOccurrences(
        of: "raised: 2026-12-20T10:00:00+0800\n",
        with:
          "raised: 2026-12-20T10:00:00+0800\noutcome: mended \(mending)\nclosed: \(closedAt.output.1)\n"
      )
      .replacingOccurrences(
        of: "A run that shows it.\n",
        with: "A run that shows it.\n\n## Closed\n\nHeld, and mended in commit \(mending).\n"))
}

/// A finding closed as no fault says why at its end, the words given after no-fault joined.
@Test func aFindingClosedAsNoFaultSaysWhy() throws {
  let id = "kite/range-a-agy-1"
  let (_, refused, back) = try reviewed(
    ["close", id, "no-fault", "the", "test reads another file"],
    findings: ["\(id).md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")],
    readBack: "\(id).md")
  #expect(refused == nil, "\(refused ?? "")")
  #expect(back.contains("\noutcome: no-fault\n"))
  #expect(back.hasSuffix("\n\n## Closed\n\nDid not hold: the test reads another file\n"))
}

/// A push origin refuses closes nothing and says to run the command again, which then closes it: what the first left
/// in OneGate's clone is gone.
@Test func aRefusedPushClosesNothingAndTheSameCommandAgainCloses() throws {
  let id = "kite/range-a-agy-1"
  let words = ["close", id, "no-fault", "why"]
  var between = ""
  var inTheClone = ""
  let (_, refused, back) = try reviewed(
    words, findings: ["\(id).md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older")],
    readBack: "\(id).md",
    prepare: { folders in
      try write(
        ["pre-receive": "#!/bin/sh\necho another machine pushed first >&2\nexit 1\n"],
        in: "\(folders.origin)/hooks")
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: "\(folders.origin)/hooks/pre-receive")
    },
    after: { folders in
      between = try gitAnswer(
        ["--git-dir", folders.origin, "show", "main:\(id).md"], in: folders.home)
      inTheClone = try String(
        contentsOfFile: "\(folders.home)/\(findingsCloneInHome)/\(id).md", encoding: .utf8)
      try FileManager.default.removeItem(atPath: "\(folders.origin)/hooks/pre-receive")
      try review(words, in: folders.checkout, home: folders.home, say: { _ in })
    })
  #expect(refused?.contains("another machine pushed first") == true, "\(refused ?? "no refusal")")
  #expect(refused?.contains("another push came first, run the same command again") == true)
  #expect(between.contains("state: open"))
  #expect(inTheClone.contains("state: open"))
  #expect(back.contains("state: closed"))
  #expect(back.components(separatedBy: "## Closed").count == 2)
}

/// Each mistake in a close is refused and nothing is pushed: a commit the checkout lacks, another repository's
/// finding, one that is not there, one already closed, a commit origin does not hold, and no outcome.
@Test(
  arguments: [
    (["close", "kite/range-a-agy-1", "mended", "abcdef1"], "there is no commit abcdef1 in "),
    (
      ["close", "kite/range-a-agy-1", "mended", "HEAD"],
      "is on no branch of origin: push it, then close"
    ),
    (
      ["close", "reed/range-e-agy-1", "no-fault", "why"],
      "is a finding of reed, and this checkout is of kite"
    ),
    (["close", "kite/range-z-agy-1", "no-fault", "why"], "there is no "),
    (
      ["close", "kite/range-d-agy-1", "no-fault", "why"],
      "was closed at 2026-12-21T11:00:00+0800 as mended"
    ),
    (["close", "kite/range-a-agy-1", "fixed"], "`fixed` says no outcome"),
    (["close", "kite/range-a-agy-1", "no-fault", " "], "no-fault takes why it is none"),
    (["close", "../x", "no-fault", "why"], "is no finding's id"),
    (["close", "kite/.range-a-agy-1", "no-fault", "why"], "is no finding's id"),
  ])
func aMistakenCloseIsRefusedAndNothingIsPushed(words: [String], refusal: String) throws {
  var closed = findingFile(raised: "2026-12-21T11:00:00+0800", title: "Closed", state: "closed")
  closed = closed.replacingOccurrences(
    of: "system: linux\n",
    with: "system: linux\noutcome: mended 1234567\nclosed: 2026-12-21T11:00:00+0800\n")
  closed = closed.replacingOccurrences(
    of: "raised: 2026-12-21T11:00:00+0800\n", with: "raised: 2026-12-21T09:00:00+0800\n")
  let (_, refused, back) = try reviewed(
    words,
    findings: [
      "kite/range-a-agy-1.md": findingFile(raised: "2026-12-20T10:00:00+0800", title: "Older"),
      "kite/range-d-agy-1.md": closed,
      "reed/range-e-agy-1.md": findingFile(raised: "2026-12-21T12:00:00+0800", title: "Of reed"),
    ], readBack: "kite/range-a-agy-1.md"
  ) { folders in
    // a commit of the checkout that origin does not hold
    try write(["mend.txt": "mended\n"], in: folders.checkout)
    try commit("mends it", in: folders.checkout)
  }
  #expect(refused?.contains(refusal) == true, "\(refused ?? "no refusal")")
  #expect(refused?.hasPrefix("nothing closed: ") == true)
  #expect(back.contains("state: open"))
}

/// With no machine's file, or one with a key it does not read, nothing runs, and the refusal gives the text to write.
@Test(arguments: [nil, "{\"findings\": \"x\", \"finding\": \"y\"}", "[]"] as [String?])
func aMachineFileThatIsNotThereOrWrongIsRefusedWithWhatToWrite(file: String?) throws {
  let (_, refused, _) = try reviewed(["findings"], findings: [:]) { folders in
    try FileManager.default.removeItem(atPath: "\(folders.home)/.config/onegate/review.json")
    if let file { try write([".config/onegate/review.json": file], in: folders.home) }
  }
  #expect(
    refused?.contains(
      "review.json as a JSON object of \"findings\": \"<the git address of the private repository of findings>\""
    )
      == true,
    "\(refused ?? "no refusal")")
}
