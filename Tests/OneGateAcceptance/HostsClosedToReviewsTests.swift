import Foundation
import OneGate
import OneGateFixtures
import Testing

#if os(Linux)
  private let gateThatCloses = describedGate(notReviewing: [], closing: ["api.example.com"])

  /// What a reviewer does that finds nothing, once it has kept the file of hosts that its sandbox is given.
  private let keepsTheHosts = "[ -z \"$hosts\" ] || cp \"$hosts\" \"$home/hosts\"; \(nothingFound)"

  extension OneToBeMade {
    /// `one-gate review one` for it.
    fileprivate func made(by script: String) throws -> (end: End, text: String) {
      try reviewed.started(
        [try besideTheTests("one-gate"), "review", "one", "--reviewer", "fake"] + words, by: script)
    }
  }

  /// The commit that is reviewed closes no host, and the default branch does since: each review of any kind goes by that one,
  /// as a commit could else open a host for its own review. The sandbox is given the file, and the reviewer the words.
  @Test(arguments: KindOfReview.allCases)
  func aReviewIsClosedToTheHostsOfTheDefaultBranch(kind: KindOfReview) throws {
    try withOne(kind) { one in
      _ = try one.reviewed.pushed(["one-gate.json": gateThatCloses], "A host is closed")
      let (end, text) = try one.made(by: keepsTheHosts)
      #expect(end == .exited(0), "\(text)")
      let hosts = try one.reviewed.lines(of: "hosts")
      #expect(
        hosts.suffix(2) == [
          "0.0.0.0 api.example.com api.example.com.", ":: api.example.com api.example.com.",
        ], "\(hosts)\n\(text)")
      let machines = try String(contentsOfFile: "/etc/hosts", encoding: .utf8)
        .split(separator: "\n").map(String.init)
      #expect(Array(hosts.dropLast(2)) == machines)
      let prompt = try #require(try one.reviewed.promptGiven(), "\(text)")
      #expect(
        prompt.contains(
          "\n\nThese hosts are closed to every review of this repository, by \"hosts-closed-to-reviews\" of one-gate.json on "
            + "its default branch: api.example.com. "), "\(prompt)")
      #expect(
        text.contains("one-gate review: closed to this review are the hosts api.example.com, by"),
        "\(text)")
    }
  }

  /// A repository with no list has the machine's own file in the sandbox, and nothing is said of hosts.
  @Test(arguments: KindOfReview.allCases)
  func aReviewOfARepositoryWithNoListIsAsItWas(kind: KindOfReview) throws {
    try withOne(kind) { one in
      let (end, text) = try one.made(by: keepsTheHosts)
      #expect(end == .exited(0), "\(text)")
      #expect(try one.reviewed.lines(of: "hosts") == [], "\(text)")
      let prompt = try #require(try one.reviewed.promptGiven(), "\(text)")
      #expect(!prompt.contains("closed to"), "\(prompt)")
      #expect(!text.contains("closed to"), "\(text)")
    }
  }

  /// Where the default branch does not say which hosts are closed no reviewer is started, and nothing is noted of what was to be
  /// reviewed, which has no fault: once the file is mended, the same review is made.
  @Test(
    arguments: KindOfReview.allCases,
    [
      (
        gateThatCloses.replacing("api.example.com", with: "*.example.com"),
        "names \"*.example.com\", and the file by which"
      ),
      (gateThatCloses.replacing("\"parts\"", with: "parts"), "one-gate.json:"),
    ])
  func aReviewIsNotBegunWhileTheDefaultBranchDoesNotSayWhichHostsAreClosed(
    kind: KindOfReview, wrong: (gate: String, said: String)
  ) throws {
    try withOne(kind) { one in
      _ = try one.reviewed.pushed(["one-gate.json": wrong.gate], "It is written wrong")
      let (end, text) = try one.made(by: nothingFound)
      #expect(end == .exited(77), "\(text)")
      #expect(text.contains("so none is begun, as one-gate.json of refs/remotes/origin/main at "))
      #expect(text.contains(wrong.said), "\(text)")
      #expect(try one.reviewed.lines(of: "read") == [], "\(text)")
      #expect(try one.noted() == [], "\(text)")
      #expect(try one.reviewed.idsOfTheFindings() == [], "\(text)")
      _ = try one.reviewed.pushed(["one-gate.json": gateThatCloses], "It is mended")
      let mended = try one.made(by: nothingFound)
      #expect(mended.end == .exited(0), "\(mended.text)")
    }
  }

  /// The reviewers of a plan have their turns one after another, each for up to an hour: a host that is closed while the first
  /// reads is closed to the second.
  @Test func aHostThatIsClosedDuringOneReviewersTurnIsClosedToTheNext() throws {
    try withOne(.plan) { one in
      let reviewed = one.reviewed
      try reviewed.add(reviewer: "second", atOnce: 1)
      let elsewhere = "\(reviewed.folder)/elsewhere"
      try git(["clone", "--quiet", "\(reviewed.folder)/kite.git", elsewhere], in: reviewed.folder)
      try write(["one-gate.json": gateThatCloses], in: elsewhere)
      try commit("A host is closed", in: elsewhere)
      let (end, text) = try reviewed.review(
        "plan", one.commit,
        by: """
          cp "${hosts:-/dev/null}" "$home/hosts-of-$who"
          [ "$who" != fake ] || git -C "\(elsewhere)" push --quiet origin HEAD:main || exit 9
          echo 'Points raised: 0'
          """)
      #expect(end == .exited(0), "\(text)")
      #expect(try reviewed.lines(of: "hosts-of-fake") == [], "\(text)")
      #expect(
        try reviewed.lines(of: "hosts-of-second").last == ":: api.example.com api.example.com.",
        "\(text)")
    }
  }

  /// The timer's run says so and fails, and tries it again as whatever came before a reviewer was started.
  @Test func aTimersRunBeginsNoReviewWhileTheListIsWrittenWrong() throws {
    try withOne(.range, daysAgo: 2) { one in
      _ = try one.reviewed.pushed(
        ["one-gate.json": gateThatCloses.replacing("api.example.com", with: "localhost")],
        "It is written wrong", daysAgo: 2)
      let (end, text) = try one.reviewed.waiting(by: nothingFound)
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains(
          "which is the sandbox itself, where a review's tests start servers of their own"),
        "\(text)")
      #expect(text.contains("; no reviewer was started, so it is tried again in "), "\(text)")
      #expect(try one.reviewed.lines(of: "read") == [], "\(text)")
      #expect(try one.reviewed.idsOfTheFindings() == [], "\(text)")
    }
  }
#endif
