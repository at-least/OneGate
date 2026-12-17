import Foundation

/// A public repository names none of its owner's private ones: not in a file, a path or a commit's message. GitHub
/// gives the names at each run (`privateRepositories`, `owner/name` each), so no list of them is written anywhere;
/// what a push would publish (each commit origin lacks, with its message, and what is not yet committed) is read for
/// them, and a name that stands in origin's tree already is taken as a word of the repository's own (a common word
/// that names a repository too). Where they cannot be had, as on GitHub's machines or in a container, the check says
/// so and passes.
package func refuseNamesOfPrivateRepositories(
  repository: String, say: (Line) -> Void,
  privateRepositories listed: () throws -> [String] = privateRepositoriesGitHubGives
) throws {
  let began = ContinuousClock.now
  func skipped(_ why: String) {
    say(.passed("gate: no private repository's name was looked for, as \(why)"))
  }
  guard
    let url = try? answer(git(["remote", "get-url", "origin"]), in: repository),
    let name = gitHubName(ofOrigin: url)
  else { return skipped("origin is no repository on GitHub") }
  let privateRepositories: [String]
  do {
    privateRepositories = try listed()
  } catch {
    return skipped("GitHub did not give them: \(error)")
  }
  if privateRepositories.contains(where: { $0.lowercased() == name.lowercased() }) {
    return skipped("\(name) is private itself")
  }
  let names = Set(privateRepositories.compactMap { $0.split(separator: "/").last?.lowercased() })
  guard let (found, ordinary) = try privateNamesUnpublished(repository: repository, names: names)
  else {
    return skipped("origin's branch is not fetched, so what a push would publish is not known")
  }
  guard found.isEmpty else {
    throw Refused(
      "\(found.joined(separator: "\n"))\neach place above names a private repository of the owner's, which "
        + "\(name), a public one, must not: say what it is in general words (an app, a user's report, a server); a "
        + "message is reworded before the push, by git commit --amend for HEAD's and git rebase's reword for an older "
        + "one's")
  }
  say(
    .passed(
      "gate: what a push would publish names none of the \(names.count) private repositories GitHub gave"
        + (ordinary.isEmpty
          ? ""
          : ", but for \(ordinary.joined(separator: " ")), taken as words of the repository's own as origin's tree "
            + "holds them: one that names the private repository there is mended in the tree")
        + " (\(seconds(since: began))s)"))
}

/// The `owner/name` of each private repository the user gh is logged in as can see, of every owner; a network that
/// stalls ends it in seconds, as each gate test asks it.
package func privateRepositoriesGitHubGives() throws -> [String] {
  guard (try? programOnPath("gh")) != nil else {
    throw Refused("this machine has no gh, which asks GitHub for them")
  }
  return try answer(
    [
      "gh", "api", "--paginate", "user/repos?visibility=private&per_page=100", "--jq",
      ".[].full_name",
    ],
    stoppingAfter: 30
  ).split(separator: "\n").map(String.init)
}

