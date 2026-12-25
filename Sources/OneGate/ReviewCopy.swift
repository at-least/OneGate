import Foundation

/// `work` given a repository of its own that borrows the objects of `clone` and has none of its config, and the variables
/// that keep the user's and the machine's config out too: what git writes from it is each file as committed. A clone's
/// config may name programs git runs on a file as it writes it (a filter's smudge, a diff's textconv), and where
/// `git-crypt unlock` was run those give a secret in plain text.
func withCommittedBytes<Made>(
  of clone: String, _ work: (_ repository: String, _ environment: [String: String]) throws -> Made
) throws -> Made {
  let common = try answer(
    git(["rev-parse", "--path-format=absolute", "--git-common-dir"]), in: clone)
  return try inFolder { folder in
    let borrowed = "\(folder)/borrowed"
    _ = try answer(
      git(["init", "--quiet", borrowed]), environment: .ofThisProcess(adding: noConfigOfTheUser))
    try Data("\(common)/objects\n".utf8).write(
      to: URL(fileURLWithPath: "\(borrowed)/.git/objects/info/alternates"))
    return try work(borrowed, noConfigOfTheUser)
  }
}

/// git's variables that leave the user's config and the machine's unread, and the settings that the environment gives, by
/// their count or as `git -c` hands them on: for a git that asks nobody for anything, so that none of them is needed.
let noConfigOfTheUser = [
  "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_COUNT": "0",
  "GIT_CONFIG_PARAMETERS": "",
]

/// The files of `commit` of `clone` written into `folder` as committed (`withCommittedBytes`), without the paths left
/// out of a review. By an index, as git archive leaves out the files that .gitattributes marks export-ignore and
/// changes those it marks export-subst.
func writeTreeForReview(of commit: String, in clone: String, into folder: String) throws {
  try withCommittedBytes(of: clone) { repository, environment in
    _ = try answer(
      git(["read-tree", commit]), in: repository, environment: .ofThisProcess(adding: environment))
    _ = try answer(
      git(
        ["rm", "-r", "--quiet", "--cached", "--force", "--ignore-unmatch", "--"]
          + leftOutPathspecs(excluding: false)), in: repository,
      environment: .ofThisProcess(adding: environment))
    _ = try answer(
      git(["checkout-index", "--all", "--prefix=\(folder)/"]), in: repository,
      environment: .ofThisProcess(adding: environment))
  }
}
