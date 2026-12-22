import Foundation

/// The reviewer that the machine's file gives as `reviewer`: one agent, run in a container of its own for each
/// review. What is one user's (its program, its words, its sign-in, the prompt, the program that tells a session) is the
/// machine's to give, and this repository names none of it.
struct Reviewer: Equatable {
  /// Its name, which its notes' ref and their lines carry: `refs/notes/commit-review/<name>`.
  let name: String
  /// The model, which each note's line names, of no blank.
  let model: String
  /// The program on the machine, mounted read-only in the container as `/usr/local/bin/<name>`.
  let program: String
  /// Its words in the container, in which `{prompt}` is the prompt.
  let words: [String]
  /// Files under the home folder, copied into the reviewer's home before the review, a link's file in its place, and
  /// deleted with it: its sign-in, which an agent writes anew by a rename that a mounted file refuses, and its
  /// instructions, which the machine's own home holds as a link to another agent's.
  let copied: [String]
  /// Empty files made in the reviewer's home, which the agent looks for beside its sign-in.
  let marks: [String]
  /// The file of the own words of a plan's prompt; OneGate adds what is reviewed and how to answer.
  let planPrompt: String
  /// Words of the reviewer's output that say its quota is spent.
  let quotaSpent: String
  /// The program that tells a repository's session: `{repository}` and `{message}` in its words.
  let tell: [String]

  static let wanted =
    "{\"name\": \"<name>\", \"model\": \"<model>\", \"program\": \"<absolute path>\", \"words\": [\"<word>\", …, "
    + "\"{prompt}\"], \"copied\": [\"<path under the home>\", …], \"marks\": [\"<path under the home>\", …], "
    + "\"plan-prompt\": \"<absolute path>\", \"quota-spent\": \"<words of its output>\", \"tell\": [\"<program>\", …, "
    + "\"{repository}\", \"{message}\"]}"

  init(
    name: String, model: String, program: String, words: [String], copied: [String],
    marks: [String], planPrompt: String, quotaSpent: String, tell: [String]
  ) {
    self.name = name
    self.model = model
    self.program = program
    self.words = words
    self.copied = copied
    self.marks = marks
    self.planPrompt = planPrompt
    self.quotaSpent = quotaSpent
    self.tell = tell
  }

  init(_ value: Any, in path: String) throws {
    let wanted = "write \"reviewer\": \(Self.wanted) in \(path)"
    guard let object = value as? [String: Any] else {
      throw Refused("\(path)'s reviewer is no object: \(wanted)")
    }
    let keys = [
      "name", "model", "program", "words", "copied", "marks", "plan-prompt", "quota-spent", "tell",
    ]
    if let other = object.keys.sorted().first(where: { !keys.contains($0) }) {
      throw Refused(
        "\(path)'s reviewer has the key \(other), which onegate review does not read: \(wanted)")
    }
    func text(_ key: String) throws -> String {
      guard let given = object[key] as? String, !given.isEmpty else {
        throw Refused("\(path)'s reviewer gives no \(key): \(wanted)")
      }
      return given
    }
    func texts(_ key: String) throws -> [String] {
      guard let given = object[key] as? [String] else {
        throw Refused("\(path)'s reviewer gives no \(key) as a list of words: \(wanted)")
      }
      return given
    }
    let name = try text("name")
    let model = try text("model")
    guard name.wholeMatch(of: /[a-z0-9-]+/) != nil, model.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil
    else {
      throw Refused(
        "\(path)'s reviewer names the reviewer \(name) and the model \(model): a reviewer is a-z, 0-9 and -, and a model "
          + "letters, digits, ., _ and -, as each stands as one word in a note's line")
    }
    let words = try texts("words")
    let tell = try texts("tell")
    guard words.contains("{prompt}") else {
      throw Refused("\(path)'s reviewer has no {prompt} among its words: \(wanted)")
    }
    guard tell.contains("{repository}"), tell.contains("{message}") else {
      throw Refused(
        "\(path)'s reviewer has no {repository} and {message} among the words of tell: \(wanted)")
    }
    let inHome = try texts("copied") + texts("marks")
    if let outside = inHome.first(where: {
      $0.hasPrefix("/") || $0.split(separator: "/").contains("..")
    }) {
      throw Refused(
        "\(path)'s reviewer names \(outside), which is no path under the home folder: \(wanted)")
    }
    self.init(
      name: name, model: model, program: try text("program"), words: words,
      copied: try texts("copied"), marks: try texts("marks"), planPrompt: try text("plan-prompt"),
      quotaSpent: try text("quota-spent"), tell: tell)
  }
}

