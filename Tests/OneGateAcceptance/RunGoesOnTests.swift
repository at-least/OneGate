import Foundation
import OneGate
import OneGateFixtures
import Testing

// How long one run of one-gate review waiting goes on, and what it takes up on its way, by the stand-ins of
// ReviewedRepository.

#if os(Linux)
  /// `work` is given two repositories whose ranges are due, that of kite first, and the tip of each, for `fake` and the
  /// `others`, each with one review at once.
  private func withTwoDue(
    for others: [String] = [],
    _ work: (
      _ kite: ReviewedRepository, _ reed: ReviewedRepository, _ tips: (kite: String, reed: String)
    ) throws -> Void
  ) throws {
    try withAReviewedRepository { kite in
      for other in others { try kite.add(reviewer: other, atOnce: 1) }
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      let older = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let newer = try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2)
      try work(kite, reed, (older, newer))
    }
  }

  /// One run goes on from a review to the next, and a plan that is pushed meanwhile has the next free place, before the range
  /// that was due all along.
  @Test func aPlanPushedDuringARunComesBeforeTheRangeThatIsDue() throws {
    try withTwoDue { kite, reed, _ in
      let plan = try reed.committed(["plans/a.md": "# A plan\n"], "A plan")
      let (end, text) = try kite.waiting(
        by: """
          echo "$of ${copy:+range}" >>"$home/order"
          [ "$of" != kite ] || git -C "\(reed.checkout)" push --quiet origin main
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(0), "\(text)")
      #expect(try kite.lines(of: "order") == ["kite range", "reed ", "reed range"], "\(text)")
      #expect(try reed.noted(on: plan).contains { $0.contains(" plan ") }, "\(text)")
      #expect(text.contains("fake: plans 1, ranges 2 ("), "\(text)")
    }
  }

  /// A look does not wait for an end alone: a plan pushed while one long review is under way is read beside it.
  @Test func aPlanPushedWhileALongReviewGoesOnFindsTheFreePlace() throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "fake", atOnce: 2)
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      _ = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let plan = try reed.committed(["plans/a.md": "# A plan\n"], "A plan")
      let (end, text) = try kite.started(
        [try besideTheTests("interrupted-gate"), "reviews-waiting", kite.folder, "900", "1"],
        by: """
          if [ -n "$copy" ]; then
            git -C "\(reed.checkout)" push --quiet origin main
            \(until("[ -f \"$home/read\" ]"))
          else touch "$home/read"
          fi
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(0), "\(text)")
      #expect(try reed.noted(on: plan).contains { $0.contains(" plan ") }, "\(text)")
    }
  }

  /// The machine's file counts as it stands at each look: more places are taken once it gives them.
  @Test func theMachinesFileIsReadAnewAtEachLook() throws {
    try withTwoDue { kite, reed, tips in
      let hay = try kite.another("hay")
      let last = try hay.pushed(["hay.txt": "hay\n"], "Add hay", daysAgo: 2)
      try kite.machine(with: "fake", atOnce: 2).write(
        to: URL(fileURLWithPath: "\(kite.home)/two.json"))
      let (end, text) = try kite.waiting(
        by: """
          touch "$home/begun-$of"
          if [ "$of" = kite ]; then cp "$home/two.json" "$home/\(machineFile)"
          else
            \(until("[ -f \"$home/begun-reed\" ] && [ -f \"$home/begun-hay\" ]"))
          fi
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(0), "\(text)")
      #expect(try reed.noted(on: tips.reed).last?.hasSuffix(" 0") == true, "\(text)")
      #expect(try hay.noted(on: last).last?.hasSuffix(" 0") == true, "\(text)")
    }
  }

  /// A machine's file that is refused by then has nothing more begin; what is under way ends as ever, and is noted, and the
  /// run is refused with it.
  @Test func aMachinesFileThatIsRefusedDuringARunHasNothingMoreBegin() throws {
    try withTwoDue(for: ["other"]) { kite, reed, tips in
      let (end, text) = try kite.started(
        // what it says is read by a reviewer too, which goes on once the file was refused
        [
          "bash", "-c",
          "\"$@\" >\"$HOME/said\" 2>&1; status=$?; cat \"$HOME/said\"; exit $status", "bash",
          try besideTheTests("one-gate"), "review", "waiting", "--each", kite.folder,
        ],
        by: """
          echo "$who $of" >>"$home/order"
          if [ "$who" = fake ]; then
            \(until("[ -f \"$home/other\" ]"))
            echo '{"findings": 3}' >"$home/\(machineFile)"
          else
            touch "$home/other"
            \(until("grep -q 'nothing more is begun' \"$home/said\""))
          fi
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(1), "\(text)")
      #expect(try kite.lines(of: "order").sorted() == ["fake kite", "other kite"], "\(text)")
      #expect(try kite.noted(on: tips.kite).last?.hasSuffix(" 0") == true, "\(text)")
      #expect(try kite.noted(on: tips.kite, by: "other").last?.hasSuffix(" 0") == true, "\(text)")
      #expect(try reed.noted(on: tips.reed) == [], "\(text)")
      #expect(
        text.split(separator: "\n").last?.contains("nothing more was begun, as ") == true, "\(text)"
      )
      #expect(text.contains("'s findings is no address"), "\(text)")
    }
  }

  /// A new version is given the program's name, a link, while a run goes on: the run begins nothing more, says so and ends well,
  /// so that the timer starts the new one. The same bytes at another place are no other version.
  @Test(arguments: [true, false])
  func aRunEndsWellOnceItsProgramIsAnotherVersion(isAnother: Bool) throws {
    try withTwoDue { kite, reed, tips in
      let program = "\(kite.home)/bin/one-gate"
      let own = try besideTheTests("one-gate")
      try FileManager.default.createSymbolicLink(atPath: program, withDestinationPath: own)
      let (end, text) = try kite.started(
        [program, "review", "waiting", "--each", kite.folder],
        by: """
          if [ "$of" = kite ]; then
            \(isAnother ? "echo another >\"$home/new\"" : "cp \"\(own)\" \"$home/new\"")
            ln -sfn "$home/new" "\(program)"
          fi
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(0), "\(text)")
      #expect(try kite.noted(on: tips.kite).last?.hasSuffix(" 0") == true, "\(text)")
      #expect(try reed.noted(on: tips.reed).isEmpty == isAnother, "\(text)")
      #expect(
        text.contains("\(program), the program this run was started by, is another version now")
          == isAnother, "\(text)")
    }
  }

  /// How far each reviewer is behind is said as the run begins, after each end and as the last lines, which are all that a run
  /// with nothing left has to say of it.
  @Test func aRunSaysHowFarEachReviewerIsBehind() throws {
    try withTwoDue { kite, _, _ in
      _ = try kite.pushed(["kite.txt": "a red kite\n"], "Paint the kite", daysAgo: 3)
      let (end, text) = try kite.waiting(by: "echo 'Points raised: 0'")
      #expect(end == .exited(0), "\(text)")
      let said = text.split(separator: "\n").map(String.init)
      let behind = said.filter { $0.contains("is behind by") }
      try #require(behind.count == 3, "\(text)")
      #expect(
        behind[0].hasPrefix(
          "one-gate review: fake is behind by 3 commits of 2 repositories, the oldest from "),
        "\(text)")
      #expect(
        behind[0].hasSuffix(
          "; 1 of 1 places taken; a range is due and no place is free: \"at-once\" in the machine's file is what bounds it"
        ),
        "\(text)")
      #expect(
        behind[1].hasPrefix(
          "one-gate review: fake is behind by 1 commits of 1 repositories, the oldest from "),
        "\(text)")
      #expect(behind[1].hasSuffix("; 1 of 1 places taken"), "\(text)")
      #expect(said.last == "one-gate review: fake is behind by nothing", "\(text)")
      let nothing = try kite.waiting()
      #expect(nothing.end == .exited(0), "\(nothing.text)")
      let lines = nothing.text.split(separator: "\n").map(String.init)
      #expect(lines.count == 5, "\(nothing.text)")
      #expect(
        lines.suffix(2).first?.hasPrefix(
          "one-gate review: 3 clones looked at 1 time; fake: nothing begun (") == true,
        "\(nothing.text)")
      #expect(lines.last == "one-gate review: fake is behind by nothing", "\(nothing.text)")
    }
  }
#endif
