import Foundation
import OneGate
import OneGateFixtures
import Testing

// Whole runs of one-gate review waiting with several reviews under way at once, by the stand-ins of ReviewedRepository.

#if os(Linux)
  /// Shell that goes on once `condition` holds, and has the review fail where it does not within a minute.
  func until(_ condition: String) -> String {
    let told = condition.unicodeScalars.split(separator: "\"", omittingEmptySubsequences: false)
      .map(String.init).joined(separator: "'")
    return """
      tries=0
      until \(condition); do
        tries=$((tries + 1)); [ $tries -lt 1200 ] || { echo "waited a minute for: \(told)"; exit 7; }
        sleep 0.05
      done
      """
  }

  /// `fake` has two reviews at once and `other` one: both repositories are with `fake` while one is with `other` too, which
  /// has the second only once its first has ended; and each line a review says names its reviewer and its repository.
  @Test func theReviewsOfARunAreUnderWaySideBySide() throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "fake", atOnce: 2)
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      let older = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let newer = try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2)
      let (end, text) = try kite.waiting(
        by: """
          mkdir -p "$home/begun"; echo "$who $of" >>"$home/order"; touch "$home/begun/$who-$of"
          if [ "$who-$of" != other-reed ]; then
            \(until("[ -f \"$home/begun/fake-kite\" ] && [ -f \"$home/begun/fake-reed\" ] && [ -f \"$home/begun/other-kite\" ]"))
            [ ! -f "$home/begun/other-reed" ] || touch "$home/too-many"
          fi
          echo "$who $of ended" >>"$home/order"
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(0), "\(text)")
      for (repository, commit) in [(kite, older), (reed, newer)] {
        for reviewer in ["fake", "other"] {
          #expect(
            try repository.noted(on: commit, by: reviewer).last?.hasSuffix(" 0") == true,
            "\(reviewer): \(text)")
        }
      }
      let order = try kite.lines(of: "order")
      let begun = try #require(order.firstIndex(of: "other reed"), "\(order)")
      #expect(order.firstIndex(of: "other kite ended").map { $0 < begun } == true, "\(order)")
      #expect(!FileManager.default.fileExists(atPath: "\(kite.home)/too-many"), "\(order)")
      let sandboxes = text.split(separator: "\n").filter { $0.contains(" in the sandbox ") }
      #expect(sandboxes.count == 4, "\(text)")
      for (reviewer, repository) in [
        ("fake", "kite"), ("fake", "reed"), ("other", "kite"), ("other", "reed"),
      ] {
        let begins = "one-gate review: \(repository) by \(reviewer): "
        #expect(sandboxes.count { $0.hasPrefix(begins) } == 1, "\(text)")
      }
      #expect(text.contains("fake: ranges 2; other: ranges 2 ("), "\(text)")
    }
  }

  /// A reviewer whose quota is spent, or whose review fails, while another reviews leaves that one its reviews, the one under
  /// way and those after it.
  @Test(arguments: ["echo 'QUOTA SPENT'; exit 1", "exit 3"])
  func theEndOfOneReviewersReviewLeavesTheOtherIts(script: String) throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      let older = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let newer = try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2)
      let (end, text) = try kite.waiting(
        by: """
          if [ "$who" = other ]; then touch "$home/ended"; \(script); fi
          \(until("[ -f \"$home/ended\" ]"))
          echo 'Points raised: 0'
          """)
      #expect(try kite.noted(on: older).last?.hasSuffix(" 0") == true, "\(text)")
      #expect(try reed.noted(on: newer).last?.hasSuffix(" 0") == true, "\(text)")
      if script == "exit 3" {
        #expect(end == .exited(1), "\(text)")
        #expect(
          text.contains("failed: \(kite.checkout) by other, \(reed.checkout) by other, each said"),
          "\(text)")
      } else {
        #expect(end == .exited(0), "\(text)")
        #expect(try kite.noted(on: older, by: "other") == [], "\(text)")
        #expect(text.contains("other: ranges 1, and its quota is spent"), "\(text)")
      }
    }
  }

  /// Both reviewers read a plan at once, before the range that is due; the failure of the first is noted once the second has
  /// answered, and is no reason to review the plan again in the run.
  @Test func aPlanIsReadByEachReviewerAtOnceAndAFailureNotedOnceBothAnswered() throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      let plan = try kite.pushed(["plans/a.md": "# A plan\n"], "A plan", daysAgo: 2)
      let (end, text) = try kite.waiting(
        by: """
          if [ -n "$copy" ]; then echo "$who range" >>"$home/order"; echo 'Points raised: 0'; exit 0; fi
          echo "$who plan" >>"$home/order"; touch "$home/$who"
          \(until("[ -f \"$home/fake\" ] && [ -f \"$home/other\" ]"))
          [ "$who" = other ] || { touch "$home/failed"; exit 3; }
          \(until("[ -f \"$home/failed\" ]"))
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(1), "\(text)")
      let last = try #require(text.range(of: "other ended, its answer"), "\(text)")
      let noted = try #require(
        text.range(of: "noted on origin's refs/notes/commit-review/fake: fake a-model plan"),
        "\(text)")
      #expect(last.lowerBound < noted.lowerBound, "\(text)")
      let order = try kite.lines(of: "order")
      #expect(order.count { $0.hasSuffix(" plan") } == 2, "\(order)")
      #expect(order.prefix(2).allSatisfy { $0.hasSuffix(" plan") }, "\(order)")
      #expect(
        try kite.noted(on: plan).contains { $0.contains(" plan ") && $0.contains(" failed: ") },
        "\(text)")
      #expect(try kite.noted(on: plan, by: "other").contains { $0.contains(" plan ") }, "\(text)")
      #expect(text.contains("the gate lets the work on plans/a.md through"), "\(text)")
    }
  }

  /// A review whose end cannot be noted is said and is not made again and again by the same run, but a day later; and with
  /// nothing else under way that run ends, refused.
  @Test func aReviewWhoseEndIsNotNotedIsMadeOnceInARun() throws {
    try withAReviewedRepository { kite in
      try #require(try kite.review("range").end == .exited(0))
      let tip = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 2)
      let hook = "\(kite.folder)/kite.git/hooks/pre-receive"
      try write(["kite.git/hooks/pre-receive": "#!/bin/sh\nexit 1\n"], in: kite.folder)
      try makeExecutable(hook)
      let (end, text) = try kite.waiting(by: "echo 'Points raised: 0'")
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains(
          "the review's end is not on origin, so it is tried again in 1440 minutes, or by the next run"
        ), "\(text)")
      #expect(text.contains("fake: ranges 1"), "\(text)")
      #expect(try kite.noted(on: tip) == [], "\(text)")
    }
  }

  /// Answers nothing and heeds no signal, nor does what it starts.
  private let hangs = "trap '' TERM; while :; do sleep 1; done"

  /// A reviewer that hangs is ended at its review's bound, and that is noted as a failure like any other, while the other
  /// reviewer goes on from its first review to its next.
  @Test func aReviewerThatHangsEndsAtItsBoundAndTheOtherGoesOn() throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      let older = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let newer = try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2)
      let (end, text) = try kite.started(
        [try besideTheTests("interrupted-gate"), "reviews-waiting", kite.folder, "20", "900"],
        by: """
          if [ "$who-$of" = other-kite ]; then touch "$home/hangs"; \(hangs); fi
          \(until("[ -f \"$home/hangs\" ]"))
          echo "$who $of" >>"$home/order"
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(1), "\(text)")
      let noted = try kite.noted(on: older, by: "other").last ?? ""
      #expect(noted.contains(" failed at "), "\(text)")
      #expect(
        noted.hasSuffix(
          ": OneGate ended the review at its bound of 0 minutes, before the range was read whole"),
        "\(noted)")
      for (repository, commit) in [(kite, older), (reed, newer)] {
        #expect(try repository.noted(on: commit).last?.hasSuffix(" 0") == true, "\(text)")
      }
      #expect(try reed.noted(on: newer, by: "other").last?.hasSuffix(" 0") == true, "\(text)")
      #expect(
        try kite.lines(of: "order") == ["fake kite", "fake reed", "other reed"], "\(text)")
    }
  }

  /// The run's reviews wait each for a lock of its own, and none of those waits is where the run is: a signal's lines name what
  /// the thread does that runs the command, though one review waited last, and one goes on.
  @Test func aSignalsLastLineNamesNoWaitOfOneReview() throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      _ = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      let (_, text) = try kite.started(
        [
          "bash", "-c",
          """
          locks="$HOME/.cache/onegate/locks"; mkdir -p "$locks"
          exec 9>"$locks/review-fake@kite.lock" && flock 9 || exit
          "$@" >"$HOME/said" 2>&1 9>&- & pid=$!
          until [ -f "$HOME/begun" ] && grep -q "waiting for the reviews of kite by fake" "$HOME/said"; do
            kill -0 $pid && [ $SECONDS -lt 60 ] || break; sleep 0.05
          done
          kill -TERM $pid; wait $pid; cat "$HOME/said"
          """, "bash", try besideTheTests("one-gate"), "review", "waiting", "--each", kite.folder,
        ], by: "touch \"$home/begun\"; sleep 900")
      let last = try #require(text.split(separator: "\n").last, "\(text)")
      #expect(last.contains("gate: ended by SIGTERM, exit status 143, "), "\(text)")
      #expect(last.contains(" s into the reviews of what waits. Ended: "), "\(last)")
    }
  }

  /// The temporary folder of a run is one for all its reviews, stands until the last has ended, and is gone with the run and
  /// all that they made in it.
  @Test func theTemporaryFolderOfARunStandsForEachReviewAndIsGoneAfter() throws {
    try withAReviewedRepository { kite in
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      _ = try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3)
      _ = try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2)
      let (end, text) = try kite.waiting(
        by: """
          cd "$TMPDIR" && pwd -P >>"$home/folders" && touch "left-by-$of"
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(0), "\(text)")
      let folders = try kite.lines(of: "folders")
      try #require(folders.count == 2, "\(text)")
      #expect(folders[0] == folders[1])
      #expect(folders[0].contains("/og-"), "\(folders)")
      #expect(!FileManager.default.fileExists(atPath: folders[0]), "\(text)")
    }
  }

  /// A stop of the run (SIGTERM, as a service's) with two reviews under way, one of which heeds no signal: both sandboxes are
  /// stopped, no note and no finding is written, no folder stays, nothing more begins, and the run has ended within a minute.
  @Test func aStopEndsEveryReviewUnderWayAndLeavesNothing() throws {
    try withAReviewedRepository { kite in
      try kite.add(reviewer: "other", atOnce: 1)
      try #require(try kite.review("range").end == .exited(0))
      let reed = try kite.another("reed")
      let tips = [
        try kite.pushed(["kite.txt": "a kite\n"], "Add a kite", daysAgo: 3),
        try reed.pushed(["reed.txt": "a reed\n"], "Add a reed", daysAgo: 2),
      ]
      let findings = try kite.ofTheFindings("rev-parse", "main")
      let (end, text) = try kite.started(
        [
          "bash", "-c",
          """
          "$@" & pid=$!
          until [ -f "$HOME/begun-fake" ] && [ -f "$HOME/begun-other" ] || ! kill -0 $pid; do sleep 0.05; done
          SECONDS=0; kill -TERM $pid; wait $pid; echo "ended with $? within a minute: $((SECONDS < 60))"
          """, "bash", try besideTheTests("one-gate"), "review", "waiting", "--each", kite.folder,
        ],
        by: """
          echo "# A point" >"$found/1.md"; echo $$ >>"$home/processes"; touch "$home/begun-$who"
          [ "$who" = other ] || { sleep 900; exit; }
          \(hangs)
          """)
      #expect(end == .exited(0), "\(text)")
      #expect(
        text.split(separator: "\n").last == "ended with 143 within a minute: 1", "\(text)")
      #expect(Set(try kite.lines(of: "stopped")).count >= 2, "\(text)")
      let processes = try kite.lines(of: "processes").compactMap { Int32($0) }
      #expect(processes.count == 2, "\(text)")
      for process in processes { #expect(kill(process, 0) == -1, "\(process): \(text)") }
      for reviewer in ["fake", "other"] {
        #expect(try kite.noted(on: tips[0], by: reviewer) == [], "\(text)")
        #expect(try reed.noted(on: tips[1], by: reviewer) == [], "\(text)")
      }
      #expect(try kite.ofTheFindings("rev-parse", "main") == findings)
      let running = "\(kite.home)/.cache/one-gate/reviews/.running"
      #expect(try FileManager.default.contentsOfDirectory(atPath: running) == [], "\(text)")
    }
  }
#endif