/// The paths that may hold secrets, which no reviewer is given, and the folders an agent takes a workspace's own rules
/// from: left out of the tree a review reads. A folder ends in /.
package let leftOutOfAReview = [
  "secrets/", ".ssh/", "*.env*", "*id_rsa*", "*id_ed25519*", "*id_ecdsa*", "*credentials*",
  "*keys.json*", "*.pem", "*.key", "*.p12", "*.pfx", "*.jks", "*.keystore", ".agents/", ".agent/",
  ".gemini/", ".claude/", ".mcp.json",
]

/// git's pathspecs of `leftOutOfAReview`, at any depth: the paths themselves, or each with `exclude` to leave them out
/// of what a git command reads.
func leftOutPathspecs(excluding: Bool) -> [String] {
  leftOutOfAReview.map {
    let magic = excluding ? "exclude,glob" : "glob"
    return $0.hasSuffix("/") ? ":(\(magic))**/\($0)**" : ":(\(magic))**/\($0)"
  }
}

/// A document: a file whose name ends in .md, .markdown, .txt, .rst or .adoc, or any file under a folder named docs or
/// doc. A commit whose every file is one, and which changes a plan, is reviewed as a plan.
func isADocument(_ path: String) -> Bool {
  path.firstMatch(of: /(\.(md|markdown|txt|rst|adoc)$|(^|\/)docs?\/)/) != nil
}

/// A plan, as the gate's check of plans reads one: a Markdown file in `plansFolder`.
func isAPlan(_ path: String) -> Bool {
  path.hasPrefix(plansFolder) && (path.hasSuffix(".md") || path.hasSuffix(".markdown"))
}

/// What a review gave, in OneGate's own words: a note is on origin, which may be public, and holds nothing a reviewer
/// wrote.
enum PlanReviewEnd: Equatable {
  case points(Int)
  case quotaSpent
  case failed(String)
}

