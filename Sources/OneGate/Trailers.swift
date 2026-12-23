import Foundation

/// The trailers each commit's message ends with: what the gate ran and what nothing ran.
let trailersOfACommit = ["Gate", "Untested"]

/// Each commit a push would publish (`unpublishedCommits`) ends its message with the trailers `trailersOfACommit`, as
/// git reads a commit message's trailers (the `%(trailers)` of git log, `git interpret-trailers --parse --no-divider`;
/// with no `--no-divider` it reads a mailed patch, whose message ends at a `---` line): a blank line before the last
/// paragraph, and each of its lines a trailer, so a paragraph of prose run into them, a blank line between them and the
/// attribution lines, or a trailer wrapped onto a line that starts with no space leaves git none. Read in every
/// repository, as each of the owner's commits ends so, whatever else is checked of it. Where origin's branch is not
/// fetched the check says so and passes.
package func refuseMessagesWithoutTheirTrailers(repository: String, say: (Line) -> Void) throws {
  let began = ContinuousClock.now
  guard let commits = try unpublishedCommits(repository: repository) else {
    say(
      .passed(
        "gate: no commit's message was read for its trailers, as origin's branch is not fetched, so what a push "
          + "would publish is not known"))
    return
  }
  try refuseWithoutTheirTrailers(commits, in: repository)
  say(
    .passed(
      commits.isEmpty
        ? "gate: no commit waits for a push, so no message was read for its trailers"
        : "gate: the "
          + (commits.count == 1
            ? "message of the 1 commit a push would publish ends"
            : "messages of the \(commits.count) commits a push would publish end")
          + " with \(trailersOfACommit.map { "\($0):" }.joined(separator: " and ")) trailers (\(seconds(since: began))s)"
    ))
}

/// `one-gate trailers <commit>…`, for a hook before each push: the gate passes over a commit that any branch of origin
/// holds, as a forced push alone would mend it, so one pushed to a branch before its gate ran is refused here or nowhere.
/// `folder` may be in a bare repository, which some push from.
func refuseCommitsWithoutTheirTrailers(_ words: [String], in folder: String, say: (Line) -> Void)
  throws
{
  let began = ContinuousClock.now
  guard !words.isEmpty else {
    throw Refused("one-gate trailers is given no commit: \(usage(of: "trailers"))")
  }
  let (held, repository) = try attempt(git(["rev-parse", "--absolute-git-dir"]), in: folder)
  guard held == .exited(0) else {
    throw Refused(
      "no git repository holds \(folder): run one-gate trailers in the commits' (git rev-parse ended with \(held): "
        + "\(repository))")
  }
  let commits = try words.map { word in
    let (end, commit) = try attempt(
      git(["rev-parse", "--verify", "--quiet", "\(word)^{commit}"]), in: folder)
    guard end == .exited(0) else {
      throw Refused("one-gate trailers takes commits, and \(word) names none of \(repository)")
    }
    return commit
  }
  try refuseWithoutTheirTrailers(commits, in: folder)
  say(
    .passed(
      "one-gate trailers: the "
        + (commits.count == 1 ? "message of" : "messages of the \(commits.count) commits")
        + " \(commits.map { String($0.prefix(12)) }.joined(separator: " "))"
        + (commits.count == 1 ? " ends" : " end")
        + " with \(trailersOfACommit.map { "\($0):" }.joined(separator: " and ")) trailers (\(seconds(since: began))s)"
    ))
}

/// Whether what a trailer says stands there until its writer knows better: `GATE1`, `TODO: the count`, `to be written`.
/// Of a `Gate:` one word alone is no command with its end, nor is what begins as one yet to run; `none` is an answer to
/// either.
private func isAPlaceholder(_ value: String, of trailer: String) -> Bool {
  let said = value.lowercased().trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
  if said == "none" { return false }
  // GATE1, or GATE1, GATE2
  let isTheTrailersName = said.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).allSatisfy {
    $0.hasPrefix(trailer.lowercased()) && $0.dropFirst(trailer.count).allSatisfy(\.isNumber)
  }
  if isTheTrailersName { return true }
  if trailer == "Gate" {
    return !said.contains(/\s/) || said.contains(/^(?:(?:todo|tbd|fixme|xxx)\b|to be [a-z])/)
  }
  return said.contains(
    /^(?:(?:todo|tbd|fixme|xxx)(?: later)?(?::.*)?|to be (?:written|filled in|done|added|determined|decided|run))$/
  )
}

private func refuseWithoutTheirTrailers(_ commits: [String], in repository: String) throws {
  var off: [String] = []
  for commit in commits {
    let read = try answer(
      git(["log", "-1", "--format=%h %s%x00%(trailers:only,unfold)", commit]), in: repository)
    let parts = read.split(separator: "\0", maxSplits: 1, omittingEmptySubsequences: false)
    let trailers = (parts.count == 2 ? parts[1] : "").split(separator: "\n").map { line in
      let said = line.split(separator: ":", maxSplits: 1).map {
        $0.trimmingCharacters(in: .whitespaces)
      }
      return (key: said.first ?? "", value: said.dropFirst().first ?? "")
    }
    let missing = trailersOfACommit.filter { key in !trailers.contains { $0.key == key } }
    for (key, value) in trailers
    where trailersOfACommit.contains(key) && isAPlaceholder(value, of: key) {
      off.append(
        "commit \(parts[0]): \(key): says \(value), which stands in place of an answer: "
          + (key == "Gate"
            ? "write the commands that ran and the line of their output that tells how they ended (Gate: one-gate test "
              + "(exit 0: 12 tests)), or none"
            : "write what nothing ran, or none"))
    }
    if !missing.isEmpty {
      off.append(
        "commit \(parts[0]): git reads no \(missing.map { "\($0):" }.joined(separator: " and ")) trailer in its "
          + "message")
    }
  }
  guard off.isEmpty else {
    throw Refused(
      "\(off.joined(separator: "\n"))\neach commit's message ends with "
        + "\(trailersOfACommit.map { "\($0):" }.joined(separator: ", ")) and the attribution lines (Co-Authored-By:) as "
        + "git trailers: one last paragraph after a blank line, with no blank line between them and each trailer on "
        + "one line (a line that goes on with no space first ends the trailers); git log -1 --format=%B <commit> | "
        + "git interpret-trailers --parse --no-divider shows what git reads. Reword each before the push: git "
        + "commit --amend for the last commit, a rebase that rewords for an earlier one; a merge or a revert git "
        + "writes has no trailers, so give it its message: git merge -m or -F, or git revert --no-commit, then git "
        + "commit -F")
  }
}
