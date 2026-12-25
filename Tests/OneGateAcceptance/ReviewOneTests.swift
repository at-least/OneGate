import Foundation
import OneGate
import OneGateFixtures
import Testing

#if os(Linux)
  /// The kinds of review that `one-gate review one` names, each by the first of its words.
  private enum Kind: String, CaseIterable, CustomTestStringConvertible {
    case range
    case plan
    case part

    var testDescription: String { rawValue }
  }

  /// One review that is still to be made by `fake`.
  private struct OneToBeMade {
    let reviewed: ReviewedRepository
    let kind: Kind
    /// Its words after the reviewer's name.
    let words: [String]
    /// The commit that its end is noted on.
    let commit: String
    /// What the reviewer's line of it begins with, up to how it ended.
    let line: String

    /// `one-gate review one` for it, with `script` as what its reviewer does.
    func made(by script: String = "exit 9") throws -> Ran {
      try reviewed.one(["--reviewer", "fake"] + words, by: script)
    }

    /// The reviewer's lines of this very review, as origin has them.
    func noted() throws -> [String] {
      try reviewed.noted(on: commit).filter { $0.hasPrefix(line) }
    }

    /// A script by which another machine has its line of this review on origin, ended as `end`, while this one's runs.
    func anothers(_ end: String) -> String {
      "git --git-dir \"\(reviewed.folder)/kite.git\" -c user.name=other -c user.email=other@example.com notes "
        + "--ref refs/notes/commit-review/fake append --message \"\(line)\(end)\" \(commit)"
    }

    /// One in the same repository as its clone `clone` sees it.
    func `in`(_ clone: String) -> OneToBeMade {
      OneToBeMade(
        reviewed: ReviewedRepository(
          checkout: clone, home: reviewed.home, environment: reviewed.environment),
        kind: kind, words: words, commit: commit, line: line)
    }
  }

  /// A run of `one-gate review one`, with what it said.
  private struct Ran {
    let end: End
    let text: String

    var last: String { text.split(separator: "\n").last.map(String.init) ?? "" }

    /// Whether it ended with `status`, and its last line says so.
    func ended(_ status: Int32) -> Bool {
      end == .exited(status) && last.hasPrefix("one-gate review: ")
        && last.hasSuffix(" (exit status \(status))")
    }
  }

  extension ReviewedRepository {
    fileprivate func one(_ words: [String], by reviewer: String = "exit 9") throws -> Ran {
      let ran = try started(
        [try besideTheTests("one-gate"), "review", "one"] + words, by: reviewer)
      return Ran(end: ran.end, text: ran.text)
    }

    fileprivate func change(theMachinesFile old: String, to new: String) throws {
      let file = "\(home)/\(machineFile)"
      let text = try String(contentsOfFile: file, encoding: .utf8)
      try #require(text.contains(old))
      try write([machineFile: text.replacing(old, with: new)], in: home)
    }

    /// A git before the machine's own, which runs `script` where its words hold `words`.
    fileprivate func gitThatRuns(_ script: String, where words: String) throws {
      let git = try answer(["sh", "-c", "command -v git"], in: home)
      try write(
        [
          "bin/git": """
          #!/bin/sh
          git=\(git.trimmingCharacters(in: .newlines))
          case " $* " in *\(words)*) \(script) ;; esac
          exec "$git" "$@"

          """
        ], in: home)
      try makeExecutable("\(home)/bin/git")
    }

    /// Whether the session was told anything.
    fileprivate func wasTold() -> Bool {
      FileManager.default.fileExists(atPath: "\(home)/told")
    }
  }

  private let port = (path: "port/", why: "the port stands still")

  /// `work` is given a review of `kind` that is still to be made.
  private func withOne(_ kind: Kind, _ work: (OneToBeMade) throws -> Void) throws {
    switch kind {
    case .plan:
      try withAReviewedRepository { reviewed in
        let commit = try reviewed.pushed(["plans/a.md": "# A plan\n"], "A plan")
        try work(
          OneToBeMade(
            reviewed: reviewed, kind: kind, words: ["plan", commit], commit: commit,
            line: "fake a-model plan \(commit)^..\(commit) "))
      }
    case .range:
      try withRangesBegun(notReviewing: []) { reviewed, start in
        let tip = try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite")
        try work(
          OneToBeMade(
            reviewed: reviewed, kind: kind, words: ["range", "\(start)..\(tip)"], commit: tip,
            line: "fake a-model range \(start)..\(tip) "))
      }
    case .part:
      try withRangesBegun(notReviewing: [port]) { reviewed, _ in
        let opened = try reviewed.pushed(
          ["one-gate.json": describedGate(notReviewing: [])], "The port is opened")
        let range = try reviewed.review("range", by: findsNothing)
        try #require(range.end == .exited(0), "\(range.text)")
        try work(
          OneToBeMade(
            reviewed: reviewed, kind: kind, words: ["part", "port/", opened, "1-of-1"],
            commit: opened, line: "fake a-model read-part-1-of-1 port/ \(opened) "))
      }
    }
  }

  /// What a reviewer of any kind does that finds nothing, once it has counted itself in the home's file `read`.
  private let nothingFound = """
    echo read >>"$home/read"; printf %s "$last" >"$home/prompt"
    echo 'Not read: none'; echo 'Points raised: 0'
    """

  /// The same with one point, which a plan's answer holds and another's folder.
  private let onePointFound = """
    echo read >>"$home/read"
    if [ -n "$found" ]; then printf '# It breaks\\n\\nWhere: kite.txt\\n' >"$found/1.md"; else echo '### 1. It breaks'; fi
    echo 'Not read: none'; echo 'Points raised: 1'
    """

  /// Each review that is named is made, though no time has come for it, and its points go where those of the other commands do.
  @Test(arguments: Kind.allCases)
  private func aReviewThatIsNamedIsMadeAndItsEndIsOnOrigin(kind: Kind) throws {
    try withOne(kind) { one in
      let ran = try one.made(by: onePointFound)
      #expect(ran.ended(0), "\(ran.text)")
      #expect(try one.noted() == ["\(one.line)1"], "\(ran.text)")
      #expect(one.reviewed.wasTold() == (kind == .plan), "\(ran.text)")
      #expect(try one.reviewed.idsOfTheFindings().count == (kind == .plan ? 0 : 1), "\(ran.text)")
    }
  }

  /// A review that its reviewer has made, by any command, is not asked for a second time: a plan's too.
  @Test(arguments: Kind.allCases)
  private func aReviewThatWasMadeIsNotMadeASecondTime(kind: Kind) throws {
    try withOne(kind) { one in
      if kind == .plan {
        let byHand = try one.reviewed.review("plan", one.commit, by: nothingFound)
        try #require(byHand.end == .exited(0), "\(byHand.text)")
      } else {
        try #require(try one.made(by: nothingFound).ended(0))
      }
      let ran = try one.made(by: nothingFound)
      #expect(ran.ended(79), "\(ran.text)")
      #expect(try one.reviewed.lines(of: "read").count == 1, "\(ran.text)")
      #expect(try one.noted() == ["\(one.line)0"], "\(ran.text)")
    }
  }

  /// A spent quota is noted nowhere, a plan's neither, as the gate would let the work on it through by that note while another
  /// reviewer has not answered: the review is still to be made.
  @Test(arguments: Kind.allCases)
  private func aSpentQuotaIsSaidByTheStatusAndNotedNowhere(kind: Kind) throws {
    try withOne(kind) { one in
      let ran = try one.made(by: "echo 'QUOTA SPENT'; exit 1")
      #expect(ran.ended(80), "\(ran.text)")
      #expect(try one.noted() == [], "\(ran.text)")
      #expect(try one.reviewed.idsOfTheFindings() == [], "\(ran.text)")
      let again = try one.made(by: nothingFound)
      #expect(again.ended(0), "\(again.text)")
    }
  }

  @Test(arguments: Kind.allCases)
  private func aFailedReviewIsNotedAtOnce(kind: Kind) throws {
    try withOne(kind) { one in
      let ran = try one.made(by: "exit 3")
      #expect(ran.ended(81), "\(ran.text)")
      let noted = try one.noted()
      #expect(noted.count == 1, "\(noted)\n\(ran.text)")
      #expect(noted.first?.contains("failed") == true, "\(noted)\n\(ran.text)")
      #expect(ran.text.contains("the reviewer ended with exit status 3"), "\(ran.text)")
      #expect(!one.reviewed.wasTold(), "\(ran.text)")
    }
  }

  /// Another machine notes the same review while this one's is under way, which finished or failed: whatever this one came to,
  /// a failure too, nothing of it is written, noted or told.
  @Test(
    arguments: Kind.allCases,
    [(others: "0", isFailedHere: false), ("failed", false), ("0", true)])
  private func whatAnotherMachineNotedMeanwhileIsLeftAsItIs(
    kind: Kind, _ ends: (others: String, isFailedHere: Bool)
  ) throws {
    try withOne(kind) { one in
      let others =
        ends.others == "0"
        ? "0" : kind == .plan ? "failed: it broke" : "failed at 2026-12-25T10:00:00+0800: it broke"
      let findings = try one.reviewed.ofTheFindings("rev-parse", "main")
      let ran = try one.made(
        by: "\(one.anothers(others))\n\(ends.isFailedHere ? "exit 3" : onePointFound)")
      #expect(ran.ended(79), "\(ran.text)")
      #expect(try one.noted() == ["\(one.line)\(others)"], "\(ran.text)")
      #expect(try one.reviewed.ofTheFindings("rev-parse", "main") == findings, "\(ran.text)")
      #expect(!one.reviewed.wasTold(), "\(ran.text)")
    }
  }

  /// The other machine's findings and note come between this one's look and its push, which origin refuses for it: the look is
  /// had again before the next push, and nothing of this one stands beside the other's.
  @Test(arguments: Kind.allCases)
  private func whatAnotherMachineNotedBeforeThePushIsLeftAsItIs(kind: Kind) throws {
    try withOne(kind) { one in
      let findings = "\(one.reviewed.folder)/findings"
      let others = """
        if [ ! -e "$0.others" ]; then
          touch "$0.others"
          if [ \(kind.rawValue) != plan ]; then
            (cd "\(findings)" && echo x >others.txt && "$git" add others.txt \
              && "$git" -c user.name=other -c user.email=other@example.com commit --quiet --message others \
              && "$git" push --quiet origin HEAD:main) || exit 9
          fi
          \(one.anothers("0")) || exit 9
        fi
        """
      try one.reviewed.gitThatRuns(
        others, where: kind == .plan ? "' push '" : "'HEAD:refs/heads/main '")
      let ran = try one.made(by: onePointFound)
      #expect(ran.ended(79), "\(ran.text)")
      #expect(ran.text.contains("came first"), "\(ran.text)")
      #expect(try one.noted() == ["\(one.line)0"], "\(ran.text)")
      #expect(try one.reviewed.idsOfTheFindings() == [], "\(ran.text)")
      #expect(!one.reviewed.wasTold(), "\(ran.text)")
    }
  }

  /// The machine that a program sends reviews to has a clone for its git alone, with no file checked out.
  @Test(arguments: Kind.allCases)
  private func aCloneWithNoFilesCheckedOutIsEnough(kind: Kind) throws {
    try withOne(kind) { one in
      let clone = "\(one.reviewed.folder)/elsewhere"
      try git(
        ["clone", "--quiet", "--no-checkout", "\(one.reviewed.folder)/kite.git", clone],
        in: one.reviewed.folder)
      let ran = try one.in(clone).made(by: nothingFound)
      #expect(ran.ended(0), "\(ran.text)")
      #expect(try one.noted() == ["\(one.line)0"], "\(ran.text)")
      #expect(try FileManager.default.contentsOfDirectory(atPath: clone) == [".git"])
    }
  }

  /// The review is made, and origin takes no note of it, or is gone once its reviewer has ended.
  @Test(arguments: Kind.allCases, [true, false])
  private func aReviewWhoseEndIsNotOnOriginIsSaidSo(kind: Kind, isGone: Bool) throws {
    try withOne(kind) { one in
      let origin = "\(one.reviewed.folder)/kite.git"
      if !isGone {
        try write(["hooks/pre-receive": "#!/bin/sh\nexit 1\n"], in: origin)
        try makeExecutable("\(origin)/hooks/pre-receive")
      }
      let ran = try one.made(
        by: (isGone ? "mv \"\(origin)\" \"\(origin).gone\"\n" : "") + nothingFound)
      #expect(ran.ended(75), "\(ran.text)")
      if isGone { return }
      #expect(try one.noted() == [], "\(ran.text)")
      let command = "one-gate review one --reviewer fake \(one.words.joined(separator: " "))"
      #expect(ran.text.contains("run \(command)"), "\(ran.text)")
    }
  }

  /// The points of a noted plan did not reach the session: the lines before the last say what to send to whom.
  @Test func pointsThatNobodyTookAreSaidOnceTheReviewIsNoted() throws {
    try withOne(.plan) { one in
      try write(["tell": "#!/bin/sh\nexit 3\n"], in: one.reviewed.home)
      let ran = try one.made(by: onePointFound)
      #expect(ran.ended(82), "\(ran.text)")
      #expect(try one.noted() == ["\(one.line)1"], "\(ran.text)")
      let answer = "\(one.reviewed.home)/.cache/one-gate/reviews/kite/\(one.commit)-plan-fake.txt"
      #expect(ran.text.contains("\(answer) to the session of kite"), "\(ran.text)")
    }
  }

  /// What a machine may lack that another has: no reviewer is started and nothing is noted.
  @Test(arguments: [
    "file", "reviewer", "program", "sign-in", "variable", "sandbox", "memory", "findings", "origin",
    "repository",
  ])
  func whatIsMissingOnTheMachineStartsNoReviewer(missing: String) throws {
    try withOne(.range) { one in
      let reviewed = one.reviewed
      var asked = one
      var says = missing
      switch missing {
      case "file":
        try FileManager.default.removeItem(atPath: "\(reviewed.home)/\(machineFile)")
        says = "there is no \(reviewed.home)/\(machineFile)"
      case "reviewer":
        try reviewed.change(theMachinesFile: "\"name\": \"fake\"", to: "\"name\": \"other\"")
        says = "gives no reviewer fake, but other"
      case "program":
        try reviewed.change(theMachinesFile: "/bin/sh", to: "/no/program")
        says = "the program /no/program"
      case "sign-in":
        try reviewed.change(theMachinesFile: "\"copied\": []", to: "\"copied\": [\"signed-in\"]")
        says = "there is no \(reviewed.home)/signed-in"
      case "variable":
        try reviewed.change(
          theMachinesFile: "\"environment\": {}",
          to: "\"environment\": {\"FAKE_KEY\": \"KEPT_KEY\"}")
        says = "gives the reviewer fake the variables <a variable of \"environment\">"
      case "sandbox":
        try write(
          ["bin/systemd-run": "#!/bin/sh\necho 'no sandbox here' >&2; exit 1\n"], in: reviewed.home)
        try makeExecutable("\(reviewed.home)/bin/systemd-run")
        says = "no sandbox here"
      case "memory":
        try write(
          ["bin/systemctl": "#!/bin/sh\necho 'no manager here' >&2; exit 1\n"], in: reviewed.home)
        try makeExecutable("\(reviewed.home)/bin/systemctl")
        says = "no manager here"
      case "findings":
        try reviewed.change(
          theMachinesFile: "\"findings\": \"\(reviewed.folder)/findings.git\", ", to: "")
        says = "gives no findings"
      case "origin":
        try git(
          ["remote", "set-url", "origin", "\(reviewed.folder)/none.git"], in: reviewed.checkout)
        says = "none.git"
      default:
        asked = one.in(reviewed.home)
        says = "one-gate review: "
      }
      let ran = try asked.made(by: nothingFound)
      #expect(ran.ended(77), "\(ran.text)")
      #expect(ran.text.contains(says), "\(ran.text)")
      #expect(!ran.text.contains("FAKE_KEY"), "\(ran.text)")
      #expect(!ran.text.contains("KEPT_KEY"), "\(ran.text)")
      #expect(try reviewed.lines(of: "read") == [], "\(ran.text)")
      #expect(try one.noted() == [], "\(ran.text)")
    }
  }

  /// The words, the machine's file as it is written, and a commit that is no plan's are for somebody to mend, on every machine.
  @Test func wordsAndAMachinesFileThatAreRefusedAreSaidSo() throws {
    try withAReviewedRepository { reviewed in
      let commit = try reviewed.pushed(["kite.txt": "a kite\n"], "Add a kite")
      let short = String(commit.prefix(12))
      for (words, says) in [
        ([], "and was given nothing"),
        (["plan", commit], "and was given plan"),
        (["--reviewer", "fake", "plans", commit], "--reviewer fake plans"),
        (["--reviewer", "fake", "plan", commit, commit], "one-gate review one takes "),
        (["--reviewer", "fake", "plan", short], "and was given \(short): git rev-parse"),
        (["--reviewer", "fake", "range", commit], "takes a range as <A>[,<A>…]..<B>"),
        (
          ["--reviewer", "fake", "range", "\(commit),..\(commit)"],
          "and was given none: git rev-parse"
        ),
        (["--reviewer", "fake", "range", "\(commit)..\(short)"], "and was given \(short)"),
        (["--reviewer", "fake", "part", "port/", commit, "3-of-2"], "takes a part as its path"),
        (["--reviewer", "fake", "part", "port/", commit, "0-of-2"], "takes a part as its path"),
        (["--reviewer", "fake", "plan", commit], "changes no plan"),
      ] {
        let ran = try reviewed.one(words)
        #expect(ran.ended(1), "\(ran.text)")
        #expect(ran.text.contains(says), "\(ran.text)")
      }
      for (written, says) in [
        ("\"environment\": {\"FAKE_KEY\": \"KEPT_KEY\" \"HOME\"}", "where a comma or } has to"),
        (
          "\"environment\": {\"HOME\": \"KEPT_KEY\"}",
          "in its environment, which each sandbox gives"
        ),
      ] {
        let file = try String(contentsOfFile: "\(reviewed.home)/\(machineFile)", encoding: .utf8)
        try reviewed.change(theMachinesFile: "\"environment\": {}", to: written)
        let ran = try reviewed.one(["--reviewer", "fake", "plan", commit])
        #expect(ran.ended(1), "\(ran.text)")
        #expect(ran.text.contains(says), "\(ran.text)")
        for name in ["FAKE_KEY", "KEPT_KEY", "HOME"] {
          #expect(!ran.text.contains(name), "\(ran.text)")
        }
        try write([machineFile: file], in: reviewed.home)
      }
    }
  }

  /// A variable that a reviewer is given stands in no line, by its name or its value, where the reviewer printed it either.
  @Test(arguments: Kind.allCases)
  private func aVariableOfAReviewersIsNotPrinted(kind: Kind) throws {
    try withOne(kind) { one in
      try one.reviewed.change(
        theMachinesFile: "\"environment\": {}", to: "\"environment\": {\"FAKE_KEY\": \"KEPT_KEY\"}")
      let given = ReviewedRepository(
        checkout: one.reviewed.checkout, home: one.reviewed.home,
        environment: one.reviewed.environment.merging(["KEPT_KEY": "a-value-of-its-own"]) { $1 })
      let ran = try given.one(
        ["--reviewer", "fake"] + one.words,
        by: "echo \"it is $FAKE_KEY$KEPT_KEY\"; echo 'Points raised: 0'")
      #expect(ran.ended(81), "\(ran.text)")
      #expect(ran.text.contains("held the value of <a variable of \"environment\">"), "\(ran.text)")
      for word in ["FAKE_KEY", "KEPT_KEY", "a-value-of-its-own"] {
        #expect(!ran.text.contains(word), "\(ran.text)")
      }
    }
  }

  /// A value as short as a digit is taken out of what is said, and the last line is whole all the same.
  @Test func aShortValueLeavesTheLastLineWhole() throws {
    try withOne(.plan) { one in
      try one.reviewed.change(
        theMachinesFile: "\"environment\": {}",
        to: "\"environment\": {\"FAKE_KEY\": \"KEPT_KEY\", \"FAKE_WORD\": \"KEPT_WORD\"}")
      let given = ReviewedRepository(
        checkout: one.reviewed.checkout, home: one.reviewed.home,
        environment: one.reviewed.environment.merging(["KEPT_KEY": "one-gate", "KEPT_WORD": "e"]) {
          $1
        })
      let ran = try given.one(["--reviewer", "fake"] + one.words, by: "exit 3")
      #expect(ran.ended(81), "\(ran.text)")
      let first = try #require(ran.text.split(separator: "\n").first)
      #expect(
        first.hasPrefix("<the value of a variable of \"environment\"> r<the value of a variable"),
        "\(first)")
    }
  }

  /// A signal while the reviewer reads leaves nothing on origin; one that comes once the note is pushed leaves its end there,
  /// and one in between is said not to be known.
  @Test func aSignalSaysWhatOfTheReviewIsOnOrigin() throws {
    func run(
      _ says: String, isNoted: Bool, by script: String = onePointFound,
      _ first: (ReviewedRepository) throws -> Void
    ) throws {
      try withOne(.plan) { one in
        try first(one.reviewed)
        let ran = try one.made(by: script)
        #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
        #expect(
          ran.text.contains("a signal ended it (exit status 143), and \(says)"), "\(ran.text)")
        #expect(ran.last.hasPrefix("gate: ended by SIGTERM, exit status 143"), "\(ran.text)")
        #expect(try one.noted().isEmpty == !isNoted, "\(ran.text)")
      }
    }
    try run(
      "nothing that a reviewer gave in this run is on origin", isNoted: false,
      by: "kill -TERM $PPID; sleep 900"
    ) { _ in }
    try run("whether its end is on origin is not known", isNoted: true) {
      try $0.gitThatRuns("\"$git\" \"$@\"; kill -TERM $PPID; sleep 900", where: "' push '")
    }
    try run("its end is on origin", isNoted: true) {
      try write(["tell": "#!/bin/sh\nkill -TERM $PPID; sleep 900\n"], in: $0.home)
    }
  }

  /// The default branch goes on while the review waits to be sent: the range is the one that was named, no longer one.
  @Test func aRangeThatTheDefaultBranchMovedOnPastIsTheOneThatIsReviewed() throws {
    try withOne(.range) { one in
      let next = try one.reviewed.pushed(["kite.txt": "another\n"], "Another kite")
      let ran = try one.made(by: nothingFound)
      #expect(ran.ended(0), "\(ran.text)")
      let prompt = try one.reviewed.lines(of: "prompt").joined(separator: " ")
      #expect(
        prompt.contains("Review the range \(one.words[1]) of its default branch, 1 commit"),
        "\(prompt)")
      #expect(try one.noted() == ["\(one.line)0"], "\(ran.text)")
      #expect(try one.reviewed.noted(on: next) == [], "\(ran.text)")
      let after = try one.reviewed.one(
        ["--reviewer", "fake", "range", "\(one.commit)..\(next)"], by: nothingFound)
      #expect(after.ended(0), "\(after.text)")
    }
  }

  /// A range that begins where the reviewer's ranges do no more, or ends at a commit that the default branch does not hold,
  /// is left, and no other is reviewed in its place.
  @Test func aRangeThatBeginsOrEndsElsewhereIsLeft() throws {
    try withOne(.range) { one in
      let start = try #require(one.words[1].split(separator: ".").first)
      let next = try one.reviewed.pushed(["kite.txt": "another\n"], "Another kite")
      try #require(try one.made(by: nothingFound).ended(0))
      try git(["checkout", "--quiet", "-b", "side"], in: one.reviewed.checkout)
      let aside = try one.reviewed.committed(["side.txt": "x\n"], "Aside")
      try git(["push", "--quiet", "origin", "side"], in: one.reviewed.checkout)
      for (range, why) in [
        ("\(start)..\(next)", "the ranges of fake begin after \(one.commit.prefix(12)) now"),
        ("\(start),\(one.commit)..\(next)", "begin after \(one.commit.prefix(12)) now"),
        ("\(one.commit)..\(aside)", "does not hold its last commit, \(aside.prefix(12))"),
        (
          "\(one.commit)..\(String(repeating: "1", count: 40))",
          "does not hold its last commit, 111"
        ),
      ] {
        let ran = try one.reviewed.one(["--reviewer", "fake", "range", range], by: nothingFound)
        #expect(ran.ended(79), "\(ran.text)")
        #expect(ran.text.contains(why), "\(ran.text)")
      }
      #expect(try one.reviewed.lines(of: "read").count == 1)
      #expect(try one.reviewed.noted(on: next) == [])
    }
  }

  /// A commit that no branch of origin holds, as of a branch that is gone, has no plan to review any more.
  @Test func aPlanThatOriginHoldsNoMoreIsLeft() throws {
    try withOne(.plan) { one in
      let gone = try one.reviewed.committed(["plans/b.md": "# Another\n"], "Another plan")
      let ran = try one.reviewed.one(["--reviewer", "fake", "plan", gone], by: nothingFound)
      #expect(ran.ended(79), "\(ran.text)")
      #expect(ran.text.contains("is on no branch of origin"), "\(ran.text)")
    }
  }

  /// A range of paths that nobody is asked about is noted with no reviewer started.
  @Test func aRangeThatAsksNobodyAnythingEndsWell() throws {
    try withRangesBegun(notReviewing: [port]) { reviewed, start in
      let tip = try reviewed.pushed(["port/a.txt": "b\n"], "The port")
      let ran = try reviewed.one(
        ["--reviewer", "fake", "range", "\(start)..\(tip)"], by: nothingFound)
      #expect(ran.ended(0), "\(ran.text)")
      #expect(try reviewed.lines(of: "read") == [], "\(ran.text)")
      #expect(
        try reviewed.noted(on: tip).first == "fake a-model range \(start)..\(tip) 0", "\(ran.text)")
    }
  }

  /// A run that ended between its two pushes left the findings with no note: they are noted, and nobody reads it again.
  @Test(arguments: [Kind.range, .part])
  private func findingsThatStandWithNoNoteAreNoted(kind: Kind) throws {
    try withOne(kind) { one in
      let notes = ["--git-dir", "\(one.reviewed.folder)/kite.git"]
      let ref = "refs/notes/commit-review/fake"
      let before = try gitAnswer(notes + ["rev-parse", ref], in: one.reviewed.folder)
      try #require(try one.made(by: onePointFound).ended(0))
      try git(notes + ["update-ref", ref, before], in: one.reviewed.folder)
      try #require(try one.noted() == [])
      let ran = try one.made(by: onePointFound)
      #expect(ran.ended(0), "\(ran.text)")
      #expect(try one.noted() == ["\(one.line)1"], "\(ran.text)")
      #expect(try one.reviewed.lines(of: "read").count == 1, "\(ran.text)")
      #expect(try one.reviewed.idsOfTheFindings().count == 1, "\(ran.text)")
    }
  }

  /// The part that is named has its turn, and no other: neither the one that is due longest, nor the note of one whose findings
  /// stand with none.
  @Test func thePartThatIsNamedAloneIsRead() throws {
    let large = String(repeating: "a line of the port\n", count: 9000)
    try withRangesBegun(notReviewing: [port]) { reviewed, _ in
      let opened = try reviewed.pushed(
        [
          "port/a.txt": large, "port/b.txt": large, "port/c.txt": large,
          "one-gate.json": describedGate(notReviewing: []),
        ], "The port is opened")
      try #require(try reviewed.review("range", by: findsNothing).end == .exited(0))
      func part(_ number: String, by script: String) throws -> Ran {
        try reviewed.one(["--reviewer", "fake", "part", "port/", opened, number], by: script)
      }
      func parts() throws -> [String] {
        try reviewed.noted(on: opened).filter { $0.contains(" read-part-") }
      }
      let notes = ["--git-dir", "\(reviewed.folder)/kite.git"]
      let ref = "refs/notes/commit-review/fake"
      let before = try gitAnswer(notes + ["rev-parse", ref], in: reviewed.folder)
      try #require(try part("1-of-3", by: onePointFound).ended(0))
      try git(notes + ["update-ref", ref, before], in: reviewed.folder)

      let ran = try part("2-of-3", by: nothingFound)
      #expect(ran.ended(0), "\(ran.text)")
      #expect(try parts() == ["fake a-model read-part-2-of-3 port/ \(opened) 0"], "\(ran.text)")
      let prompt = try reviewed.lines(of: "prompt").joined(separator: " ")
      #expect(prompt.contains("in 3 parts. Yours is part 2: "), "\(prompt)")
      for number in ["2-of-3", "2-of-4"] {
        let none = try part(number, by: nothingFound)
        #expect(none.ended(79), "\(none.text)")
      }
      #expect(try parts().count == 1)
    }
  }

  /// The review is made under the lock that the other commands take, by which a reviewer has one of a repository at a time.
  @Test(arguments: Kind.allCases)
  private func oneReviewHoldsTheLockOfTheOthers(kind: Kind) throws {
    try withOne(kind) { one in
      let lock = "\(one.reviewed.home)/.cache/onegate/locks/review-fake@kite.lock"
      let ran = try one.made(
        by:
          "[ -f \"\(lock)\" ] || exit 8; flock --nonblock \"\(lock)\" true || echo held >\"$home/lock\"\n"
          + nothingFound)
      #expect(ran.ended(0), "\(ran.text)")
      #expect(try one.reviewed.lines(of: "lock") == ["held"], "\(ran.text)")
    }
  }
#endif
