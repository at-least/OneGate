#if os(Linux)
  import Foundation
  import ProcessRunner
  import Testing

  /// A repository pushed to a bare origin beside it, its default branch known, with paths that may hold secrets where
  /// `secrets` says so; a
  /// bare repository of findings with a first commit; and a home folder whose machine's file gives the findings and a
  /// reviewer that runs `reviewer.sh` of the home, which a test writes before each run. `work` gets the checkout and
  /// the home.
  private func withARepositoryToReview(
    secrets: Bool, _ work: (_ checkout: String, _ home: String) throws -> Void
  ) throws {
    let files =
      secrets
      ? ["README.md": "kite\n", "secrets/key": "a secret\n", ".claude/x.json": "{}\n"]
      : ["README.md": "kite\n"]
    try inRepository(files) {
      checkout in
      let folder = (checkout as NSString).deletingLastPathComponent
      let origin = "\(folder)/kite.git"
      try git(["init", "--quiet", "--bare", "--initial-branch=main", origin], in: folder)
      try git(["remote", "add", "origin", origin], in: checkout)
      try git(["push", "--quiet", "origin", "main"], in: checkout)
      try git(["fetch", "--quiet", "origin"], in: checkout)
      try git(["remote", "set-head", "origin", "main"], in: checkout)
      let findings = "\(folder)/findings.git"
      let seed = "\(folder)/findings-seed"
      try git(["init", "--quiet", "--bare", "--initial-branch=main", findings], in: folder)
      try write(["README.md": "findings\n"], in: seed)
      try git(["init", "--quiet", "--initial-branch=main"], in: seed)
      try commit("first", in: seed)
      try git(["push", "--quiet", findings, "main"], in: seed)
      let home = "\(folder)/home"
      try write(
        [
          "reviewer.sh": "#!/bin/sh\nexit 9\n", "plan.md": "Review the plan.\n",
          "range.md": "Review the range.\n", "sign/in": "signed in\n",
          ".config/onegate/review.json": """
          {"findings": "\(findings)",
           "reviewer": {"name": "fake", "model": "a-model", "program": "\(home)/reviewer.sh",
            "words": ["{prompt}"], "copied": ["sign/in"], "marks": [], "plan-prompt": "\(home)/plan.md",
            "range-prompt": "\(home)/range.md", "quota-spent": "QUOTA SPENT", "tell": ["true", "{repository}", "{message}"]}}
          """,
        ], in: home)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: "\(home)/reviewer.sh")
      try work(checkout, home)
    }
  }

  /// The reviewer the next run starts.
  private func reviewer(_ script: String, in home: String) throws {
    try write(["reviewer.sh": "#!/bin/sh\n" + script], in: home)
  }

  /// Commits that add `files` and pushes them: the commit.
  private func pushed(_ files: [String: String], _ message: String, in checkout: String) throws
    -> String
  {
    try write(files, in: checkout)
    try commit(message, in: checkout)
    try git(["push", "--quiet", "origin", "main"], in: checkout)
    return try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
  }

  /// The note's lines of `commit` in origin's ref of the reviewer.
  private func noteOnOrigin(of commit: String, in checkout: String) throws -> String {
    let origin = "\((checkout as NSString).deletingLastPathComponent)/kite.git"
    return try answer([
      "git", "--git-dir", origin, "notes", "--ref", "refs/notes/commit-review/fake", "show", commit,
    ])
  }

  /// The file at `path` of the findings' main, nil where there is none.
  private func findingsFile(_ path: String, beside checkout: String) throws -> String? {
    let findings = "\((checkout as NSString).deletingLastPathComponent)/findings.git"
    let (end, text) = try attempt(["git", "--git-dir", findings, "show", "main:\(path)"])
    return end == .exited(0) ? text : nil
  }

  /// A repository the reviewer reviewed no range of has a start noted on its tip; the range after it is reviewed in a
  /// container given its history cut at the start, read-only, without the paths left out, and a folder it writes its
  /// points in; each point is a finding with its regular proofs, a link left out and named, the tip's note says its
  /// count, the review's folder is gone after it, and the tip is then reviewed already.
  @Test func aRangeIsReviewedItsPointsWrittenAsFindingsAndNoted() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      let first = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      #expect(first.end == .exited(0), "\(first.text)")
      #expect(try noteOnOrigin(of: start, in: checkout) == "fake a-model start \(start)")
      _ = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      let tip = try pushed(["string.txt": "no string\n"], "Leave out the string", in: checkout)
      try reviewer(
        """
        [ "$(pwd)" = /review/repository/kite ] || { echo "it runs in $(pwd)"; exit 1; }
        [ "$(git log --format=%s | tr '\\n' ,)" = "Leave out the string,Add a kite,first," ] || {
          echo "the history is $(git log --format=%s)"; exit 1; }
        [ ! -e /review/range ] || { echo the patches are given; exit 1; }
        ! touch kite.txt 2>/dev/null || { echo the copy is written; exit 1; }
        case "$1" in *"Review the range."*"Points raised: <n>"*) ;; *) echo "the prompt is $1"; exit 1;; esac
        mkdir -p /review/found/1
        printf '# The kite has no string\\n\\nWhere: string.txt\\n' > /review/found/1.md
        printf 'grep -q string string.txt\\n' > /review/found/1/proof.sh
        ln -s /etc/passwd /review/found/1/passwd
        echo 'Points raised: 1'
        """, in: home)
      let (end, text) = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      #expect(end == .exited(0), "\(text)")
      #expect(try noteOnOrigin(of: tip, in: checkout) == "fake a-model range \(start)..\(tip) 1")
      let id = "kite/range-\(tip.prefix(12))-fake-1"
      let finding = try #require(try findingsFile("\(id).md", beside: checkout), "\(text)")
      #expect(finding.contains("# The kite has no string"))
      #expect(finding.contains("point: 1 of 1"))
      #expect(finding.contains("Left out of the answer: found/1/passwd, which is no regular file."))
      #expect(try findingsFile("\(id)/proof.sh", beside: checkout) == "grep -q string string.txt")
      #expect(try findingsFile("\(id)/passwd", beside: checkout) == nil)
      let kept = try FileManager.default.subpathsOfDirectory(
        atPath: "\(home)/.cache/onegate/reviews")
      #expect(kept.sorted() == ["kite", "kite/\(tip)-range-fake.txt"], "\(kept)")
      let again = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      #expect(again.end == .exited(0), "\(again.text)")
      #expect(
        again.text.contains("\(tip.prefix(12)), the default branch's tip, is reviewed already"))
    }
  }

  /// A range whose review fails is refused, noted with its time, and one finding of its range; the next review of a
  /// range holding its tip closes it as reviewed, given the tip's tree alone without the paths left out and each
  /// commit's patch beside it, as its trees hold such paths. A spent quota is noted and writes no finding.
  @Test func aFailedRangeIsAFindingClosedOnceItsTipIsReviewed() throws {
    try withARepositoryToReview(secrets: true) { checkout, home in
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      _ = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer("echo 'QUOTA SPENT until Monday'\nexit 1\n", in: home)
      let spent = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      #expect(spent.end == .exited(0), "\(spent.text)")
      #expect(try noteOnOrigin(of: tip, in: checkout).hasSuffix(": fake's quota is spent"))
      #expect(
        try findingsFile("kite/failed-range-\(tip.prefix(12))-fake.md", beside: checkout) == nil)
      try reviewer("echo 'a private word'\nexit 3\n", in: home)
      let failed = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      #expect(failed.end == .exited(1), "\(failed.text)")
      #expect(
        failed.text.contains("the review failed, as the reviewer ended with"), "\(failed.text)")
      let id = "kite/failed-range-\(tip.prefix(12))-fake"
      let open = try #require(try findingsFile("\(id).md", beside: checkout), "\(failed.text)")
      #expect(open.contains("state: open"))
      #expect(open.contains("failures: 1"))
      #expect(!open.contains("private"))
      try reviewer(
        """
        for left in secrets .claude; do [ ! -e $left ] || { echo $left is given; exit 1; }; done
        [ -f kite.txt ] || { echo no tree; exit 1; }
        ls /review/range/commits/0001-*.patch >/dev/null || { echo no patch; exit 1; }
        echo 'Points raised: 0'
        """, in: home)
      let reviewed = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      #expect(reviewed.end == .exited(0), "\(reviewed.text)")
      let closed = try #require(try findingsFile("\(id).md", beside: checkout))
      #expect(closed.contains("outcome: reviewed \(start)..\(tip)"), "\(closed)")
      #expect(
        try noteOnOrigin(of: tip, in: checkout).hasSuffix("fake a-model range \(start)..\(tip) 0"))
    }
  }

  /// Where findings of the tip and the reviewer stand with no note, as a run ended between its two pushes, the note
  /// is written from them and the reviewer is not run.
  @Test func findingsWithNoNoteAreNotedAndNotReviewedAgain() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      _ = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      let folder = (checkout as NSString).deletingLastPathComponent
      let seed = "\(folder)/findings-seed"
      try write(
        [
          "kite/range-\(tip.prefix(12))-fake-1.md":
            "---\nstate: closed\nkind: range\nreviewer: fake\n---\n# A point\n\nIt was.\n"
        ], in: seed)
      try commit("a finding", in: seed)
      try git(["push", "--quiet", "\(folder)/findings.git", "main"], in: seed)
      try reviewer("echo it ran\nexit 1\n", in: home)
      let (end, text) = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      #expect(end == .exited(0), "\(text)")
      #expect(!text.contains("it ran"))
      #expect(try noteOnOrigin(of: tip, in: checkout) == "fake a-model range \(start)..\(tip) 1")
    }
  }

  /// The timer's run notes a start on a clone the reviewer has reviewed no range of, reviews a range once it is due, a
  /// day after its first commit, and passes over one that is not due yet.
  @Test func theTimerReviewsARangeOnceItIsDue() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let folder = (checkout as NSString).deletingLastPathComponent
      let start = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      let first = try onegate(
        "review", "waiting", "--each", folder, in: folder, environment: ["HOME": home])
      #expect(first.end == .exited(0), "\(first.text)")
      #expect(try noteOnOrigin(of: start, in: checkout) == "fake a-model start \(start)")
      try write(["kite.txt": "a kite\n"], in: checkout)
      try git(["add", "--all"], in: checkout)
      // two days old, so its range is due
      _ = try answer([
        "env", "GIT_COMMITTER_DATE=@\(Int(Date().timeIntervalSince1970) - 2 * 86400) +0000", "git",
        "-C",
        checkout, "-c", "user.name=gate", "-c", "user.email=gate@example.com", "-c",
        "commit.gpgsign=false",
        "commit", "--quiet", "--message", "Add a kite",
      ])
      try git(["push", "--quiet", "origin", "main"], in: checkout)
      let old = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      try reviewer("echo 'Points raised: 0'\n", in: home)
      let due = try onegate(
        "review", "waiting", "--each", folder, in: folder, environment: ["HOME": home])
      #expect(due.end == .exited(0), "\(due.text)")
      #expect(try noteOnOrigin(of: old, in: checkout) == "fake a-model range \(start)..\(old) 0")
      let fresh = try pushed(["string.txt": "a string\n"], "Add a string", in: checkout)
      let notDue = try onegate(
        "review", "waiting", "--each", folder, in: folder, environment: ["HOME": home])
      #expect(notDue.end == .exited(0), "\(notDue.text)")
      #expect(notDue.text.contains("1 ranges waiting; no range was due"), "\(notDue.text)")
      let (end, _) = try attempt([
        "git", "--git-dir", "\(folder)/kite.git", "notes", "--ref", "refs/notes/commit-review/fake",
        "show", fresh,
      ])
      #expect(end != .exited(0))
    }
  }

  /// An answer that cannot be read, here for a folder the reviewer took the rights of, is the range's failure like any
  /// other: noted, with none of the machine's folders in the note, so that the range waits a day and holds no other
  /// back; and nothing of the review's folder stays.
  @Test func anAnswerThatCannotBeReadIsNotedAsAFailure() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      _ = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer(
        """
        printf '# A point\\n' > /review/found/1.md
        mkdir -p /review/found/1/deep && chmod 000 /review/found/1
        echo 'Points raised: 1'
        """, in: home)
      let (end, text) = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      #expect(end == .exited(1), "\(text)")
      let note = try noteOnOrigin(of: tip, in: checkout)
      #expect(note.contains(" failed at "), "\(note)")
      #expect(!note.contains(home), "\(note)")
      let finding = try findingsFile(
        "kite/failed-range-\(tip.prefix(12))-fake.md", beside: checkout)
      #expect(finding?.contains("state: open") == true)
      let kept = try FileManager.default.subpathsOfDirectory(
        atPath: "\(home)/.cache/onegate/reviews")
      #expect(kept.sorted() == ["kite", "kite/\(tip)-range-fake.txt"], "\(kept)")
    }
  }

  /// A reviewer whose program is not on the machine is refused before anything is noted, and docker makes no folder
  /// in its place.
  @Test func aReviewerWithNoProgramIsRefused() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      _ = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      _ = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try FileManager.default.removeItem(atPath: "\(home)/reviewer.sh")
      let (end, text) = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("the program \(home)/reviewer.sh, which is no file"), "\(text)")
      #expect(!FileManager.default.fileExists(atPath: "\(home)/reviewer.sh"))
    }
  }

  /// A quota spent on a plan ends the timer's run before its range, which would be spent too.
  @Test func aQuotaSpentOnAPlanEndsTheRunsRange() throws {
    try withARepositoryToReview(secrets: false) { checkout, home in
      let folder = (checkout as NSString).deletingLastPathComponent
      _ = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      try write(["plans/a.md": "# A plan\n"], in: checkout)
      try git(["add", "--all"], in: checkout)
      _ = try answer([
        "env", "GIT_COMMITTER_DATE=@\(Int(Date().timeIntervalSince1970) - 2 * 86400) +0000", "git",
        "-C", checkout, "-c", "user.name=gate", "-c", "user.email=gate@example.com", "-c",
        "commit.gpgsign=false", "commit", "--quiet", "--message", "A plan",
      ])
      try git(["push", "--quiet", "origin", "main"], in: checkout)
      let tip = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      try reviewer("echo 'QUOTA SPENT until Monday'\nexit 1\n", in: home)
      let (end, text) = try onegate(
        "review", "waiting", "--each", folder, in: folder, environment: ["HOME": home])
      #expect(end == .exited(0), "\(text)")
      #expect(
        text.contains("1 ranges waiting; no range was reviewed, as fake's quota is spent"),
        "\(text)")
      #expect(!(try noteOnOrigin(of: tip, in: checkout)).contains(" range "))
    }
  }

  /// A repository that has the name of a folder the review mounts is reviewed like any other: its copy hides neither
  /// the folder of points nor that of patches.
  @Test(arguments: ["found", "range"]) func aRepositoryNamedAsAReviewsFolderIsReviewed(name: String)
    throws
  {
    try withARepositoryToReview(secrets: true) { checkout, home in
      let folder = (checkout as NSString).deletingLastPathComponent
      let origin = "\(folder)/\(name).git"
      try FileManager.default.moveItem(atPath: "\(folder)/kite.git", toPath: origin)
      try git(["remote", "set-url", "origin", origin], in: checkout)
      _ = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      let tip = try pushed(["kite.txt": "a kite\n"], "Add a kite", in: checkout)
      try reviewer(
        """
        [ -f kite.txt ] || { echo no tree; exit 1; }
        ls /review/range/commits/0001-*.patch >/dev/null || { echo no patch; exit 1; }
        printf '# A point\\n' > /review/found/1.md
        echo 'Points raised: 1'
        """, in: home)
      let (end, text) = try onegate("review", "range", in: checkout, environment: ["HOME": home])
      #expect(end == .exited(0), "\(text)")
      let finding = try findingsFile(
        "\(name)/range-\(tip.prefix(12))-fake-1.md", beside: checkout)
      #expect(finding != nil)
    }
  }
#endif
