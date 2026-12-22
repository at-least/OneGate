#if os(Linux)
  import Foundation
  import ProcessRunner
  import Testing

  /// A repository whose second commit adds a plan alone, pushed to a bare origin beside it, a home folder whose
  /// machine's file gives a reviewer that runs `reviewer` (a shell script), and the program that tells a
  /// session, which writes its words to `told` in the home: `work` gets the checkout, the home and the plan's commit.
  private func withAPlanToReview(
    reviewer: String, _ work: (_ checkout: String, _ home: String, _ commit: String) throws -> Void
  ) throws {
    try inRepository([
      "README.md": "kite\n", "secrets/key": "a secret\n", "a/.env": "TOKEN=1\n",
      "x/secrets/key": "a secret\n",
      ".claude/settings.json": "{}\n", ".gemini/settings.json": "{}\n",
    ]) {
      checkout in
      let folder = (checkout as NSString).deletingLastPathComponent
      let origin = "\(folder)/kite.git"
      try git(["init", "--quiet", "--bare", "--initial-branch=main", origin], in: folder)
      try git(["remote", "add", "origin", origin], in: checkout)
      try write(["plans/a.md": "# A plan\n\nBuild the kite.\n"], in: checkout)
      try commit("A plan", in: checkout)
      try git(["push", "--quiet", "origin", "main"], in: checkout)
      let commit = try answer(["git", "-C", checkout, "rev-parse", "HEAD"])
      let home = "\(folder)/home"
      let tell = "\(home)/tell.sh"
      try write(
        [
          "reviewer.sh": reviewer, "prompt.md": "Review the plan.\n",
          "sign/in": "signed in\n",
          "tell.sh": "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"\(home)/told\"\n",
          ".config/onegate/review.json": """
          {"reviewers": [{"name": "fake", "model": "a-model", "program": "\(home)/reviewer.sh",
            "words": ["{prompt}"], "copied": ["sign/in", "rules.md"], "marks": ["sign/mark"], "environment": {}, "plan-prompt": "\(home)/prompt.md", "range-prompt": "\(home)/prompt.md",
            "quota-spent": "QUOTA SPENT", "tell": ["\(tell)", "{repository}", "{message}"]}],
           "shown": []}
          """,
        ], in: home)
      // the instructions, a link to another agent's file outside the home, as the machine's home holds them
      try write(["CLAUDE.md": "the user's rules\n"], in: "\(folder)/elsewhere")
      try FileManager.default.createSymbolicLink(
        atPath: "\(home)/rules.md", withDestinationPath: "\(folder)/elsewhere/CLAUDE.md")
      for script in ["reviewer.sh", "tell.sh"] {
        try FileManager.default.setAttributes(
          [.posixPermissions: 0o755], ofItemAtPath: "\(home)/\(script)")
      }
      try work(checkout, home, commit)
    }
  }

  /// The note's lines of `commit` in origin's ref of the reviewer.
  private func noteOnOrigin(of commit: String, in checkout: String) throws -> String {
    let origin = "\((checkout as NSString).deletingLastPathComponent)/kite.git"
    return try answer([
      "git", "--git-dir", origin, "notes", "--ref", "refs/notes/commit-review/fake", "show", commit,
    ])
  }

  /// A plan's review runs the reviewer in a sandbox, in the tree of the commit without the paths that may hold
  /// secrets, with a copy of its sign-in and of its instructions (a link's file) and its marks in a home of its own and no docker; its count of points is
  /// noted on origin as the check of plans reads it, its answer is told to the repository's session, and the review's
  /// folder is gone after it, its answer alone kept.
  @Test func aPlanIsReviewedInASandboxNotedOnOriginAndTold() throws {
    let reviewer = """
      #!/bin/sh
      [ "$(pwd)" = /review/kite ] || { echo "it runs in $(pwd)"; exit 1; }
      [ -f plans/a.md ] || { echo no plan; exit 1; }
      for left in secrets a/.env x/secrets .claude .gemini; do
        [ ! -e $left ] || { echo $left is given; exit 1; }
      done
      [ "$(cat ~/sign/in)" = "signed in" ] && [ -f ~/sign/mark ] || { echo no sign-in; exit 1; }
      [ "$(cat ~/rules.md)" = "the user's rules" ] || { echo "no rules: $(ls -l ~/rules.md)"; exit 1; }
      [ ! -e /var/run/docker.sock ] || { echo docker is given; exit 1; }
      ! touch plans/b.md 2>/dev/null || { echo the tree is written; exit 1; }
      case "$1" in *"commit"*"plans/a.md"*"Points raised: <n>"*) ;; *) echo "the prompt is $1"; exit 1;; esac
      printf '### 1. The kite has no string\\n\\nIt flies away.\\n\\nPoints raised: 1\\n'
      """
    try withAPlanToReview(reviewer: reviewer) { checkout, home, commit in
      let (end, text) = try onegate(
        "review", "plan", "HEAD", in: checkout, environment: ["HOME": home])
      #expect(end == .exited(0), "\(text)")
      #expect(
        try noteOnOrigin(of: commit, in: checkout) == "fake a-model plan \(commit)^..\(commit) 1")
      let told = try String(contentsOfFile: "\(home)/told", encoding: .utf8)
      #expect(told.hasPrefix("kite\nA review of the plan plans/a.md of kite"), "\(told)")
      #expect(told.contains("### 1. The kite has no string"))
      // the answer alone is kept: the tree and the reviewer's home, its sign-in with it, are gone
      let kept = try FileManager.default.subpathsOfDirectory(
        atPath: "\(home)/.cache/onegate/reviews")
      #expect(
        kept.sorted() == [".running", "kite", "kite/\(commit)-plan-fake.txt"], "\(kept)")
      // a review again appends its line to the note origin holds
      let again = try onegate("review", "plan", commit, in: checkout, environment: ["HOME": home])
      #expect(again.end == .exited(0), "\(again.text)")
      let line = "fake a-model plan \(commit)^..\(commit) 1"
      #expect(try noteOnOrigin(of: commit, in: checkout) == "\(line)\n\n\(line)")
      // and the checkout holds origin's notes alone, as its gate fetches them, and none it wrote
      let refs = try answer([
        "git", "-C", checkout, "for-each-ref", "--format=%(refname)", "refs/notes/",
      ])
      #expect(refs == "refs/notes/onegate-commit-review/fake", "\(refs)")
    }
  }

  /// A review whose reviewer says its quota is spent is noted so, which holds no work back, and nobody is told.
  @Test func aSpentQuotaIsNotedAsTheGateReadsIt() throws {
    let reviewer = "#!/bin/sh\necho 'QUOTA SPENT until Monday'\nexit 1\n"
    try withAPlanToReview(reviewer: reviewer) { checkout, home, commit in
      let (end, text) = try onegate(
        "review", "plan", commit, in: checkout, environment: ["HOME": home])
      #expect(end == .exited(0), "\(text)")
      #expect(
        try noteOnOrigin(of: commit, in: checkout)
          == "fake a-model plan \(commit)^..\(commit) failed: fake's quota is spent")
      #expect(!FileManager.default.fileExists(atPath: "\(home)/told"))
    }
  }

  /// The quota one reviewer spent is noted once the next has answered, and that one's failure keeps the plan held; its
  /// finished review releases it, though the first's quota is spent still.
  @Test func aSpentQuotaIsNotedOnceTheOtherReviewerHasAnswered() throws {
    try withAPlanToReview(reviewer: "#!/bin/sh\nexit 3\n") { checkout, home, commit in
      let environment = ["HOME": home, "KEY_OF_OTHER": "a-key"]
      try withASecondReviewer("echo 'QUOTA SPENT until Monday'; exit 1", in: home)
      let (end, text) = try onegate(
        "review", "plan", commit, in: checkout, environment: environment)
      #expect(end == .exited(1), "\(text)")
      let itsNote = try #require(text.range(of: "commit-review/other: other a-model plan"))
      let answered = try #require(text.range(of: "onegate review: fake ended"))
      #expect(answered.lowerBound < itsNote.lowerBound, "\(text)")
      #expect(text.contains("the gate holds the work the plan describes back"), "\(text)")
      #expect(text.contains("onegate: failed by fake, each said above"), "\(text)")
      try write(["reviewer.sh": "#!/bin/sh\necho 'Points raised: 0'\n"], in: home)
      let again = try onegate("review", "plan", commit, in: checkout, environment: environment)
      #expect(again.end == .exited(0), "\(again.text)")
      #expect(again.text.contains("the gate lets the work on it through"), "\(again.text)")
    }
  }

  /// A review that fails otherwise is noted in OneGate's words, none of the reviewer's, and refused with where its
  /// answer is.
  @Test func aFailedReviewIsNotedAndRefused() throws {
    let reviewer = "#!/bin/sh\necho 'a private word'\nexit 3\n"
    try withAPlanToReview(reviewer: reviewer) { checkout, home, commit in
      let (end, text) = try onegate(
        "review", "plan", commit, in: checkout, environment: ["HOME": home])
      #expect(end == .exited(1), "\(text)")
      #expect(text.contains("the review failed, as the reviewer ended with"), "\(text)")
      #expect(text.contains("-plan-fake.txt and mend what it shows"), "\(text)")
      #expect(text.contains("the gate holds the work the plan describes back"), "\(text)")
      let note = try noteOnOrigin(of: commit, in: checkout)
      #expect(
        note.hasPrefix("fake a-model plan \(commit)^..\(commit) failed: the reviewer ended with"))
      #expect(!note.contains("private"))
    }
  }
#endif
