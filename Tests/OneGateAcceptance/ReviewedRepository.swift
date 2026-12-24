import Foundation
import OneGate
import OneGateFixtures
import Testing

/// Stands for systemd-run, whose sandbox is MachineTests' to run: it runs the text of the home's file `reviewer`, which
/// finds the prompt in `$last` and each folder the review gives it by the path of the machine: `$copy`, `$found`,
/// `$range` and `$part`. One whose last word is true is the look at whether a sandbox starts.
private let systemdRun = """
  #!/bin/sh
  home=${0%/bin/*}
  for last; do
    case $last in
      BindPaths=*:/review/repository/*) copy=${last#BindPaths=}; copy=${copy%:*} ;;
      BindPaths=*:/review/found) found=${last#BindPaths=}; found=${found%:*} ;;
      BindReadOnlyPaths=*:/review/range) range=${last#BindReadOnlyPaths=}; range=${range%:*} ;;
      BindReadOnlyPaths=*:/review/part) part=${last#BindReadOnlyPaths=}; part=${part%:*} ;;
    esac
  done
  [ "$last" != true ] || exit 0
  . "$home/reviewer"
  """

/// Stands for systemctl, by which no unit is held here: it keeps what `set-property` gives the slice of the reviews in the
/// home's file `slice`, and `show` prints that.
private let systemctl = """
  #!/bin/sh
  home=${0%/bin/*}
  case "$*" in
    *" set-property "*) for last in "$@"; do case $last in *=*) echo "$last" ;; esac; done >"$home/slice" ;;
    *" show "*) cat "$home/slice" ;;
  esac

  """

/// `work` is given a repository and a home whose PATH holds the stand-ins of systemd-run and systemctl.
func besideTheStandIns(
  _ files: [String: String] = ["README.md": "kite\n"],
  _ work: (_ checkout: String, _ home: String, _ environment: [String: String]) throws -> Void
) throws {
  try inRepository(files) { checkout in
    let home = "\((checkout as NSString).deletingLastPathComponent)/home"
    try write(["bin/systemd-run": systemdRun, "bin/systemctl": systemctl], in: home)
    for program in ["systemd-run", "systemctl"] { try makeExecutable("\(home)/bin/\(program)") }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    try work(
      checkout, home,
      // by which Foundation finds the home on macOS, and by no HOME
      ["PATH": "\(home)/bin:\(path)", "HOME": home, "CFFIXED_USER_HOME": home])
  }
}

/// The repository `kite`, pushed to a bare origin beside its checkout, a bare repository of findings beside both, and a
/// home whose machine's file gives them and the one reviewer `fake`.
struct ReviewedRepository {
  let checkout: String
  let home: String
  let environment: [String: String]

  var folder: String { (checkout as NSString).deletingLastPathComponent }

  /// `one-gate review` with `words` in the checkout; `reviewer` is what a reviewer it starts does.
  func review(_ words: String..., by reviewer: String = "exit 9") throws -> (
    end: End, text: String
  ) {
    try write(["reviewer": reviewer + "\n"], in: home)
    let (end, text) = try attempt(
      ["env"] + onThisMachine(environment) + [try besideTheTests("one-gate"), "review"] + words,
      in: checkout,
      environment: .ofThisProcess(adding: environment), stoppingAfter: secondsUntilATestGivesUp)
    return (end, text.asOneLog)
  }

  /// `files` committed `daysAgo` and pushed: the commit.
  func pushed(_ files: [String: String], _ message: String, daysAgo: Int = 0) throws -> String {
    try write(files, in: checkout)
    try git(["add", "--all"], in: checkout)
    let when = Int(Date().timeIntervalSince1970) - daysAgo * 86400
    _ = try answer(
      [
        "git", "-c", "user.name=gate", "-c", "user.email=gate@example.com", "-c",
        "commit.gpgsign=false", "commit", "--quiet", "--message", message,
      ], in: checkout,
      environment: .ofThisProcess(adding: ["GIT_COMMITTER_DATE": "@\(when) +0000"]))
    try git(["push", "--quiet", "origin", "main"], in: checkout)
    return try gitAnswer(["rev-parse", "HEAD"], in: checkout)
  }

  /// The lines `fake` noted on `commit`, as origin has them.
  func noted(on commit: String) throws -> [String] {
    let (end, text) = try gitAttempt(
      [
        "--git-dir", "\(folder)/kite.git", "notes", "--ref", "refs/notes/commit-review/fake",
        "show",
        commit,
      ], in: folder)
    return end == .exited(0) ? text.asOneLog.split(separator: "\n").map(String.init) : []
  }

  /// A line written on `commit` by hand, as `fake`'s.
  func note(_ line: String, on commit: String) throws {
    let origin = "\(folder)/kite.git"
    try git(
      [
        "--git-dir", origin, "notes", "--ref", "refs/notes/commit-review/fake", "append",
        "--message", line, commit,
      ], in: folder)
  }

  /// What `words` of git answer of the repository of findings, as its origin has it.
  func ofTheFindings(_ words: String...) throws -> String {
    try gitAnswer(["--git-dir", "\(folder)/findings.git"] + words, in: folder)
  }

  /// The ids of the findings of `kite`, in order.
  func idsOfTheFindings() throws -> [String] {
    try ofTheFindings("ls-tree", "-r", "--name-only", "main", "kite/").split(separator: "\n")
      .filter { $0.hasSuffix(".md") }.map { String($0.dropLast(3)) }
  }
}

/// `findings` are the files of the repository of findings, by their paths.
func withAReviewedRepository(
  _ files: [String: String] = ["README.md": "kite\n"], findings: [String: String] = [:],
  _ work: (ReviewedRepository) throws -> Void
) throws {
  try besideTheStandIns(files) { checkout, home, environment in
    let reviewed = ReviewedRepository(checkout: checkout, home: home, environment: environment)
    let folder = reviewed.folder
    let seed = "\(folder)/findings"
    try write(findings.merging(["README.md": "findings\n"]) { given, _ in given }, in: seed)
    try git(["init", "--quiet", "--initial-branch=main"], in: seed)
    try commit("first", in: seed)
    for (name, seed) in [("kite.git", checkout), ("findings.git", seed)] {
      try git(
        ["init", "--quiet", "--bare", "--initial-branch=main", "\(folder)/\(name)"], in: folder)
      try git(["remote", "add", "origin", "\(folder)/\(name)"], in: seed)
      try git(["push", "--quiet", "origin", "main"], in: seed)
    }
    try git(["fetch", "--quiet", "origin"], in: checkout)
    try git(["remote", "set-head", "origin", "main"], in: checkout)
    try write(
      [
        "prompt.md": "Review it.\n", "tell": "#!/bin/sh\necho \"$2\" >\"${0%/*}/told\"\n",
        ".config/one-gate/review.json": """
        {"findings": "\(folder)/findings.git", "shown": [], "memory": "24G",
         "reviewers": [{"name": "fake", "model": "a-model", "program": "/bin/sh", "words": ["{prompt}"],
           "copied": [], "marks": [], "environment": {}, "plan-prompt": "\(home)/prompt.md",
           "range-prompt": "\(home)/prompt.md", "quota-spent": "QUOTA SPENT",
           "tell": ["\(home)/tell", "{repository}", "{message}"], "at-once": 1}]}
        """,
      ], in: home)
    try makeExecutable("\(home)/tell")
    try work(reviewed)
  }
}
