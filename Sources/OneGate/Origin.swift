/// Origin's address as the repository's config has it, nil where it has none: what names the repository. git remote
/// get-url gives the address git connects to, which a config's url.<base>.insteadOf changes, to a mirror's folder on
/// this machine for one: a public repository on GitHub would then be taken for one that is on no GitHub, and a private
/// name in it pass.
func configuredOrigin(of repository: String) throws -> String? {
  // each address of a remote that has several, the first being the one fetched from
  try answerWhereItPasses(git(["config", "--get-all", "remote.origin.url"]), in: repository)?
    .split(separator: "\n").first.map(String.init)
}

/// The `owner/name` of origin where it is on GitHub, nil where it is not or there is none: by its address as configured,
/// or by the one git connects to, as a config may also shorten GitHub's address to a word of its own (gh:owner/name).
func originOnGitHub(of repository: String) throws -> String? {
  guard let configured = try configuredOrigin(of: repository) else { return nil }
  if let name = gitHubName(ofOrigin: configured) { return name }
  return try answerWhereItPasses(git(["remote", "get-url", "origin"]), in: repository)
    .flatMap(gitHubName(ofOrigin:))
}

/// The name a repository's reviews and findings are filed by: the last part of its origin's address, with no .git, so
/// that a worktree or a clone in any folder is filed with the repository.
func reviewedName(of root: String) throws -> String {
  guard let origin = try configuredOrigin(of: root) else {
    throw Refused(
      "\(root) has no origin, whose name its reviews and findings are filed by: git remote add origin <address>"
    )
  }
  var address = Substring(origin)
  while address.hasSuffix("/") { address = address.dropLast() }
  var last = String(address.split(whereSeparator: { "/:".contains($0) }).last ?? "")
  if last.hasSuffix(".git") { last = String(last.dropLast(4)) }
  guard !last.isEmpty, !last.hasPrefix("."), last.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil else {
    throw Refused(
      "\(root)'s origin \(origin) ends in no repository's name, which is letters, digits, ., _ and -, not first a dot, "
        + "as its reviews and findings are filed by it: set the origin's address with git remote set-url origin "
        + "<address>")
  }
  return last
}
