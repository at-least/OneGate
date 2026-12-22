import Foundation

/// One of the reviewers that the machine's file gives in `reviewers`: an agent, run in a container of its own for each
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
  /// The variables the reviewer is given, each by the name of the variable of onegate's own environment its value is
  /// read from, so that a sign-in given as a key stands in no file of the machine's and in no word of a command. For an
  /// agent whose sign-in is renewed in use, a copy of which would end the machine's own.
  let environment: [String: String]
  /// Empty files made in the reviewer's home, which the agent looks for beside its sign-in.
  let marks: [String]
  /// The file of the own words of a plan's prompt; OneGate adds what is reviewed and how to answer.
  let planPrompt: String
  /// The file of the own words of a range's prompt.
  let rangePrompt: String
  /// Words of the reviewer's output that say its quota is spent.
  let quotaSpent: String
  /// The program that tells a repository's session: `{repository}` and `{message}` in its words.
  let tell: [String]

  static let wanted =
    "{\"name\": \"<name>\", \"model\": \"<model>\", \"program\": \"<absolute path>\", \"words\": [\"<word>\", …, "
    + "\"{prompt}\"], \"copied\": [\"<path under the home>\", …], \"marks\": [\"<path under the home>\", …], "
    + "\"environment\": {\"<variable>\": \"<the variable of onegate's environment that holds it>\", …}, "
    + "\"plan-prompt\": \"<absolute path>\", \"range-prompt\": \"<absolute path>\", \"quota-spent\": \"<words of its output>\", \"tell\": [\"<program>\", …, "
    + "\"{repository}\", \"{message}\"]}"

  init(
    name: String, model: String, program: String, words: [String], copied: [String],
    marks: [String], environment: [String: String], planPrompt: String, rangePrompt: String,
    quotaSpent: String, tell: [String]
  ) {
    self.name = name
    self.model = model
    self.program = program
    self.words = words
    self.copied = copied
    self.marks = marks
    self.environment = environment
    self.planPrompt = planPrompt
    self.rangePrompt = rangePrompt
    self.quotaSpent = quotaSpent
    self.tell = tell
  }

  /// The `number`th of the list that `path` gives.
  init(_ value: Any, number: Int, in path: String) throws {
    let wanted = "write each of \"reviewers\" as \(Self.wanted) in \(path)"
    guard let object = value as? [String: Any] else {
      throw Refused("number \(number) of \(path)'s reviewers is no object: \(wanted)")
    }
    let which =
      "\(path)'s reviewer " + (object["name"].flatMap { $0 as? String } ?? "number \(number)")
    let keys = [
      "name", "model", "program", "words", "copied", "marks", "environment", "plan-prompt",
      "range-prompt", "quota-spent", "tell",
    ]
    if let other = object.keys.sorted().first(where: { !keys.contains($0) }) {
      throw Refused(
        "\(which) has the key \(other), which onegate review does not read: \(wanted)")
    }
    func text(_ key: String) throws -> String {
      guard let given = object[key] as? String, !given.isEmpty else {
        throw Refused("\(which) gives no \(key): \(wanted)")
      }
      return given
    }
    func texts(_ key: String) throws -> [String] {
      guard let given = object[key] as? [String] else {
        throw Refused("\(which) gives no \(key) as a list of words: \(wanted)")
      }
      return given
    }
    let name = try text("name")
    let model = try text("model")
    guard name.wholeMatch(of: /[a-z0-9-]+/) != nil, model.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil
    else {
      throw Refused(
        "\(which) has the name \(name) and the model \(model): a name is of a-z, 0-9 and -, and a model of "
          + "letters, digits, ., _ and -, as each stands as one word in a note's line")
    }
    let words = try texts("words")
    let tell = try texts("tell")
    guard words.contains("{prompt}") else {
      throw Refused("\(which) has no {prompt} among its words: \(wanted)")
    }
    guard tell.contains("{repository}"), tell.contains("{message}") else {
      throw Refused(
        "\(which) has no {repository} and {message} among the words of tell: \(wanted)")
    }
    let inHome = try texts("copied") + texts("marks")
    if let outside = inHome.first(where: {
      $0.hasPrefix("/") || $0.split(separator: "/").contains("..")
    }) {
      throw Refused(
        "\(which) names \(outside), which is no path under the home folder: \(wanted)")
    }
    guard let environment = object["environment"] as? [String: String] else {
      throw Refused("\(which) gives no environment as an object of variables: \(wanted)")
    }
    func isAVariable(_ name: String) -> Bool { name.wholeMatch(of: /[A-Z_][A-Z0-9_]*/) != nil }
    guard environment.allSatisfy({ isAVariable($0.key) && isAVariable($0.value) }) else {
      // not repeated, as a key written there in place of a name would be printed by every command that reads the file
      throw Refused(
        "\(which) has in its environment a word that is no variable's name, of A-Z, 0-9 and _: each value is read from "
          + "the environment onegate is started with, and stands in no file: \(wanted)")
    }
    self.init(
      name: name, model: model, program: try text("program"), words: words,
      copied: try texts("copied"), marks: try texts("marks"), environment: environment,
      planPrompt: try text("plan-prompt"), rangePrompt: try text("range-prompt"),
      quotaSpent: try text("quota-spent"), tell: tell)
  }

  /// The variables it is given with their values, from the environment onegate was started with (`refuseWhatIsMissing`).
  func values() -> [String: String] {
    environment.mapValues { environmentOfTheGate[$0] ?? "" }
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
enum ReviewEnd: Equatable {
  case points(Int)
  case quotaSpent
  case failed(String)
}

/// The line a plan's review appends to the note of the commit it reviewed, which the check of plans reads
/// (`isAFinishedPlanReview`, `isAPlanReviewWithNoQuota`): `<reviewer> <model> plan <parent>..<commit> <points>`, or
/// `failed: <why>` in place of the points; the parent is `<commit>^`, or `none` for a first commit.
func planNoteLine(
  _ reviewer: Reviewer, commit: String, isFirst: Bool, end: ReviewEnd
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
func reviewEnd(_ ended: End, answer: String, quotaSpent: String) -> ReviewEnd {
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

private let reviewImageFile = """
  FROM debian:13-slim
  RUN apt-get update && apt-get install --yes --no-install-recommends ca-certificates git ripgrep \\
    && rm -rf /var/lib/apt/lists/*
  """
private let reviewBound = 45 * 60

/// The names of the reviewers of a plan whose quota is spent, and of those whose review failed, each said before.
struct ReviewersThatDidNotFinish {
  var quotaSpent: [String] = []
  var failed: [String] = []
}

/// `onegate review plan <commit>`, in a checkout of the repository: the plan the pushed commit adds or changes, in a
/// commit of documents alone, reviewed by each of the machine's reviewers in turn. A review that finished is noted at
/// once on origin's `refs/notes/commit-review/<reviewer>` and its points told to the repository's session. One that
/// failed, or whose quota is spent, is noted once every reviewer has answered, as the gate takes a spent quota for an
/// answer where no other note says otherwise, and would let the work through before the next reviewer has read the plan.
func reviewPlan(
  _ given: String, in folder: String, by reviewers: [Reviewer], home: String, say: (Line) -> Void
) throws -> ReviewersThatDidNotFinish {
  let root = try Repository(holding: folder).root
  let repository = try reviewedName(of: root)
  let fetched = try attempt(
    git(["fetch", "--quiet", "origin"]), in: root, stoppingAfter: networkBound)
  guard fetched.end == .exited(0) else {
    throw Refused(
      "git fetch origin in \(root) ended with \(fetched.end): \(why(fetched.text)); a plan is reviewed as origin "
        + "holds it, so mend the fetch and run the command again")
  }
  let plan = try PlanToReview(given, in: root, of: repository)
  for reviewer in reviewers { try refuseWhatIsMissing(for: reviewer) }
  var unfinished = ReviewersThatDidNotFinish()
  var held: [(reviewer: Reviewer, end: ReviewEnd)] = []
  unfinished.failed = try failing(of: reviewers, say: say) { reviewer in
    let end = try reviewed(plan, by: reviewer, home: home, say: say)
    guard case .points(let points) = end else { return held.append((reviewer, end)) }
    try note(end, on: plan, by: reviewer, home: home, say: say)
    try tell(points, of: plan, by: reviewer, home: home, say: say)
  }
  unfinished.failed += try failing(of: held.map(\.reviewer), say: say) { reviewer in
    guard let end = held.first(where: { $0.reviewer == reviewer })?.end else { return }
    try note(end, on: plan, by: reviewer, home: home, say: say)
    if case .failed(let why) = end {
      throw Refused(
        "the review failed, as \(why), which is noted: read \(plan.answer(of: reviewer, home: home)) and mend what it "
          + "shows")
    }
    unfinished.quotaSpent.append(reviewer.name)
  }
  let notes = try fetchReviewNotes(repository: root, bound: networkBound)
  guard notes.isEmpty else { throw Refused(notes) }
  switch NotedOnAPlan(lines: try reviewLines(of: plan.commit, repository: root)) {
  case .finished:
    say(
      .passed(
        "onegate review: a finished review of the plan is noted, so the gate lets the work on it through"
      ))
  case .noQuota:
    say(
      .passed(
        "onegate review: each reviewer's quota is spent, which holds no work on the plan back"))
  case .unfinished:
    say(
      .failed(
        "onegate review: the gate holds the work the plan describes back until a review of it finishes: once what is said "
          + "above is mended, onegate review plan \(plan.commit) has each reviewer review it again")
    )
  }
  return unfinished
}

/// A plan as a pushed commit of documents alone adds or changes it.
struct PlanToReview {
  let commit: String
  let isFirst: Bool
  let plans: [String]
  let root: String
  let repository: String

  /// Refused where origin holds no such commit in the checkout `root`, whose origin was fetched.
  init(_ given: String, in root: String, of repository: String) throws {
    let found = try attempt(
      git(["rev-parse", "--verify", "--quiet", "\(given)^{commit}"]), in: root)
    guard found.end == .exited(0), !found.text.isEmpty else {
      throw Refused(
        "there is no commit \(given) in \(root): push it, fetch it, then run the command again")
    }
    let commit = found.text
    let branches = try OneGate.answer(
      git(["branch", "--remotes", "--contains", commit, "--format=%(refname)"]), in: root)
    guard branches.split(separator: "\n").contains(where: { $0.hasPrefix("refs/remotes/origin/") })
    else {
      throw Refused(
        "commit \(commit.prefix(12)) is on no branch of origin: push it, then run the command again"
      )
    }
    let parents =
      try OneGate.answer(git(["rev-list", "--parents", "-n", "1", commit]), in: root)
      .split(separator: " ").count - 1
    guard parents <= 1 else {
      throw Refused(
        "commit \(commit.prefix(12)) is a merge, whose files no review reads as a plan: add the plan in a commit of its "
          + "own")
    }
    let files = try OneGate.answer(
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
    self.commit = commit
    self.isFirst = parents == 0
    self.plans = plans
    self.root = root
    self.repository = repository
  }

  /// The file its review by `reviewer` keeps the answer in.
  func answer(of reviewer: Reviewer, home: String) -> String {
    "\(home)/\(reviewsFolderInHome)/\(repository)/\(commit)-plan-\(reviewer.name).txt"
  }
}

/// The names of `reviewers` whose `work` failed, each in its turn: a failure is said and leaves the others theirs.
func failing(
  of reviewers: [Reviewer], say: (Line) -> Void, _ work: (_ reviewer: Reviewer) throws -> Void
) throws -> [String] {
  var failed: [String] = []
  for reviewer in reviewers {
    do { try work(reviewer) } catch {
      if let status = interruptedStatus { throw Refused("ended by a signal", end: .exited(status)) }
      say(.failed("onegate review: \(reviewer.name): \(error)"))
      failed.append(reviewer.name)
    }
  }
  return failed
}

/// `work` as the one review of `reviewer` at a time on this machine, as each of them shares its sign-in.
func inTurn<Made>(
  of reviewer: Reviewer, home: String, say: (Line) -> Void, _ work: () throws -> Made
) throws -> Made {
  let locks = "\(home)/\(locksFolderInHome)"
  try FileManager.default.createDirectory(atPath: locks, withIntermediateDirectories: true)
  return try whileHolding(
    "\(locks)/review-\(reviewer.name).lock", what: "the reviews of \(reviewer.name)", say: say, work
  )
}

/// Refuses a reviewer whose program or prompts are no files on this machine, as docker would make a folder, root's, where
/// a program it is to mount is missing, or whose variables onegate was not started with, as docker leaves out in
/// silence a variable it is to pass on and does not find.
func refuseWhatIsMissing(for reviewer: Reviewer) throws {
  let missing = reviewer.environment.values.sorted().filter {
    (environmentOfTheGate[$0] ?? "").isEmpty
  }
  guard missing.isEmpty else {
    throw Refused(
      "the machine's file \(reviewFileInHome) gives the reviewer \(reviewer.name) the variables "
        + "\(missing.joined(separator: " ")), which this command was not started with: start it with each in its "
        + "environment, by the program that keeps this machine's keys")
  }
  for (key, path) in [
    ("program", reviewer.program), ("plan-prompt", reviewer.planPrompt),
    ("range-prompt", reviewer.rangePrompt),
  ] {
    guard path.hasPrefix("/"), FileManager.default.isReadableFile(atPath: path), !isFolder(path)
    else {
      throw Refused(
        "the machine's file \(reviewFileInHome) gives the reviewer the \(key) \(path), which is no file by its whole path "
          + "on this machine: write the path of the file")
    }
  }
}

/// Under home, where each review's answer is kept, `<repository>/<commit>-<plan or range>-<reviewer>.txt`, and where one
/// that runs has a folder of its own (`withAReviewsFolder`).
package let reviewsFolderInHome = ".cache/onegate/reviews"

/// The plan reviewed by one reviewer, its answer kept.
private func reviewed(
  _ plan: PlanToReview, by reviewer: Reviewer, home: String, say: (Line) -> Void
) throws -> ReviewEnd {
  try inTurn(of: reviewer, home: home, say: say) {
    let began = ContinuousClock.now
    say(
      .passed(
        "onegate review: the plan of \(plan.commit) in \(plan.root), by \(reviewer.name) (\(reviewer.model))"
      ))
    try removeWhatEndedReviewsLeft(home: home, say: say)
    return try withAReviewsFolder(home: home, say: say) { folder in
      let tree = "\(folder)/tree"
      try FileManager.default.createDirectory(atPath: tree, withIntermediateDirectories: true)
      try writeTreeForReview(of: plan.commit, in: plan.root, into: tree)
      let prompt = planPrompt(
        own: try String(contentsOfFile: reviewer.planPrompt, encoding: .utf8),
        repository: plan.repository, commit: plan.commit, plans: plan.plans)
      let workdir = "/review/\(plan.repository)"
      let answer = try runReviewer(
        reviewer, prompt: prompt, image: try reviewImage(home: home, say: say),
        mounts: [Mount(on: tree, at: workdir, readOnly: true)],
        workdir: workdir, bound: reviewBound, home: home, folder: folder, say: say)
      let file = plan.answer(of: reviewer, home: home)
      try FileManager.default.createDirectory(
        atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
      try Data(answer.text.utf8).write(to: URL(fileURLWithPath: file))
      say(
        .passed(
          "onegate review: \(reviewer.name) ended, its answer \(file) (\(seconds(since: began))s)"))
      return answer.end
    }
  }
}

private func note(
  _ end: ReviewEnd, on plan: PlanToReview, by reviewer: Reviewer, home: String,
  say: (Line) -> Void
) throws {
  let line = planNoteLine(reviewer, commit: plan.commit, isFirst: plan.isFirst, end: end)
  try inTurn(of: reviewer, home: home, say: say) {
    try appendNote(
      line, on: plan.commit, of: reviewer, in: plan.root,
      again: "onegate review plan \(plan.commit)")
  }
  say(.passed("onegate review: noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line)"))
}

/// The points of a finished review told to the repository's session.
private func tell(
  _ points: Int, of plan: PlanToReview, by reviewer: Reviewer, home: String, say: (Line) -> Void
) throws {
  guard points > 0 else {
    return say(.passed("onegate review: \(reviewer.name) raised no point, so nobody is told"))
  }
  let answer = plan.answer(of: reviewer, home: home)
  let said = try String(contentsOfFile: answer, encoding: .utf8)
  let message =
    "A review of the plan \(plan.plans.joined(separator: ", ")) of \(plan.repository), commit "
    + "\(plan.commit.prefix(12)), by \(reviewer.name) (\(reviewer.model)), from onegate review on "
    + "\(ProcessInfo.processInfo.hostName). Weigh each point against the plan and the code, change the plan where one "
    + "holds, then build it. Its answer:\n\n" + said.trimmingCharacters(in: .whitespacesAndNewlines)
  let words = reviewer.tell.map {
    $0 == "{repository}" ? plan.repository : $0 == "{message}" ? message : $0
  }
  let told = try attempt(words, stoppingAfter: networkBound)
  guard told.end == .exited(0) else {
    throw Refused(
      "the review is noted, and its points were not told: \(named(words)) ended with \(told.end): "
        + "\(why(told.text)); send \(answer) to the session of \(plan.repository)")
  }
  say(.passed("onegate review: its \(points) points told by \(named(words))"))
}

/// `work` given a folder of its own for one review, deleted after it with all that it holds, a copy of a sign-in among
/// it. Its name begins with this program's number, by which a later review finds one whose program was killed.
func withAReviewsFolder<Made>(
  home: String, say: (Line) -> Void, _ work: (_ folder: String) throws -> Made
) throws -> Made {
  let folder =
    "\(home)/\(reviewsFolderInHome)/\(runningReviews)/\(getpid())-\(UUID().uuidString.prefix(8).lowercased())"
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  defer { removeReviewsFolder(folder, saying: say) }
  return try work(folder)
}

/// Beside the repositories' folders, none of which begins with a dot.
private let runningReviews = ".running"

/// Deletes what reviews left whose program was killed, by any reviewer: their containers and their folders. One of a
/// program that still runs stays.
func removeWhatEndedReviewsLeft(home: String, say: (Line) -> Void) throws {
  try removeWhatEndedRunsLeft(say: say)
  try removeFoldersOfEndedReviews(home: home, say: say)
}

/// One that cannot be deleted is said, and holds no review back.
func removeFoldersOfEndedReviews(home: String, say: (Line) -> Void) throws {
  let running = "\(home)/\(reviewsFolderInHome)/\(runningReviews)"
  guard isFolder(running) else { return }
  for name in try FileManager.default.contentsOfDirectory(atPath: running).sorted()
  where isGone(process: name.split(separator: "-").first) {
    say(.passed("onegate review: deleting \(running)/\(name), whose program is gone"))
    removeReviewsFolder("\(running)/\(name)", saying: say)
  }
}

/// `removeReviewsFolder`, a failure said and not thrown: the review it was of has ended.
private func removeReviewsFolder(_ folder: String, saying say: (Line) -> Void) {
  do { try removeReviewsFolder(folder) } catch {
    say(.failed("onegate review: \(folder) is not deleted, delete it by hand: \(error)"))
  }
}

/// The image reviews run in, built once from `reviewImageFile` and named by its hash, under a lock, so that two
/// reviews do not build it at once.
func reviewImage(home: String, say: (Line) -> Void) throws -> String {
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

/// A folder of the machine given to a review's container.
struct Mount {
  let on: String
  let at: String
  let readOnly: Bool
}

/// What a reviewer gave: how it ended, and its whole output, which is kept as its answer.
struct ReviewersAnswer {
  let end: ReviewEnd
  let text: String
}

/// The reviewer run in a container of its own, for `bound` seconds at most, in `folder`, the review's: the `mounts`, a
/// home with a copy of its sign-in, docker's own network, and nothing else of the machine. The container is deleted
/// after it. An output that holds the value of a variable the reviewer was given is kept nowhere.
func runReviewer(
  _ reviewer: Reviewer, prompt: String, image: String, mounts: [Mount], workdir: String,
  bound: Int, home: String, folder: String, say: (Line) -> Void
) throws -> ReviewersAnswer {
  let reviewersHome = "\(folder)/home"
  try FileManager.default.createDirectory(atPath: reviewersHome, withIntermediateDirectories: true)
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
  let passwd = "\(folder)/passwd"
  try Data("reviewer:x:\(getuid()):\(getgid())::/home/reviewer:/bin/sh\n".utf8).write(
    to: URL(fileURLWithPath: passwd))
  // labelled as a full run's, so that the next run deletes one whose run was killed
  let name = "onegate-review-\(getpid())-\(UUID().uuidString.prefix(8).lowercased())"
  // by name alone, as docker reads each value from this process's own environment
  let variables = reviewer.environment.keys.sorted().flatMap { ["--env", $0] }
  let volumes =
    ["--volume", "\(passwd):/etc/passwd:ro", "--volume", "\(reviewersHome):/home/reviewer"]
    + mounts.flatMap { ["--volume", "\($0.on):\($0.at)\($0.readOnly ? ":ro" : "")"] }
    + ["--volume", "\(reviewer.program):/usr/local/bin/\(reviewer.name):ro"]
  var words = [
    "docker", "run", "--rm", "--name", name, "--label", "\(ownerLabel)=\(getpid())", "--init",
    "--network", "bridge", "--memory", "8g", "--memory-swap", "8g", "--cpu-shares", "256",
    "--user", "\(getuid()):\(getgid())", "--env", "HOME=/home/reviewer",
  ]
  words += variables + volumes + ["--workdir", workdir, image, reviewer.name]
  words += reviewer.words.map { $0 == "{prompt}" ? prompt : $0 }
  say(
    .passed(
      "onegate review: \(reviewer.name) reviews in the container \(name), for \(bound / 60) minutes at most"
    ))
  // one that a bound or a signal ended may stand; the copy of the sign-in goes with the review's folder
  defer { _ = try? attempt(["docker", "rm", "--force", name]) }
  let values = reviewer.values()
  let (ended, text) = try attempt(words, environment: values, stoppingAfter: bound)
  if let name = nameOfAValue(in: Data(text.utf8), of: values) {
    let why = "its answer held the value of \(name), which it was given, so none of it is kept"
    return ReviewersAnswer(end: .failed(why), text: "\(why)\n")
  }
  return ReviewersAnswer(
    end: reviewEnd(ended, answer: text, quotaSpent: reviewer.quotaSpent), text: text)
}

/// The first of `values`' names whose value stands in `data`.
func nameOfAValue(in data: Data, of values: [String: String]) -> String? {
  values.sorted { $0.key < $1.key }.first { data.range(of: Data($0.value.utf8)) != nil }?.key
}

/// Appends `line` to the note of `commit` in origin's ref of the reviewer, as origin has it, and pushes that. It is
/// written in a ref of OneGate's own, deleted after, so that a push origin refuses leaves no line in the checkout that its
/// gate would read as a review.
func appendNote(
  _ line: String, on commit: String, of reviewer: Reviewer, in root: String, again: String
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
        + "run \(again) again once that is mended")
  }
}

/// Origin's branches and its review notes fetched into `clone`, so that the reviews read what origin holds.
func fetchForReviews(_ clone: String) throws {
  _ = try answer(
    git(["fetch", "--quiet", "--prune", "origin"]), in: clone, stoppingAfter: networkBound)
  let notes = try fetchReviewNotes(repository: clone, bound: networkBound)
  guard notes.isEmpty else { throw Refused(notes) }
}

/// The commits of a clone that add a plan standing on a branch of origin, in a commit of documents alone, each with
/// those of `reviewers` that have no plan's review of it noted, finished or failed, in origin's notes as
/// `fetchForReviews` fetched them. A failed review is not run again here, as its failure is to be mended first, nor one
/// whose quota was spent, which holds no work back, as each run would note it again while the quota stays spent.
func plansToReview(in clone: String, by reviewers: [String]) throws -> [(
  commit: String, by: [String]
)] {
  let branches = try answer(
    git(["for-each-ref", "--format=%(refname)", "refs/remotes/origin/"]), in: clone
  ).split(separator: "\n").map(String.init).filter { $0 != "refs/remotes/origin/HEAD" }
  var plans: [(commit: String, by: [String])] = []
  var looked: Set<String> = []
  for branch in branches {
    let standing = try answer(
      git(["ls-tree", "-r", "--name-only", branch, "--", plansFolder]), in: clone
    ).split(separator: "\n").map(String.init).filter(isAPlan)
    for plan in standing {
      let added = try commitThatAdded(plan, inHistoryOf: branch, repository: clone)
      guard !added.isEmpty, looked.insert(added).inserted else { continue }
      let parents =
        try answer(git(["rev-list", "--parents", "-n", "1", added]), in: clone)
        .split(separator: " ").count - 1
      let files = try answer(
        git(["diff-tree", "-r", "--root", "--no-commit-id", "--name-only", "--no-renames", added]),
        in: clone
      ).split(separator: "\n").map(String.init)
      // a merge, or a commit beside code, is refused by the gate with its own fix, and reviewed as no plan
      guard parents <= 1, !files.isEmpty, files.allSatisfy(isADocument) else { continue }
      let lines = try reviewLines(of: added, repository: clone).filter(isOfAPlan)
      let left = reviewers.filter { name in !lines.contains { $0.hasPrefix("\(name) ") } }
      if !left.isEmpty { plans.append((added, left)) }
    }
  }
  return plans
}
