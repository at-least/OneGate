import Foundation

/// The folder at a repository's root whose files are plans: each is reviewed as a plan before the work it plans is built.
let plansFolder = "plans/"

/// Where commit-review writes on origin a line for each review of a commit, one ref for each kind of reviewer:
/// `<reviewer> <model> <ask> <excluded>..<tip> <points>`, or `failed: <why>` in place of the points (dotfiles'
/// commit-review/Sources/CommitReviewCore/Notes.swift, `noteLine`).
let reviewNotesOnOrigin = "refs/notes/commit-review/"

/// Where gate test fetches origin's `reviewNotesOnOrigin`, forced, so a review's line is read as origin has it whatever
/// the checkout's own notes hold. Under refs/notes/, as git notes --ref reads a ref there alone.
let reviewNotesFetched = "refs/notes/onegate-commit-review/"

/// While a plan stands in `plansFolder`, a change outside it that a push would publish or the working tree holds is
/// refused until the commit that added the plan has a finished plan review noted on it, by any reviewer: a line whose
/// ask is `plan` and whose last word is its count of points, not `failed: …`. A plan stands where the working tree,
/// HEAD or origin's branch holds it, or where a commit a push would publish added it, so the commit that builds the
/// plan and deletes it is held too. Notes are written for what origin holds alone, so a plan not yet pushed is refused
/// with that fix. Origin's notes are fetched only when a plan holds back a change, so a run with nothing unpublished
/// (on GitHub, onegate-background's) touches no network. Where origin's branch is not fetched the check says so and
/// passes.
package func refuseWorkOnPlansNotReviewed(repository: String, say: (Line) -> Void) throws {
  let began = ContinuousClock.now
  guard let commits = try unpublishedCommits(repository: repository),
    let published = try publishedBranch(of: repository)
  else {
    say(
      .passed(
        "gate: no plan's review was looked for, as origin's branch is not fetched, so what a push would publish is "
          + "not known"))
    return
  }
  func paths(_ words: [String]) throws -> Set<String> {
    Set(
      try answer(git(words), in: repository).split(separator: "\0").map(String.init).filter {
        !$0.isEmpty
      })
  }
  var plans = try paths([
    "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", plansFolder,
  ])
  for tree in ["HEAD", published] {
    plans.formUnion(try paths(["ls-tree", "-r", "-z", "--name-only", tree, "--", plansFolder]))
  }
  // a commit's files, a merge's those it took from no parent as it is
  let ofCommits = [
    "log", "--no-walk=unsorted", "--format=", "--name-only", "-z", "--no-renames",
    "--diff-merges=dense-combined",
  ]
  if !commits.isEmpty {
    plans.formUnion(try paths(ofCommits + ["--diff-filter=A"] + commits + ["--", plansFolder]))
  }
  guard !plans.isEmpty else {
    say(.passed("gate: no plan stands in \(plansFolder), so no review of one was looked for"))
    return
  }
  var changed = try paths(["diff", "HEAD", "--name-only", "-z", "--no-renames"])
    .union(try paths(["ls-files", "-z", "--others", "--exclude-standard"]))
  if !commits.isEmpty { changed.formUnion(try paths(ofCommits + commits)) }
  guard let outside = changed.sorted().first(where: { !$0.hasPrefix(plansFolder) }) else {
    say(
      .passed(
        "gate: nothing a push would publish or the working tree holds is outside \(plansFolder), so no plan's review "
          + "was looked for"))
    return
  }
  let root = try answer(git(["rev-parse", "--show-toplevel"]), in: repository)
  var fetched: String?
  var off: [String] = []
  var reviewed: [String] = []
  for plan in plans.sorted() {
    let added = try answer(
      git([
        "log", "-1", "--format=%H", "--diff-filter=A", "--no-renames", "HEAD", published, "--",
        plan,
      ]),
      in: repository)
    guard !added.isEmpty else {
      off.append(
        "\(plan) is not committed: commit it alone and push it, as commit-review reviews a plan once origin holds it"
      )
      continue
    }
    let short = try answer(git(["log", "-1", "--format=%h %s", added]), in: repository)
    guard !commits.contains(added) else {
      off.append(
        "\(plan) is added by commit \(short), which origin does not hold: push it before the work it plans, as "
          + "commit-review reviews only what origin holds")
      continue
    }
    if fetched == nil { fetched = try fetchReviewNotes(repository: repository) }
    let lines = try reviewLines(of: added, repository: repository)
    if lines.contains(where: isAFinishedPlanReview) {
      reviewed.append("\(plan) (\(short.prefix { $0 != " " }))")
      continue
    }
    let failed = lines.filter {
      $0.split(separator: " ").count > 4 && $0.split(separator: " ")[2] == "plan"
    }
    off.append(
      "\(plan), added by commit \(short), has no finished plan review noted on it in origin's \(reviewNotesOnOrigin)*"
        + (failed.isEmpty ? "" : " (\(failed.joined(separator: "; ")))")
        + (fetched.map { $0.isEmpty ? "" : "; \($0)" } ?? "")
        + ": run its review again with commit-review plan-again \(root) \(added), on the machine that reviews the "
        + "repository's commits")
  }
  guard off.isEmpty else {
    throw Refused(
      "\(off.joined(separator: "\n"))\n\(outside) and the rest of the work outside \(plansFolder) wait for the "
        + "review of each plan that stands: commit a plan alone, in a commit of documents alone (a plan committed "
        + "beside code is reviewed as code and never as a plan), push it, and its review is noted on origin once it "
        + "ends")
  }
  say(
    .passed(
      "gate: each plan in \(plansFolder) has a finished plan review noted on the commit that added it: "
        + "\(reviewed.joined(separator: ", ")) (\(seconds(since: began))s)"))
}

/// A review's line that is a plan's and ended with its points: `<reviewer> <model> plan <excluded>..<tip> <points>`.
func isAFinishedPlanReview(_ line: String) -> Bool {
  let words = line.split(separator: " ", omittingEmptySubsequences: false)
  return words.count == 5 && words[2] == "plan" && !words[4].isEmpty
    && words[4].allSatisfy { $0.isASCII && $0.isNumber }
}

/// Origin's review notes fetched into `reviewNotesFetched`: "" when fetched, else what git said, with its status.
private func fetchReviewNotes(repository: String) throws -> String {
  let (end, said) = try attempt(
    git(
      [
        "fetch", "--quiet", "--no-write-fetch-head", "origin",
        "+\(reviewNotesOnOrigin)*:\(reviewNotesFetched)*",
      ]), in: repository)
  return end == .exited(0)
    ? "" : "origin's notes were not fetched, git fetch ended with \(end): \(said)"
}

/// Every line of the review notes on `commit`, of each ref of the checkout's own and each fetched from origin.
private func reviewLines(of commit: String, repository: String) throws -> [String] {
  let refs = try answer(
    git(["for-each-ref", "--format=%(refname)", reviewNotesOnOrigin, reviewNotesFetched]),
    in: repository
  ).split(separator: "\n")
  var lines: [String] = []
  for ref in refs {
    let (end, note) = try attempt(
      git(["notes", "--ref", String(ref), "show", commit]), in: repository)
    // git notes show ends with 1 where the commit has no note in the ref
    if end == .exited(0) { lines += note.split(separator: "\n").map(String.init) }
  }
  return lines
}
