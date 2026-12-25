import Foundation

/// `work` given a repository of its own that borrows the objects of `clone` and has none of its config and none of a
/// template's, and the variables that keep the user's and the machine's config and attributes out too (`noConfigOfTheUser`):
/// what git writes from it is each file as committed, but for a line's end, an encoding or an $Id$ that the commit's own
/// .gitattributes asks for in a checkout. A clone's config may name programs git runs on a file as it writes it (a filter's
/// smudge, a diff's textconv), and where `git-crypt unlock` was run those give a secret in plain text.
func withCommittedBytes<Made>(
  of clone: String, _ work: (_ repository: String, _ environment: [String: String]) throws -> Made
) throws -> Made {
  let common = try answer(
    git(["rev-parse", "--path-format=absolute", "--git-common-dir"]), in: clone)
  return try inFolder { folder in
    let borrowed = "\(folder)/borrowed"
    _ = try answer(
      gitThatMakesARepository(.initialized, [borrowed]),
      environment: .ofThisProcess(adding: noConfigOfTheUser))
    try Data("\(common)/objects\n".utf8).write(
      to: URL(fileURLWithPath: "\(borrowed)/.git/objects/info/alternates"))
    return try work(borrowed, noConfigOfTheUser)
  }
}

/// git's variables by which nothing of the user's or the machine's changes what it writes: neither's config is read, nor a
/// setting that the environment gives, by its count or as `git -c` hands it on, but the one here; and neither's attributes,
/// which git reads with no setting at all (/etc/gitattributes, and git/attributes in $XDG_CONFIG_HOME or ~/.config), and by
/// which a file may be binary or its lines end otherwise. It is for a git that asks nobody for anything, as it is given no
/// proxy, no credential and no safe.directory. The repository's own config and attributes are read, so one is made for it
/// (`gitThatMakesARepository`).
let noConfigOfTheUser = [
  "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_PARAMETERS": "",
  "GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "core.attributesFile",
  "GIT_CONFIG_VALUE_0": "/dev/null", "GIT_ATTR_NOSYSTEM": "1",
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