/// The line a plan's review appends to the note of the commit it reviewed, which the check of plans reads
/// (`isAFinishedPlanReview`, `isAPlanReviewWithNoQuota`): `<reviewer> <model> plan <parent>..<commit> <points>`, or
/// `failed: <why>` in place of the points; the parent is `<commit>^`, or `none` for a first commit.
func planNoteLine(
  _ reviewer: Reviewer, commit: String, isFirst: Bool, end: PlanReviewEnd
) -> String {
  let given =
    switch end {
    case .points(let points): String(points)
    case .quotaSpent: "failed: \(reviewer.name)'s quota is spent"
    case .failed(let why):
      "failed: " + why.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
  return
    "\(reviewer.name) \(reviewer.model) plan \(isFirst ? "none" : "\(commit)^")..\(commit) \(given)"
}

/// How a review ended, from its answer: the count its last line gives where it exited 0, else a spent quota where its
/// output says so, else a failure in OneGate's words. A finished answer may quote the words of a spent quota.
func planReviewEnd(_ ended: End, answer: String, quotaSpent: String) -> PlanReviewEnd {
  let last = answer.split(separator: "\n").last { !$0.allSatisfy(\.isWhitespace) } ?? ""
  if ended == .exited(0), let count = last.wholeMatch(of: /\s*Points raised: ([0-9]+)\s*/) {
    return .points(Int(count.output.1) ?? 0)
  }
  if answer.contains(quotaSpent) { return .quotaSpent }
  guard ended == .exited(0) else { return .failed("the reviewer ended with \(ended)") }
  return .failed("its answer does not end with the line Points raised: <n>")
}

/// The prompt: the machine's words, then what is reviewed and how to answer, which OneGate reads.
func planPrompt(own: String, repository: String, commit: String, plans: [String]) -> String {
  let leftOut = leftOutOfAReview.joined(separator: " ")
  return own.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + """
    The repository is \(repository), and the commit \(commit) adds or changes its plan\(plans.count == 1 ? "" : "s") \
    \(plans.joined(separator: ", ")). Your working folder is the repository at that commit, read-only, with the paths \
    that may hold secrets left out (\(leftOut)).

    Start each point with a heading line of its own, `### <n>. <one-line title>`, numbered from 1 in order. Nothing \
    found is a normal answer. The last line of your answer is `Points raised: <n>`, the number of points (0 for \
    nothing found).
    """
}

/// What a container's run is given: its image, the reviewer's home, its tree, and how long it may run.
private let reviewImageFile = """
  FROM debian:13-slim
  RUN apt-get update && apt-get install --yes --no-install-recommends ca-certificates git ripgrep \\
    && rm -rf /var/lib/apt/lists/*
  """
private let reviewBound = 45 * 60

/// `onegate review plan <commit>`, in a checkout of the repository: the plan the pushed commit adds or changes, in a
/// commit of documents alone, reviewed by the machine's reviewer of plans in a container, its note appended on origin's
/// `refs/notes/commit-review/<reviewer>`, and its points told to the repository's session. A quota spent is noted so,
/// and holds no work back; any other failure is noted and refused, as it can be mended.
func reviewPlan(
  _ given: String, in folder: String, home: String, say: (Line) -> Void
) throws {
  let began = ContinuousClock.now
  let reviewer = try ReviewMachineFile(home: home).givenReviewer()
  let root = try Repository(holding: folder).root
  let repository = try reviewedName(of: root)
  say(
    .passed(
      "onegate review: the plan of \(given) in \(root), by \(reviewer.name) (\(reviewer.model))"))
  let fetched = try attempt(
    git(["fetch", "--quiet", "origin"]), in: root, stoppingAfter: networkBound)
  guard fetched.end == .exited(0) else {
    throw Refused(
      "git fetch origin in \(root) ended with \(fetched.end): \(why(fetched.text)); a plan is reviewed as origin "
        + "holds it, so mend the fetch and run the command again")
  }
  let found = try attempt(git(["rev-parse", "--verify", "--quiet", "\(given)^{commit}"]), in: root)
  guard found.end == .exited(0), !found.text.isEmpty else {
    throw Refused(
      "there is no commit \(given) in \(root): push it, fetch it, then run the command again")
  }
  let commit = found.text
  let branches = try answer(
    git(["branch", "--remotes", "--contains", commit, "--format=%(refname)"]), in: root)
  guard branches.split(separator: "\n").contains(where: { $0.hasPrefix("refs/remotes/origin/") })
  else {
    throw Refused(
      "commit \(commit.prefix(12)) is on no branch of origin: push it, then run the command again")
  }
  let parents =
    try answer(git(["rev-list", "--parents", "-n", "1", commit]), in: root)
    .split(separator: " ").count - 1
  guard parents <= 1 else {
    throw Refused(
      "commit \(commit.prefix(12)) is a merge, whose files no review reads as a plan: add the plan in a commit of its "
        + "own")
  }
  let files = try answer(
    git(["diff-tree", "-r", "--root", "--no-commit-id", "--name-only", "--no-renames", commit]),
    in: root
  ).split(separator: "\n").map(String.init)
  let plans = files.filter(isAPlan)
  let others = files.filter { !isADocument($0) }
  guard !plans.isEmpty, others.isEmpty else {
    throw Refused(
      plans.isEmpty
        ? "commit \(commit.prefix(12)) changes no plan, a Markdown file in \(plansFolder): give the commit that "
          + "added the plan, which git log --diff-filter=A --format=%H -- \(plansFolder) names"
        : "commit \(commit.prefix(12)) also changes \(others.joined(separator: ", ")), which are no documents: a "
          + "plan is reviewed in a commit of documents alone, so delete it in a commit, add it again in a commit of "
          + "its own, push that, and review that commit")
  }
  for (key, path) in [("program", reviewer.program), ("plan-prompt", reviewer.planPrompt)] {
    guard path.hasPrefix("/"), FileManager.default.isReadableFile(atPath: path), !isFolder(path)
    else {
      throw Refused(
        "the machine's file \(reviewFileInHome) gives the reviewer the \(key) \(path), which is no file by its whole path "
          + "on this machine: write the path of the file")
    }
  }
  let locks = "\(home)/\(locksFolderInHome)"
  try FileManager.default.createDirectory(atPath: locks, withIntermediateDirectories: true)
  // one review of a reviewer at a time, as each shares its sign-in
  let end = try whileHolding(
    "\(locks)/review-\(reviewer.name).lock", what: "the reviews of \(reviewer.name)", say: say
  ) {
    try reviewedAndNoted(
      commit, isFirst: parents == 0, plans: plans, of: repository, in: root, by: reviewer,
      home: home, began: began, say: say)
  }
  let answer = "\(home)/\(reviewsFolderInHome)/\(repository)/\(commit)-plan-\(reviewer.name).txt"
  switch end {
  case .points(let points) where points > 0:
    let said = try String(contentsOfFile: answer, encoding: .utf8)
    let message =
      "A review of the plan \(plans.joined(separator: ", ")) of \(repository), commit \(commit.prefix(12)), by "
      + "\(reviewer.name) (\(reviewer.model)), from onegate review on \(ProcessInfo.processInfo.hostName). Weigh "
      + "each point against the plan and the code, change the plan where one holds, then build it. Its answer:\n\n"
      + said.trimmingCharacters(in: .whitespacesAndNewlines)
    let words = reviewer.tell.map {
      $0 == "{repository}" ? repository : $0 == "{message}" ? message : $0
    }
    let told = try attempt(words, stoppingAfter: networkBound)
    guard told.end == .exited(0) else {
      throw Refused(
        "the review is noted, and its points were not told: \(named(words)) ended with \(told.end): "
          + "\(why(told.text)); send \(answer) to the session of \(repository)")
    }
    say(.passed("onegate review: its \(points) points told by \(named(words))"))
  case .points: say(.passed("onegate review: it raised no point, so nobody is told"))
  case .quotaSpent:
    say(
      .passed(
        "onegate review: \(reviewer.name)'s quota is spent, which holds no work on the plan back"))
  case .failed(let why):
    throw Refused(
      "the review failed, as \(why), which is noted, and the gate holds the work the plan describes: read "
        + "\(answer), mend what it shows, and run onegate review plan \(commit) again")
  }
}

/// Under home, the folder of each review while it runs, `<repository>/<commit>-plan-<reviewer>/`, and its answer kept
/// beside it as `.txt` once it ended: the tree, the reviewer's home and its sign-in go with the folder.
package let reviewsFolderInHome = ".cache/onegate/reviews"

/// The review run and noted, under the reviewer's lock: what a killed run left first deleted (its containers, and the
/// folders of reviews, which no review outlives), then the tree, the reviewer, the answer kept, and the note.
private func reviewedAndNoted(
  _ commit: String, isFirst: Bool, plans: [String], of repository: String, in root: String,
  by reviewer: Reviewer, home: String, began: ContinuousClock.Instant, say: (Line) -> Void
) throws -> PlanReviewEnd {
  try removeWhatEndedRunsLeft(say: say)
  let reviews = "\(home)/\(reviewsFolderInHome)"
  for left in (try? FileManager.default.subpathsOfDirectory(atPath: reviews)) ?? []
  where left.split(separator: "/").count == 2 && isFolder("\(reviews)/\(left)") {
    say(.passed("onegate review: deleted \(reviews)/\(left), which a review that was ended left"))
    try FileManager.default.removeItem(atPath: "\(reviews)/\(left)")
  }
  let folderOfIt = "\(reviews)/\(repository)/\(commit)-plan-\(reviewer.name)"
  defer { try? FileManager.default.removeItem(atPath: folderOfIt) }
  let tree = "\(folderOfIt)/\(repository)"
  let reviewersHome = "\(folderOfIt)/home"
  try FileManager.default.createDirectory(atPath: tree, withIntermediateDirectories: true)
  try FileManager.default.createDirectory(atPath: reviewersHome, withIntermediateDirectories: true)
  let tar = "\(folderOfIt)/tree.tar"
  _ = try answer(
    git(["archive", "--output=\(tar)", commit, "--", "."] + leftOutPathspecs(excluding: true)),
    in: root)
  _ = try answer(["tar", "--extract", "--file", tar, "--directory", tree])
  try FileManager.default.removeItem(atPath: tar)
  let prompt = planPrompt(
    own: try String(contentsOfFile: reviewer.planPrompt, encoding: .utf8), repository: repository,
    commit: commit, plans: plans)
  let image = try reviewImage(home: home, say: say)
  let (ended, said) = try runReviewer(
    reviewer, prompt: prompt, image: image, tree: tree, repository: repository, home: home,
    reviewersHome: reviewersHome, say: say)
  let answer = "\(folderOfIt).txt"
  try Data(said.utf8).write(to: URL(fileURLWithPath: answer))
  let end = planReviewEnd(ended, answer: said, quotaSpent: reviewer.quotaSpent)
  let line = planNoteLine(reviewer, commit: commit, isFirst: isFirst, end: end)
  try appendNote(line, on: commit, of: reviewer, in: root)
  say(
    .passed(
      "onegate review: noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line); the answer is "
        + "\(answer) (\(seconds(since: began))s)"))
  return end
}

/// The name a repository's reviews are filed by, as its findings are.
private func reviewedName(of root: String) throws -> String {
  let origin = try answer(git(["remote", "get-url", "origin"]), in: root)
  var address = Substring(origin)
  while address.hasSuffix("/") { address = address.dropLast() }
  var last = String(address.split(whereSeparator: { "/:".contains($0) }).last ?? "")
  if last.hasSuffix(".git") { last = String(last.dropLast(4)) }
  guard !last.isEmpty, !last.hasPrefix("."), last.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil else {
    throw Refused(
      "\(root)'s origin \(origin) ends in no repository's name, which is letters, digits, ., _ and -, not first a dot, "
        + "as its reviews are filed by it: set the origin's address with git remote set-url origin <address>"
    )
  }
  return last
}

/// The image reviews run in, built once from `reviewImageFile` and named by its hash, under a lock, so that two
/// reviews do not build it at once.
private func reviewImage(home: String, say: (Line) -> Void) throws -> String {
  let hash = try inFolder { scratch in
    let file = "\(scratch)/Dockerfile"
    try Data(reviewImageFile.utf8).write(to: URL(fileURLWithPath: file))
    return try sha256(of: file)
  }
  let image = "onegate-review:\(hash.prefix(12))"
  let locks = "\(home)/\(locksFolderInHome)"
  try FileManager.default.createDirectory(atPath: locks, withIntermediateDirectories: true)
  return try whileHolding("\(locks)/review-image.lock", what: "the build of \(image)", say: say) {
    let there = try attempt(["docker", "image", "inspect", "--format", "{{.Id}}", image])
    if there.end == .exited(0) { return image }
    say(.passed("onegate review: building the reviews' image \(image), once"))
    try inFolder { context in
      try Data(reviewImageFile.utf8).write(to: URL(fileURLWithPath: "\(context)/Dockerfile"))
      try passing(
        ["docker", "build", "--progress=plain", "--pull", "--tag", image, context],
        stoppingAfter: 20 * 60, marks: failureMarks + ["ERROR:"],
        fix:
          "the reviews' image is not built: mend what docker's words above name, then run the command again"
      )
    }
    return image
  }
}

/// The reviewer run in a container of its own: the tree read-only, its home with a copy of its sign-in, docker's own
/// network, and nothing else of the machine. The container is deleted after it.
private func runReviewer(
  _ reviewer: Reviewer, prompt: String, image: String, tree: String, repository: String,
  home: String, reviewersHome: String, say: (Line) -> Void
) throws -> (End, String) {
  for file in reviewer.copied {
    let copy = "\(reviewersHome)/\(file)"
    try FileManager.default.createDirectory(
      atPath: (copy as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    guard FileManager.default.fileExists(atPath: "\(home)/\(file)") else {
      throw Refused(
        "there is no \(home)/\(file), which the machine's file names for \(reviewer.name) to be copied: sign it in on "
          + "this machine first where it is its sign-in, else write the file")
    }
    // the file a link names, as the link's own path is not in the container
    let resolved = URL(fileURLWithPath: "\(home)/\(file)").resolvingSymlinksInPath().path
    try FileManager.default.copyItem(atPath: resolved, toPath: copy)
  }
  for mark in reviewer.marks {
    let path = "\(reviewersHome)/\(mark)"
    try FileManager.default.createDirectory(
      atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try Data().write(to: URL(fileURLWithPath: path))
  }
  // the account the container runs as, which an agent looks up for its home
  let passwd = "\(reviewersHome)/../passwd"
  try Data("reviewer:x:\(getuid()):\(getgid())::/home/reviewer:/bin/sh\n".utf8).write(
    to: URL(fileURLWithPath: passwd))
  // labelled as a full run's, so that the next run deletes one whose run was killed
  let name = "onegate-review-\(getpid())-\(UUID().uuidString.prefix(8).lowercased())"
  let words =
    [
      "docker", "run", "--rm", "--name", name, "--label", "\(ownerLabel)=\(getpid())", "--init",
      "--network", "bridge", "--memory", "8g", "--memory-swap", "8g", "--cpu-shares", "256",
      "--user", "\(getuid()):\(getgid())", "--env", "HOME=/home/reviewer",
      "--volume", "\(passwd):/etc/passwd:ro", "--volume", "\(reviewersHome):/home/reviewer",
      "--volume", "\(tree):/review/\(repository):ro", "--volume",
      "\(reviewer.program):/usr/local/bin/\(reviewer.name):ro", "--workdir",
      "/review/\(repository)",
      image, reviewer.name,
    ] + reviewer.words.map { $0 == "{prompt}" ? prompt : $0 }
  say(
    .passed(
      "onegate review: \(reviewer.name) reviews in the container \(name), for \(reviewBound / 60) minutes at most"
    ))
  // one that a bound or a signal ended may stand; the copy of the sign-in goes with the review's folder
  defer { _ = try? attempt(["docker", "rm", "--force", name]) }
  return try attempt(words, stoppingAfter: reviewBound)
}

/// Appends `line` to the note of `commit` in origin's ref of the reviewer, as origin has it, and pushes that. It is
/// written in a ref of OneGate's own, deleted after, so that a push origin refuses leaves no line in the checkout that its
/// gate would read as a review.
private func appendNote(
  _ line: String, on commit: String, of reviewer: Reviewer, in root: String
) throws {
  let ref = "\(reviewNotesOnOrigin)\(reviewer.name)"
  let writing = "refs/notes/onegate-review-writing/\(reviewer.name)"
  defer { _ = try? attempt(git(["update-ref", "-d", writing]), in: root) }
  _ = try attempt(git(["update-ref", "-d", writing]), in: root)
  let there = try answer(git(["ls-remote", "origin", ref]), in: root, stoppingAfter: networkBound)
  if !there.isEmpty {
    _ = try answer(
      git(["fetch", "--quiet", "--no-tags", "--refmap=", "origin", "+\(ref):\(writing)"]), in: root,
      stoppingAfter: networkBound)
  }
  _ = try answer(
    git([
      "-c", "user.name=onegate", "-c", "user.email=onegate@localhost", "notes", "--ref", writing,
      "append", "--message", line, commit,
    ]), in: root)
  let pushed = try attempt(
    git(["push", "--quiet", "origin", "\(writing):\(ref)"]), in: root, stoppingAfter: networkBound)
  guard pushed.end == .exited(0) else {
    throw Refused(
      "the note \(line) was not pushed to origin's \(ref): git push ended with \(pushed.end): \(why(pushed.text)); "
        + "run onegate review plan \(commit) again once that is mended")
  }
}

/// The commits of a clone that add a plan standing on a branch of origin, in a commit of documents alone, and have no
/// plan's review by `reviewer` noted, finished or failed, in origin's notes: what the gate would hold work back for.
/// Another reviewer's lines are passed over, as the gate takes a finished review of any. Origin and its notes are
/// fetched first. A failed review is not run again here, as its failure is to be mended first, nor one whose quota was
/// spent, which holds no work back, as each run would note it again while the quota stays spent.
func plansToReview(in clone: String, by reviewer: String) throws -> [String] {
  _ = try answer(
    git(["fetch", "--quiet", "--prune", "origin"]), in: clone, stoppingAfter: networkBound)
  let notes = try fetchReviewNotes(repository: clone, bound: networkBound)
  guard notes.isEmpty else { throw Refused(notes) }
  let branches = try answer(
    git(["for-each-ref", "--format=%(refname)", "refs/remotes/origin/"]), in: clone
  ).split(separator: "\n").map(String.init).filter { $0 != "refs/remotes/origin/HEAD" }
  var commits: [String] = []
  for branch in branches {
    let standing = try answer(
      git(["ls-tree", "-r", "--name-only", branch, "--", plansFolder]), in: clone
    ).split(separator: "\n").map(String.init).filter(isAPlan)
    for plan in standing {
      let added = try commitThatAdded(plan, inHistoryOf: branch, repository: clone)
      guard !added.isEmpty, !commits.contains(added) else { continue }
      let parents =
        try answer(git(["rev-list", "--parents", "-n", "1", added]), in: clone)
        .split(separator: " ").count - 1
      let files = try answer(
        git(["diff-tree", "-r", "--root", "--no-commit-id", "--name-only", "--no-renames", added]),
        in: clone
      ).split(separator: "\n").map(String.init)
      // a merge, or a commit beside code, is refused by the gate with its own fix, and reviewed as no plan
      guard parents <= 1, !files.isEmpty, files.allSatisfy(isADocument) else { continue }
      let lines = try reviewLines(of: added, repository: clone)
      if lines.contains(where: { isOfAPlan($0) && $0.hasPrefix("\(reviewer) ") }) { continue }
      commits.append(added)
    }
  }
  return commits
}

/// `onegate review plans --each <folder of clones> [--repository <folder>]…`, for a timer of the machine that reviews
/// plans: each plan that `plansToReview` finds in each clone reviewed, one after another. A clone that cannot be looked
/// at, or a review that fails, is said and the rest go on; it ends refused where any did.
func reviewPlans(
  _ words: [String], from folder: String, home: String, say: (Line) -> Void
) throws {
  let began = ContinuousClock.now
  let reviewer = try ReviewMachineFile(home: home).givenReviewer()
  let clones = try clones(named: words, from: folder, command: "onegate review plans")
  var failed: [String] = []
  var reviewed = 0
  for clone in clones {
    do {
      guard try attempt(git(["remote", "get-url", "origin"]), in: clone).end == .exited(0) else {
        say(.passed("onegate review: \(clone) has no origin, so no plan of it is reviewed"))
        continue
      }
      let commits = try plansToReview(in: clone, by: reviewer.name)
      if commits.isEmpty { say(.passed("onegate review: \(clone): each plan has a review noted")) }
      for commit in commits {
        reviewed += 1
        do {
          try reviewPlan(commit, in: clone, home: home, say: say)
        } catch {
          // any error, so that the other plans and clones are still reviewed
          if let status = interruptedStatus {
            throw Refused("ended by a signal", end: .exited(status))
          }
          say(.failed("onegate review: \(clone) \(commit.prefix(12)): \(error)"))
          failed.append("\(clone) \(commit.prefix(12))")
        }
      }
    } catch {
      if let status = interruptedStatus { throw Refused("ended by a signal", end: .exited(status)) }
      say(.failed("onegate review: \(clone): \(error)"))
      failed.append(clone)
    }
  }
  let summary =
    "\(clones.count) clones looked at, \(reviewed) plans reviewed (\(seconds(since: began))s)"
  guard failed.isEmpty else {
    throw Refused("\(summary); failed: \(failed.joined(separator: ", ")), each said above")
  }
  say(.passed("onegate review: \(summary)"))
}
