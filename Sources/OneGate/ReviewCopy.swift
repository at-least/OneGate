import Foundation

/// `work` given a repository of its own that borrows the objects of `clone` and has none of its config and none of a
/// template's, and the variables that keep the user's and the machine's config and attributes out too (`noConfigOfTheUser`):
/// what git writes from it is each file as committed, but for a line's end, an encoding or an $Id$ that the commit's own
/// .gitattributes asks for in a checkout. A clone's config may name programs git runs on a file as it writes it (a filter's
/// smudge, a diff's textconv), and where `git-crypt unlock` was run those give a secret in plain text. It asks nobody for an
/// object that a partial clone lacks.
func withCommittedBytes<Made>(
  of clone: String, _ work: (_ repository: String, _ environment: [String: String]) throws -> Made
) throws -> Made {
  try inFolder { folder in
    let borrowed = "\(folder)/borrowed"
    try makeARepository(borrowed, borrowingTheObjectsOf: clone)
    return try work(borrowed, noConfigOfTheUser)
  }
}

/// The repository of `withCommittedBytes`, made at `folder`, which is not there yet. Its ids are of the clone's kind, as it
/// reads no object of another. Of a shallow clone it has the list of the commits whose parents the clone lacks, without
/// which git reads none of those commits; that list hides nothing, as each of them is then one that adds all it holds.
func makeARepository(_ folder: String, borrowingTheObjectsOf clone: String) throws {
  let places = try answer(
    git([
      "rev-parse", "--path-format=absolute", "--git-path", "objects", "--git-path", "shallow",
    ]), in: clone
  ).split(separator: "\n").map(String.init)
  guard places.count == 2 else {
    throw Refused(
      "the objects of \(clone) cannot be borrowed, as the path of its git folder holds a line's end: move the clone to "
        + "another folder")
  }
  _ = try answer(
    gitThatMakesARepository(
      .initialized, ["--object-format=\(try kindOfIds(in: clone))", folder]),
    environment: .ofThisProcess(adding: noConfigOfTheUser))
  try Data("\(places[0])\n".utf8).write(
    to: URL(fileURLWithPath: "\(folder)/.git/objects/info/alternates"))
  if FileManager.default.fileExists(atPath: places[1]) {
    try FileManager.default.copyItem(atPath: places[1], toPath: "\(folder)/.git/shallow")
  }
}

/// What the ids of a repository are made by, sha1 or sha256, as git's --object-format takes it.
func kindOfIds(in repository: String) throws -> String {
  try answer(git(["rev-parse", "--show-object-format"]), in: repository)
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