/// Where each of `names` stands in what a push to origin would publish, as `<place>: <name>`: each commit origin
/// lacks, its message and the lines and paths it adds, then what is not yet committed. Nil where origin has no branch
/// of HEAD's history fetched. `ordinary` are those of `names` that origin's tree holds, which are not looked for.
func privateNamesUnpublished(repository: String, names: Set<String>) throws -> (
  found: [String], ordinary: [String]
)? {
  guard let published = try publishedBranch(of: repository) else { return nil }
  let ordinary = try wordsStanding(in: published, among: names, repository: repository)
  let sought = names.subtracting(ordinary)
  func found(_ text: String, at place: String) -> [String] {
    privateNamesIn(text, among: sought).map { "\(place): \($0)" }
  }
  let commits = try answer(
    git(["rev-list", "--reverse", "HEAD", "--not", "--remotes=origin"]), in: repository
  ).split(separator: "\n").map(String.init)
  var places: [String] = []
  for commit in commits {
    let short = try answer(git(["rev-parse", "--short", commit]), in: repository)
    let message = try answer(git(["log", "-1", "--format=%B", commit]), in: repository)
    places += found(message, at: "commit \(short)'s message")
    let patch = try answer(
      git(["show", "--format=", "--no-color", "--no-ext-diff", "--unified=0", commit]),
      in: repository)
    places += added(in: patch).flatMap { line in
      found(
        line.text, at: "commit \(short), \(line.file)\(line.at.map { ":\($0)" } ?? ", its path")")
    }
  }
  let uncommitted = try answer(
    git(["diff", "HEAD", "--no-color", "--no-ext-diff", "--unified=0"]), in: repository)
  places += added(in: uncommitted).flatMap { line in
    found(
      line.text,
      at:
        "\(line.file)\(line.at.map { ":\($0)" } ?? ""), not committed\(line.at == nil ? ", its path" : "")"
    )
  }
  let untracked = try answer(
    git(["ls-files", "-z", "--others", "--exclude-standard"]), in: repository
  ).split(separator: "\0").map(String.init)
  for path in untracked {
    places += found(path, at: "\(path), not committed, its path")
    // a file that is not text holds no words
    if let text = try? String(contentsOfFile: "\(repository)/\(path)", encoding: .utf8),
      !text.contains("\0")
    {
      for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false)
        .enumerated()
      {
        places += found(String(line), at: "\(path):\(index + 1), not committed")
      }
    }
  }
  return (places, ordinary.sorted())
}

/// origin's branch that the push goes to: its HEAD's, else main.
private func publishedBranch(of repository: String) throws -> String? {
  for ref in ["refs/remotes/origin/HEAD", "refs/remotes/origin/main"] {
    let (end, _) = try attempt(git(["rev-parse", "--verify", "--quiet", ref]), in: repository)
    if end == .exited(0) { return ref }
  }
  return nil
}

/// Those of `names` that stand as words in the tree of `ref`.
private func wordsStanding(in ref: String, among names: Set<String>, repository: String) throws
  -> Set<String>
{
  guard !names.isEmpty else { return [] }
  let (end, lines) = try attempt(
    git(["grep", "-I", "-h", "-i", "-w", "-F"] + names.sorted().flatMap { ["-e", $0] } + [ref]),
    in: repository)
  // git grep ends with 1 where nothing matches
  guard end == .exited(0) else { return [] }
  return Set(privateNamesIn(lines, among: names))
}

/// The lines a patch adds, each with its file and line, and the path of each file it adds, of no line.
private func added(in patch: String) -> [(file: String, at: Int?, text: String)] {
  var file = ""
  var line = 0
  var lines: [(file: String, at: Int?, text: String)] = []
  for text in patch.split(separator: "\n", omittingEmptySubsequences: false) {
    if text.hasPrefix("+++ ") {
      file = text.hasPrefix("+++ b/") ? String(text.dropFirst("+++ b/".count)) : ""
      if !file.isEmpty { lines.append((file, nil, file)) }
    } else if text.hasPrefix("@@ "),
      // @@ -<old>,<count> +<new>,<count> @@
      let start = text.split(separator: " ").dropFirst(2).first?.dropFirst()
        .split(separator: ",").first.flatMap({ Int($0) })
    {
      line = start
    } else if text.hasPrefix("+") {
      lines.append((file, line, String(text.dropFirst())))
      line += 1
    }
  }
  return lines
}

/// Each of `names` that `text` holds as a word of its own, in any case, once, in the order they first stand: a word
/// runs over letters, digits, `_` and `-`, so a name inside a longer word or a longer hyphened name is not it.
func privateNamesIn(_ text: String, among names: Set<String>) -> [String] {
  var found: [String] = []
  let words = text.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
  for word in words {
    let name = word.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    if names.contains(name), !found.contains(name) { found.append(name) }
  }
  return found
}

/// `owner/name` of a GitHub origin, by ssh or https; nil for any other host.
func gitHubName(ofOrigin url: String) -> String? {
  let path = url.wholeMatch(
    of: /(?:git@github\.com:|(?:https|ssh):\/\/(?:git@)?github\.com\/)(.+?)(?:\.git)?\/?/)
  return path.map { String($0.1) }
}
