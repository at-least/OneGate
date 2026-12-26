import Foundation
import OneGate
import OneGateFixtures
import Testing

#if os(Linux)
  /// Bytes of which one file is most of a part and no two fit in one.
  private let large = String(repeating: "a line of kite\n", count: 11000)

  /// A reviewer that writes down who it is and what it was given, reads all and raises nothing.
  private let readsItsPart = """
    if [ -z "$part" ]; then echo range >>"$home/order"; else echo "$who" >>"$home/order"; cat "$part/files.txt" >>"$home/files"; fi
    printf %s "$last" >"$home/prompt"; ls "$part" >"$home/given" 2>/dev/null
    echo 'Not read: none'; echo 'Points raised: 0'
    """

  /// One that raises a point and says that it did not read `unread`.
  private func raisesOnePoint(notReading unread: String = "none") -> String {
    """
    printf '# The wrong word\\n\\nWhere: a.txt\\n' >"$found/1.md"
    cp "$part/files.txt" "$home/files"
    echo 'Not read: \(unread)'; echo 'Points raised: 1'
    """
  }

  extension ReviewedRepository {
    fileprivate func baseline(_ words: String..., by reviewer: String = "fake") throws -> (
      end: End, text: String
    ) {
      try started(
        [try besideTheTests("one-gate"), "review", "baseline", "--reviewer", reviewer] + words,
        by: "exit 9")
    }

    /// The lines on `commit` that are of a part.
    fileprivate func parts(on commit: String, by reviewer: String = "fake") throws -> [String] {
      try noted(on: commit, by: reviewer).filter { $0.contains(" read-part-") }
    }
  }

  private let port = (path: "port/", why: "the port stands still")

  /// It notes one line at the tip, starts nobody and says what is read, in how many parts, what is left out, each kind by its
  /// number, and what gives the parts out.
  @Test func aBaselineIsNotedAndNobodyIsStarted() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let other = try reviewed.another("wind")
      try git(
        [
          "-c", "protocol.file.allow=always", "submodule", "--quiet", "add", other.checkout, "wind",
        ],
        in: reviewed.checkout)
      try git(["rm", "--quiet", "--cached", "--force", "wind"], in: reviewed.checkout)
      try git(["rm", "--quiet", "--cached", ".gitmodules"], in: reviewed.checkout)
      try FileManager.default.removeItem(atPath: "\(reviewed.checkout)/.gitmodules")
      let before = try gitAnswer(["ls-files"], in: reviewed.checkout).split(separator: "\n").count
      let tip = try reviewed.pushed(
        [
          "a.txt": large, "b.txt": large, "it.png": "\u{0}", "made.txt": "x\n", "secrets/x": "x\n",
          "server.pem": "x\n", ".gitattributes": "made.txt linguist-generated\n",
        ], "More")
      let (end, text) = try reviewed.baseline()
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.noted(on: tip) == ["fake a-model baseline \(tip)"], "\(text)")
      // but for port/'s two and one-gate.json those of before, and a.txt, b.txt and .gitattributes
      #expect(
        text.contains(
          "kite is read whole once as it stands at \(tip), by fake alone: \(before - 3 + 3) files in 2 parts, a turn "
        ),
        "\(text)")
      #expect(
        text.contains(
          "left out are 2 files that \"not-reviewed\" of one-gate.json names there, 2 that may hold secrets, 1 submodules, 1 "
            + "files that .gitattributes marks linguist-generated or linguist-vendored, 1 that are no text, and one-gate.json "
        ),
        "\(text)")
      #expect(text.contains("one-gate review waiting, as the machine's timer runs it"), "\(text)")
      #expect(try reviewed.lines(of: "order") == [])
    }
  }

  /// Each refusal has its own words and its fix, and none notes a line.
  @Test func aBaselineIsRefusedWhereItCannotBeRead() throws {
    try withRangesBegun(notReviewing: []) { reviewed, start in
      let tip = try reviewed.pushed(["app/c.txt": "d\n"], "The app")
      let apart = try reviewed.committed(["app/c.txt": "e\n"], "Not pushed")
      for (ran, why) in [
        (
          try reviewed.baseline(by: "nobody"),
          "gives no reviewer nobody, but fake: name one of those, or give it there"
        ),
        (
          try reviewed.baseline(apart),
          "as \(apart) is no commit that origin's default branch, refs/remotes/origin/main, holds: name one that it holds, "
            + "or none for its last, \(tip.prefix(12))"
        ),
        (
          try reviewed.baseline("nothing"), "as nothing is no commit that origin's default branch"
        ),
        (try reviewed.review("baseline"), "one-gate review takes "),
      ] {
        #expect(ran.end == .exited(1), "\(ran.text)")
        #expect(ran.text.contains(why), "\(ran.text)")
      }
      for commit in [start, tip, apart] {
        #expect(try !reviewed.noted(on: commit).contains { $0.contains(" baseline ") })
      }
      // an earlier commit that the branch holds is taken, by a shorter name too, and then none beside it, of any reviewer
      try reviewed.add(reviewer: "other", atOnce: 1)
      let made = try reviewed.baseline(String(start.prefix(10)))
      #expect(made.end == .exited(0), "\(made.text)")
      #expect(try reviewed.noted(on: start).contains("fake a-model baseline \(start)"))
      for reviewer in ["fake", "other"] {
        let ran = try reviewed.baseline(by: reviewer)
        #expect(ran.end == .exited(1), "\(ran.text)")
        #expect(
          ran.text.contains(
            "as kite is read whole once: the baseline of fake at \(start.prefix(12)) stands, with 1 of its parts open"
          ),
          "\(ran.text)")
      }
      #expect(try reviewed.noted(on: tip) == [])
    }
    try withRangesBegun(notReviewing: [("./", "it stands still")]) { reviewed, tip in
      let ran = try reviewed.baseline()
      #expect(ran.end == .exited(1), "\(ran.text)")
      #expect(
        ran.text.contains(
          "as kite holds no file at \(tip.prefix(12)) that one reads: left out are "),
        "\(ran.text)")
    }
  }

  /// Where nothing would ever read its parts, no baseline is noted.
  @Test func aBaselineOfARepositoryThatIsPassedOverIsRefused() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try git(["remote", "remove", "origin"], in: reviewed.checkout)
      let (end, text) = try reviewed.baseline()
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("no baseline is noted, as no part of it would be read: "), "\(text)")
      #expect(text.contains("has no origin"), "\(text)")
    }
  }

  /// An entry that came after the baseline takes the parts of its files from it, and the turn that ends the last of the others
  /// says that it is finished.
  @Test func anEntryThatComesAfterTheBaselineTakesItsFilesFromIt() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      let read = try reviewed.pushed(["a.txt": large, "z.txt": large], "More")
      try #require(try reviewed.baseline().end == .exited(0))
      _ = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: [("z.txt", "it is made")])], "Closed")
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      let (end, text) = try reviewed.review("range", by: readsItsPart)
      #expect(end == .exited(0), "\(text)")
      #expect(try !reviewed.lines(of: "files").contains("z.txt"), "\(text)")
      #expect(try reviewed.parts(on: read).count == 1, "\(text)")
      #expect(text.contains("is finished: the repository is read whole"), "\(text)")
      #expect(text.contains("came to name its files after it"), "\(text)")
    }
  }

  /// The timer's run gives its parts to the reviewer that it names and to no other, at once, though that one comes last in the
  /// file, and after a range that is due. The turn that ends the last part says that it is finished, and how many points the
  /// turns raised together.
  @Test func theTimersRunGivesTheBaselineToItsReviewerAlone() throws {
    try withRangesBegun(notReviewing: []) { reviewed, _ in
      try reviewed.add(reviewer: "other", atOnce: 1)
      let read = try reviewed.pushed(["a.txt": large, "b.txt": large], "More", daysAgo: 3)
      let (end, text) = try reviewed.baseline(by: "other")
      try #require(end == .exited(0), "\(text)")
      let byHand = try reviewed.review("range", "--reviewer", "fake", by: findsNothing)
      try #require(byHand.end == .exited(0), "\(byHand.text)")
      let none = try reviewed.review("range", "--reviewer", "fake", by: readsItsPart)
      #expect(none.end == .exited(0), "\(none.text)")
      #expect(
        none.text.contains(
          "as each that is open is of the baseline of other alone, and asked was fake"),
        "\(none.text)")
      let another = try reviewed.review(
        "one", "--reviewer", "fake", "part", "./", read, "1-of-2", by: readsItsPart)
      #expect(another.end == .exited(79), "\(another.text)")
      #expect(
        another.text.contains("is of the baseline of other, who alone reads its parts"),
        "\(another.text)")
      #expect(try reviewed.lines(of: "order") == [])

      let raised = try reviewed.review("range", by: raisesOnePoint())
      #expect(raised.end == .exited(0), "\(raised.text)")
      let tip = try reviewed.pushed(["app/c.txt": "d\n"], "The app", daysAgo: 2)
      let run = try reviewed.waiting(by: readsItsPart)
      #expect(run.end == .exited(0), "\(run.text)")
      #expect(try reviewed.lines(of: "order") == ["range", "other"], "\(run.text)")
      #expect(
        run.text.contains(
          "the baseline of other at \(read.prefix(12)) reads the repository whole as it stood there: 1 of 2 parts open, each "
            + "other's alone"), "\(run.text)")
      #expect(
        run.text.contains(
          "1 open part of paths that are read whole, of which baselines have 1 for other alone"),
        "\(run.text)")
      #expect(
        run.text.contains(
          "the baseline of other at \(read.prefix(12)) is finished: the repository is read whole as it stood there, and its "
            + "turns raised 1 point together"), "\(run.text)")
      #expect(try reviewed.noted(on: tip).count == 1, "\(run.text)")
      #expect(
        try reviewed.parts(on: read, by: "other")
          == [1, 0].enumerated().map {
            "other a-model read-part-\($0.offset + 1)-of-2 ./ \(read) \($0.element)"
          })
      let after = try reviewed.baseline()
      #expect(after.text.contains("stands, with 0 of its parts open"), "\(after.text)")
    }
  }

  /// The prompt says what the read is, and nothing of paths that were not reviewed or of commits passed over, whose patches it is
  /// not given; and the finding says that the repository was read whole.
  @Test func theReviewerOfABaselineIsToldWhatItReads() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      _ = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      try #require(try reviewed.review("range").end == .exited(0))
      let read = try reviewed.pushed(
        ["one-gate.json": describedGate(notReviewing: []), "it.png": "\u{0}"], "The port is opened")
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      try #require(try reviewed.baseline().end == .exited(0))
      let (end, text) = try reviewed.review(
        "one", "--reviewer", "fake", "part", "./", read, "1-of-1",
        by: "\(readsItsPart.replacing("echo 'Points raised: 0'", with: ""))\n\(raisesOnePoint())")
      #expect(end == .exited(0), "\(text)")
      #expect(
        text.contains("is finished: the repository is read whole as it stood there"), "\(text)")
      #expect(try reviewed.lines(of: "given") == ["files.txt"])
      #expect(try reviewed.lines(of: "files").contains("port/a.txt"))
      #expect(try !reviewed.lines(of: "files").contains("it.png"))
      let prompt = try #require(try reviewed.promptGiven())
      #expect(
        prompt.contains(
          "So the whole repository is read once, as it stands at \(read), in 1 part. Yours is part 1: "
        ),
        "\(prompt)")
      for word in ["not-reviewed", "/review/part/commits", "passed over", "entry"] {
        #expect(!prompt.contains(word), "\(word): \(prompt)")
      }
      let id = try #require(try reviewed.idsOfTheFindings().first, "\(text)")
      let finding = try reviewed.ofTheFindings("show", "main:\(id).md")
      #expect(finding.contains("\nkind: path\n"), "\(finding)")
      #expect(
        finding.contains(
          "of kite, which was read whole, once, as it stood at \(read): of part 1 of 1"),
        "\(finding)")
      #expect(!finding.contains("reviewed again"), "\(finding)")
    }
  }

  /// A turn that left a file has it again alone, a day later or by hand, and the third is told to the repository's session.
  @Test func aTurnOfABaselineThatWasCutShortIsHadAsAPathsIs() throws {
    try withRangesBegun(notReviewing: []) { reviewed, read in
      try #require(try reviewed.baseline().end == .exited(0))
      for turn in 1...3 {
        let ran = try reviewed.review("range", by: raisesOnePoint(notReading: "README.md"))
        #expect(ran.end == .exited(1), "\(ran.text)")
        #expect(try reviewed.lines(of: "files").count == (turn == 1 ? 4 : 1), "\(ran.text)")
        #expect(try reviewed.lines(of: "told").isEmpty == (turn < 3), "\(ran.text)")
        try FileManager.default.removeItem(atPath: "\(reviewed.home)/files")
        let waited = try reviewed.waiting(by: readsItsPart)
        #expect(waited.end == .exited(0), "\(waited.text)")
        #expect(try reviewed.lines(of: "files") == [], "\(waited.text)")
      }
      let told = try reviewed.lines(of: "told").joined(separator: "\n")
      #expect(told.contains("Part 1 of 1 of the baseline of kite, which is read whole"), "\(told)")
      #expect(told.contains("- README.md"), "\(told)")
      let spent = try reviewed.review("range", by: "echo 'QUOTA SPENT'; exit 1")
      #expect(spent.end == .exited(0), "\(spent.text)")
      #expect(try reviewed.parts(on: read).count == 3, "\(spent.text)")
      let last = try reviewed.review("range", by: readsItsPart)
      #expect(last.end == .exited(0), "\(last.text)")
      #expect(last.text.contains("its turns raised 3 points together"), "\(last.text)")
    }
  }
#endif
