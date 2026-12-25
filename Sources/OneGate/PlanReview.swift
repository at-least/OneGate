import Foundation

/// One of the reviewers that the machine's file gives in `reviewers`: an agent, run in a sandbox of its own for each
/// review. What is one user's (its program, its words, its sign-in, the prompt, the program that tells a session) is the
/// machine's to give, and this repository names none of it.
struct Reviewer: Equatable {
  /// Its name, which its notes' ref and their lines carry: `refs/notes/commit-review/<name>`.
  let name: String
  /// The model, which each note's line names, of no blank.
  let model: String
  /// The program on the machine, which its sandbox shows read-only by the reviewer's name.
  let program: String
  /// Its words, in which `{prompt}` is the prompt.
  let words: [String]
  /// Files under the home folder, copied into the reviewer's home before the review, a link's file in its place, and
  /// deleted with it: its sign-in, which an agent writes anew by a rename that a mounted file refuses, and its
  /// instructions, which the machine's own home holds as a link to another agent's.
  let copied: [String]
  /// The variables the reviewer is given, each by the name of the variable of one-gate's own environment its value is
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
  /// How many of its reviews of ranges and plans a run of `one-gate review waiting` has under way at the most.
  let atOnce: Int

  static let wanted =
    "{\"name\": \"<name>\", \"model\": \"<model>\", \"program\": \"<absolute path>\", \"words\": [\"<word>\", …, "
    + "\"{prompt}\"], \"copied\": [\"<path under the home>\", …], \"marks\": [\"<path under the home>\", …], "
    + "\"environment\": {\"<variable>\": \"<the variable of one-gate's environment that holds it>\", …}, "
    + "\"plan-prompt\": \"<absolute path>\", \"range-prompt\": \"<absolute path>\", \"quota-spent\": \"<words of its output>\", \"tell\": [\"<program>\", …, "
    + "\"{repository}\", \"{message}\"], \"at-once\": <how many reviews of ranges and plans it has under way at the most, "
    + "from 1 on>}"

  init(
    name: String, model: String, program: String, words: [String], copied: [String],
    marks: [String], environment: [String: String], planPrompt: String, rangePrompt: String,
    quotaSpent: String, tell: [String], atOnce: Int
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
    self.atOnce = atOnce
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
      "range-prompt", "quota-spent", "tell", "at-once",
    ]
    if let other = object.keys.sorted().first(where: { !keys.contains($0) }) {
      throw Refused(
        "\(which) has the key \(other), which one-gate review does not read: \(wanted)")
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
    let givenTwice = ReviewSandbox.itsOwnVariables.filter { environment[$0] != nil }
    guard givenTwice.isEmpty else {
      throw Refused(
        "\(which) has \(givenTwice.joined(separator: ", ")) in its environment, which each sandbox gives by itself: "
          + "take it out there: \(wanted)")
    }
    guard environment.allSatisfy({ isAVariable($0.key) && isAVariable($0.value) }) else {
      // not repeated, as a key written there in place of a name would be printed by every command that reads the file
      throw Refused(
        "\(which) has in its environment a word that is no variable's name, of A-Z, 0-9 and _: each value is read from "
          + "the environment one-gate is started with, and stands in no file: \(wanted)")
    }
    guard let given = object["at-once"] else {
      throw Refused("\(which) gives no at-once: \(wanted)")
    }
    // by the text JSON writes it as, since its true passes for the number 1
    let written = String(
      decoding: try JSONSerialization.data(withJSONObject: given, options: .fragmentsAllowed),
      as: UTF8.self)
    guard written.wholeMatch(of: /[1-9][0-9]*/) != nil, let atOnce = Int(written) else {
      throw Refused(
        "\(which) has the at-once \(written), which is no whole number from 1 on: \(wanted)")
    }
    self.init(
      name: name, model: model, program: try text("program"), words: words,
      copied: try texts("copied"), marks: try texts("marks"), environment: environment,
      planPrompt: try text("plan-prompt"), rangePrompt: try text("range-prompt"),
      quotaSpent: try text("quota-spent"), tell: tell, atOnce: atOnce)
  }

  /// The variables it is given with their values, from the environment one-gate was started with (`refuseWhatIsMissing`).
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
      "failed: " + onOneLineWithoutKeys(why)
    }
  return
    "\(reviewer.name) \(reviewer.model) plan \(isFirst ? "none" : "\(commit)^")..\(commit) \(given)"
}

/// Where a review's points stand, by which the count of its last line is checked.
enum PointsOfAReview {
  /// Each under a heading `### <n>. <title>` of the answer, as `planPrompt` asks.
  case headings
  /// Each in a file of its own, which `foundAnswer` counts.
  case files
}

/// Whether a reviewer came to its own end: no bound and no signal ended it. Its sandbox gives a signal's end as a status,
/// 128 and the signal's number by catatonit, and 255 by systemd-run where the signal ended the unit's first program. The
/// unit's own time is past this program's bound, so none ends by it.
private func endedByItself(_ end: End) -> Bool {
  switch end {
  case .exited(let status): status <= 128
  case .signaled, .stopped: false
  }
}

/// How a review ended, from its answer, which is its standard output: the count its last line gives where it exited 0,
/// which has to be that of its points where they are `headings`, and 0 beside no line that begins as a heading of any form;
/// else a spent quota where it ended by itself and the last lines of either stream say so, as which one an agent says it
/// on is its own; else a failure in OneGate's words. Any answer may quote the words of a spent quota, so they are read in
/// none that was cut short by a bound or a signal, and on the errors alone where the answer had begun its points.
func reviewEnd(
  _ ended: End, answer: String, errors: String, quotaSpent: String, pointsAre place: PointsOfAReview
) -> ReviewEnd {
  func linesSaid(_ text: String) -> [Substring] {
    text.split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) }
  }
  let said = linesSaid(answer)
  let last = said.last ?? ""
  // in any form a reviewer may give it, as `## 1. A` or `### 1) A`
  let begunPoints = said.count { $0.prefixMatch(of: /\s*#+\s*[0-9]/) != nil }
  if ended == .exited(0), let count = last.wholeMatch(of: /\s*Points raised: ([0-9]+)\s*/) {
    guard let points = Int(count.output.1) else {
      return .failed(
        "its last line gives a count of \(count.output.1.count) digits, which is no count of points"
      )
    }
    let headings = said.count { $0.wholeMatch(of: /### [0-9]+\. .*\S.*/) != nil }
    guard place == .files || headings == points else {
      return .failed(
        "its last line says \(points) points, and it holds \(headings) headings ### <n>. <title>")
    }
    guard place == .files || points > 0 || begunPoints == 0 else {
      return .failed(
        "its last line says 0 points, and lines of it begin as a point's heading does, with #s and a number: "
          + "\(begunPoints)")
    }
    return .points(points)
  }
  // the last thing such a reviewer says, while a review quotes the words of its plan anywhere
  let saysSo = [begunPoints == 0 ? said : [], linesSaid(errors)].contains { stream in
    stream.suffix(3).contains { $0.contains(quotaSpent) }
  }
  if endedByItself(ended), saysSo { return .quotaSpent }
  guard ended == .exited(0) else { return .failed("the reviewer ended with \(ended)") }
  guard !last.isEmpty else {
    return .failed(
      "the reviewer ended with \(ended) and wrote nothing on standard output, where its answer is read"
        + (errors.isEmpty
          ? ", nor on standard error" : ": what it wrote is on standard error alone"))
  }
  return .failed("its answer does not end with the line Points raised: <n>")
}

/// The prompt: the machine's words, then what is reviewed and how to answer, which OneGate reads.
func planPrompt(own: String, repository: String, commit: String, plans: [String]) -> String {
  let leftOut = leftOutOfAReview.joined(separator: " ")
  return own.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + """
    The repository is \(repository), and the commit \(commit) adds or changes its plan\(plans.count == 1 ? "" : "s") \
    \(plans.joined(separator: ", ")). Your working folder is the repository at that commit, read-only, with the paths \
    that may hold secrets left out (\(leftOut)).

    Start each point with a heading line of its own, `### <n>. <one-line title>`, numbered from 1 in order, and begin \
    no other line with #s and a number: an answer with more or fewer points than its last line says is a failed review. Nothing \
    found is a normal answer. The last line of your answer is `Points raised: <n>`, the number of points (0 for \
    nothing found).
    """
}

/// How long a plan's turn may run.
let reviewBound = 45 * 60

/// The names of the reviewers of a plan whose quota is spent, and of those whose review failed, each said before.
struct ReviewersThatDidNotFinish {
  var quotaSpent: [String] = []
  var failed: [String] = []
  /// Those of both of whose end no note is on origin.
  var notNoted: [String] = []
}

/// `one-gate review plan <commit>`, in a checkout of the repository: the plan the pushed commit adds or changes, in a
/// commit of documents alone, reviewed by each of the machine's reviewers in turn. A review that finished is noted at
/// once on origin's `refs/notes/commit-review/<reviewer>` and its points told to the repository's session. One that
/// failed, or whose quota is spent, is noted once every reviewer has answered, as the gate takes a spent quota for an
/// answer where no other note says otherwise, and would let the work through before the next reviewer has read the plan.
func reviewPlan(
  _ given: String, in folder: String, by reviewers: [Reviewer], shown: [String], home: String,
  say: (Line) -> Void
) throws -> ReviewersThatDidNotFinish {
  let root = try Repository(holding: folder).root
  let repository = try reviewedName(of: root)
  let fetched = try holdingTheRefsOfReviews(of: root, say: say) {
    try attempt(git(["fetch", "--quiet", "origin"]), in: root, stoppingAfter: networkBound)
  }
  guard fetched.end == .exited(0) else {
    throw Refused(
      "git fetch origin in \(root) ended with \(fetched.end): \(why(fetched.text.asOneLog)); a plan is reviewed as origin "
        + "holds it, so mend the fetch and run the command again")
  }
  let plan = try PlanToReview(given, in: root, of: repository)
  try refuseWhatIsMissing(for: reviewers, shown: shown, home: home)
  var answers: [(reviewer: Reviewer, answer: AnswerOnAPlan)] = []
  var unfinished = ReviewersThatDidNotFinish()
  unfinished.failed = try failing(of: reviewers, say: say) { reviewer in
    var stage = StageOfATurn.beforeTheReviewer
    do {
      let answer = try answerOnAPlan(
        plan, by: reviewer, shown: shown, home: home, .now, reaches: { stage = $0 }, say: say)
      if let answer { answers.append((reviewer, answer)) }
    } catch {
      answers.append((reviewer, stage == .noted ? .finished : .notNoted))
      throw error
    }
  }
  let ends = try noteWhatDidNotFinish(of: plan, answers, home: home, say: say)
  try sayWhatTheGateDoes(with: plan, say: say)
  unfinished.failed += ends.failed
  unfinished.quotaSpent = ends.quotaSpent
  return unfinished
}

/// What one reviewer gave of a plan, and what of it is on origin.
enum AnswerOnAPlan: Equatable, Sendable {
  /// Noted, whether or not its points were told.
  case finished
  /// It may have finished, and is on origin in no note.
  case notNoted
  /// Noted nowhere yet, as each reviewer has to answer first.
  case quotaSpent
  /// Alike: `why` as the note says it, and as a person is `told`.
  case failed(why: String, told: String)
}

/// How a reviewer is asked to review a plan: what of its notes is looked at, and what is noted here.
enum PlanAsked {
  /// Someone asks for it, whatever is noted.
  case now
  /// Where no line of the reviewer for a plan stands on the commit, once the lock is held.
  case unlessNoted
  /// Alike, and as another machine may review it too, nothing is noted or told where a line of the reviewer stands in what
  /// origin holds as the note is written, which is looked at anew for each push of it (`appendNote`). A failure is noted here, as it holds the work back in any
  /// case, and a spent quota by nobody: the gate takes its note for an answer, which it is once each reviewer gave one.
  case alone

  /// What is run again where origin did not take the note.
  fileprivate func command(of plan: PlanToReview, by reviewer: Reviewer) -> String {
    self == .alone
      ? NamedReview(reviewer: reviewer.name, kind: .plan(commit: plan.commit)).command
      : "one-gate review plan \(plan.commit)"
  }
}

/// The plan reviewed by one reviewer, under its lock, and a review that finished noted at once, its points then told to the
/// repository's session. An error past a review that finished is thrown: `PointsNotTold` where the note says so already, and
/// else one of the note; how far it came is told to `reaches`. nil, and said, where by the way it is `asked` for the
/// reviewer's line on the commit leaves nothing to do.
func answerOnAPlan(
  _ plan: PlanToReview, by reviewer: Reviewer, shown: [String], home: String, _ asked: PlanAsked,
  bound: Int = reviewBound, reaches: (StageOfATurn) -> Void, say: (Line) -> Void
) throws -> AnswerOnAPlan? {
  try inTurn(of: reviewer, plan.repository, home: home, say: say) {
    func isOfTheReviewer(_ line: String) -> Bool {
      isOfAPlan(line) && line.hasPrefix("\(reviewer.name) ")
    }
    if asked != .now {
      try fetchReviewNotes(repository: plan.root, bound: networkBound, say: say)
      if let line = try reviewLines(of: plan.commit, repository: plan.root).first(
        where: isOfTheReviewer)
      {
        say(
          .passed(
            "one-gate review: a line of \(reviewer.name) for the plan of \(plan.commit) stands already, so it is not "
              + "reviewed again: \(line)"))
        return nil
      }
    }
    let answer = plan.answer(of: reviewer, home: home)
    /// Whether it was noted, which one that is `alone` is not where another machine's line stands by then.
    func note(_ end: ReviewEnd) throws -> Bool {
      reaches(.writing(isOfAReviewer: true))
      let isNoted = try OneGate.note(
        end, on: plan, by: reviewer, home: home, again: asked.command(of: plan, by: reviewer),
        unless: asked == .alone ? isOfTheReviewer : { _ in false }, say: say)
      if isNoted { reaches(.noted) }
      return isNoted
    }
    /// The answer of a review that failed, noted before where nobody waits for the other reviewers'.
    func failed(as why: String, told: String) throws -> AnswerOnAPlan? {
      guard asked == .alone else { return .failed(why: why, told: told) }
      do {
        if try note(.failed(why)) { return .failed(why: why, told: told) }
      } catch {
        try refuseIfInterrupted()
        throw Refused("the review failed, as \(told), and \(error)")
      }
      say(.passed("one-gate review: the review that is left had failed here, as \(told)"))
      return nil
    }
    let end: ReviewEnd
    reaches(.reviewing)
    do {
      end = try reviewed(
        plan, by: reviewer, shown: shown, home: home, bound: bound, say: say)
    } catch {
      try refuseIfInterrupted()
      // the note is on origin, which may be public, and an error's words may name the machine's folders
      return try failed(as: "OneGate could not run it or read its answer", told: "\(error)")
    }
    switch end {
    case .points(let points):
      do {
        guard try note(end) else { return nil }
      } catch  where isInterrupted && points > 0 {
        throw PointsNotTold(
          description:
            "whether the review is noted is not known, as a signal ended that, and its points were not told: send "
            + "\(answer) to the session of \(plan.repository)")
      }
      try tell(points, of: plan, by: reviewer, home: home, say: say)
      return .finished
    case .quotaSpent: return .quotaSpent
    case .failed(let why):
      return try failed(as: why, told: "\(why): read \(answer) and mend what it shows")
    }
  }
}

/// The refusal of a run whose review of a plan failed, once that is noted.
func refusal(ofAFailedPlan told: String) -> String {
  "the review failed, which is noted, as \(told)"
}

/// Notes what each reviewer's review of a plan ended with that did not finish, once each that was asked has given one of
/// `answers`: the failures first, then each spent quota, where no review is without a note that it would speak for.
func noteWhatDidNotFinish(
  of plan: PlanToReview, _ answers: [(reviewer: Reviewer, answer: AnswerOnAPlan)], home: String,
  say: (Line) -> Void
) throws -> ReviewersThatDidNotFinish {
  var unfinished = ReviewersThatDidNotFinish()
  var unnoted = answers.filter { $0.answer == .notNoted }.map(\.reviewer.name)
  for (reviewer, answer) in answers {
    guard case .failed(let why, let told) = answer else { continue }
    unfinished.failed += try failing(of: [reviewer], say: say) {
      unnoted.append($0.name)
      let again = PlanAsked.now.command(of: plan, by: $0)
      _ = try note(.failed(why), on: plan, by: $0, home: home, again: again, say: say)
      unnoted.removeLast()
      throw Refused(refusal(ofAFailedPlan: told))
    }
  }
  let failedWithoutANote = Set(unnoted)
  unfinished.notNoted = answers.filter {
    $0.answer != .notNoted && failedWithoutANote.contains($0.reviewer.name)
  }.map(\.reviewer.name)
  for (reviewer, answer) in answers where answer == .quotaSpent {
    unfinished.quotaSpent.append(reviewer.name)
    unfinished.notNoted.append(reviewer.name)
    unfinished.failed += try failing(of: [reviewer], say: say) {
      let again = PlanAsked.now.command(of: plan, by: $0)
      guard unnoted.isEmpty else {
        throw Refused(
          "its quota is spent, which is not noted, as the gate would let the work through by it while the review by "
            + "\(unnoted.joined(separator: ", ")) has no note: once that is mended, run \(again) again"
        )
      }
      _ = try note(.quotaSpent, on: plan, by: $0, home: home, again: again, say: say)
      unfinished.notNoted.removeLast()
    }
  }
  return unfinished
}

/// What the gate does with the work on each plan of the commit, which goes by the notes of the commit that added the
/// plan, another one where this commit changes it.
func sayWhatTheGateDoes(with plan: PlanToReview, say: (Line) -> Void) throws {
  try fetchReviewNotes(repository: plan.root, bound: networkBound, say: say)
  for path in plan.plans {
    let added = try commitThatAdded(path, inHistoryOf: plan.commit, repository: plan.root)
    let short = added.prefix(12)
    switch NotedOnAPlan(lines: try reviewLines(of: added, repository: plan.root)) {
    case .finished:
      say(
        .passed(
          "one-gate review: the gate lets the work on \(path) through, by a finished review noted on \(short), which "
            + "added it"))
    case .noQuota:
      say(
        .passed(
          "one-gate review: the gate lets the work on \(path) through, as each quota is spent by the notes on "
            + "\(short), which added it"))
    case .unfinished:
      say(
        .failed(
          "one-gate review: the gate holds the work on \(path) back, as no finished review is noted on \(short), which "
            + "added it: once what is said above is mended, one-gate review plan \(added) has each reviewer review it"
        ))
    }
  }
}

/// Why a commit is reviewed as no plan, in the words of a refusal.
enum NoPlanToReview: Error, CustomStringConvertible {
  /// No branch of origin holds it, any more or yet.
  case notOnOrigin(String)
  /// Whatever origin holds, no review reads it as a plan.
  case ofNoPlan(String)

  var description: String {
    switch self {
    case .notOnOrigin(let why), .ofNoPlan(let why): why
    }
  }
}

/// A plan as a pushed commit of documents alone adds or changes it.
struct PlanToReview {
  let commit: String
  let isFirst: Bool
  let plans: [String]
  let root: String
  let repository: String

  /// Refused with `NoPlanToReview` where origin holds no such commit in the checkout `root`, whose origin was fetched, or the
  /// commit is none of a plan.
  init(_ given: String, in root: String, of repository: String) throws {
    guard
      let commit = try commitNamed(given, whichTells: "whether \(given) is a commit", in: root)
    else {
      throw NoPlanToReview.notOnOrigin(
        "there is no commit \(given) in \(root): push it, fetch it, then run the command again")
    }
    let branches = try OneGate.answer(
      git(["branch", "--remotes", "--contains", commit, "--format=%(refname)"]), in: root)
    guard branches.split(separator: "\n").contains(where: { $0.hasPrefix("refs/remotes/origin/") })
    else {
      throw NoPlanToReview.notOnOrigin(
        "commit \(commit.prefix(12)) is on no branch of origin: push it, then run the command again"
      )
    }
    let parents =
      try OneGate.answer(git(["rev-list", "--parents", "-n", "1", commit]), in: root)
      .split(separator: " ").count - 1
    guard parents <= 1 else {
      throw NoPlanToReview.ofNoPlan(
        "commit \(commit.prefix(12)) is a merge, whose files no review reads as a plan: add the plan in a commit of its "
          + "own")
    }
    let files = try OneGate.answer(
      git([
        "diff-tree", "-r", "--root", "--no-commit-id", "--name-only", "-z", "--no-renames", commit,
      ]),
      in: root
    ).split(separator: "\0").map(String.init)
    let plans = files.filter(isAPlan)
    let others = files.filter { !isADocument($0) }
    guard !plans.isEmpty, others.isEmpty else {
      throw NoPlanToReview.ofNoPlan(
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
      let status = interruptedStatus
      // a signal's own line is the last one, and says nothing of the points
      if status == nil || error is PointsNotTold {
        say(.failed("one-gate review: \(reviewer.name): \(error)"))
      }
      if let status { throw Refused("ended by a signal", end: .exited(status)) }
      failed.append(reviewer.name)
    }
  }
  return failed
}

/// `work` as the one review of `repository` by `reviewer` at a time on this machine, so that a call by hand and the timer's
/// run never review one range twice. Reviews of other repositories go on beside it.
func inTurn<Made>(
  of reviewer: Reviewer, _ repository: String, home: String, say: (Line) -> Void,
  _ work: () throws -> Made
) throws -> Made {
  let locks = "\(home)/\(locksFolderInHome)"
  try FileManager.default.createDirectory(atPath: locks, withIntermediateDirectories: true)
  return try whileHolding(
    "\(locks)/review-\(reviewer.name)@\(repository).lock",
    what: "the reviews of \(repository) by \(reviewer.name)", say: say, work)
}

/// Refuses, before any review is begun, what is wrong with the machine for every one of them.
func refuseWhatIsMissing(for reviewers: [Reviewer], shown: [String], home: String) throws {
  try refuseFilesThatAreMissing(for: reviewers, shown: shown, home: home)
  try refuseProgramsThatNoSandboxHolds(for: reviewers, shown: shown)
}

/// Refuses what the machine's file names and is not on the machine as it is to be, by a look at each path alone.
func refuseFilesThatAreMissing(for reviewers: [Reviewer], shown: [String], home: String) throws {
  for reviewer in reviewers { try refuseWhatIsMissing(for: reviewer, home: home) }
  try refuseShownThatAreMissing(shown)
}

/// Refuses a machine on which no sandbox starts, or whose sandbox lacks a program that a reviewer's first line names, by one
/// sandbox that is started for it.
func refuseProgramsThatNoSandboxHolds(for reviewers: [Reviewer], shown: [String]) throws {
  let named = reviewers.map { ($0, programsNamedToRun(theScript: $0.program)) }
  let missing = try programsNotInASandbox(Set(named.flatMap(\.1)).sorted(), shown: shown)
  // else each review by it would be noted as one that failed
  for (reviewer, programs) in named {
    guard let program = programs.first(where: missing.contains) else { continue }
    throw Refused(
      "the machine's file \(reviewFileInHome) gives the reviewer \(reviewer.name) the program \(reviewer.program), whose "
        + "first line names \(program) to run it, which is not in a review's sandbox: install it, or where it stands "
        + "outside the system's own folders give its folder among \"shown\" in that file")
  }
}

/// The programs a script's first line names to run it: the one after `#!` and, where that is env, the one env is to look
/// for on the PATH, but behind an option of env's other than -S, as an option may take the word after it. None for a
/// program that is no script.
func programsNamedToRun(theScript file: String) -> [String] {
  guard let first = firstLines(ofFile: file).first, first.hasPrefix("#!") else { return [] }
  let words = first.dropFirst(2).split { $0 == " " || $0 == "\t" }.map(String.init)
  guard let program = words.first else { return [] }
  guard (program as NSString).lastPathComponent == "env",
    let named = words.dropFirst().first(where: { $0 != "-S" && !$0.contains("=") }),
    !named.hasPrefix("-")
  else { return [program] }
  return [program, named]
}

/// Refuses a reviewer whose program, prompts or copied files are no files on this machine, whose program may not be
/// run, or whose variables one-gate was not started with, as systemd-run leaves out in silence a variable it is to pass
/// on and does not find.
private func refuseWhatIsMissing(for reviewer: Reviewer, home: String) throws {
  let missing = reviewer.environment.values.sorted().filter {
    (environmentOfTheGate[$0] ?? "").isEmpty
  }
  guard missing.isEmpty else {
    throw Refused(
      "the machine's file \(reviewFileInHome) gives the reviewer \(reviewer.name) the variables "
        + "\(missing.joined(separator: " ")), which this command was not started with: start it with each in its "
        + "environment, by the program that keeps this machine's keys")
  }
  for file in reviewer.copied where !FileManager.default.fileExists(atPath: "\(home)/\(file)") {
    throw Refused(
      "there is no \(home)/\(file), which the machine's file names for \(reviewer.name) to be copied: sign it in on "
        + "this machine first where it is its sign-in, else write the file")
  }
  for (key, path) in [
    ("program", reviewer.program), ("plan-prompt", reviewer.planPrompt),
    ("range-prompt", reviewer.rangePrompt),
  ] {
    guard path.hasPrefix("/"), FileManager.default.isReadableFile(atPath: path), !isFolder(path)
    else {
      throw Refused(
        "the machine's file \(reviewFileInHome) gives the reviewer \(reviewer.name) the \(key) \(path), which is no file by its whole path "
          + "on this machine: write the path of the file")
    }
  }
  // else each review by it would be noted as one that failed
  guard FileManager.default.isExecutableFile(atPath: reviewer.program) else {
    throw Refused(
      "the machine's file \(reviewFileInHome) gives the reviewer \(reviewer.name) the program \(reviewer.program), which "
        + "this user may not run: \(typedInAShell(["chmod", "+x", reviewer.program])), or write the path of its program"
    )
  }
}

/// The plan reviewed by one reviewer, its answer kept.
private func reviewed(
  _ plan: PlanToReview, by reviewer: Reviewer, shown: [String], home: String, bound: Int,
  say: (Line) -> Void
) throws -> ReviewEnd {
  let began = ContinuousClock.now
  say(
    .passed(
      "one-gate review: the plan of \(plan.commit) in \(plan.root), by \(reviewer.name) (\(reviewer.model))"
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
      reviewer, prompt: prompt, shown: shown,
      mounts: [Mount(on: tree, at: workdir, readOnly: true)],
      workdir: workdir, pointsAre: .headings, bound: bound, home: home, folder: folder,
      say: say)
    let file = plan.answer(of: reviewer, home: home)
    try FileManager.default.createDirectory(
      atPath: folderHolding(file), withIntermediateDirectories: true)
    try Data(answer.kept.utf8).write(to: URL(fileURLWithPath: file))
    say(
      .passed(
        "one-gate review: \(reviewer.name) ended, its answer \(file) (\(seconds(since: began))s)")
    )
    return answer.end
  }
}

private func note(
  _ end: ReviewEnd, on plan: PlanToReview, by reviewer: Reviewer, home: String, again: String,
  unless isAnothers: (_ line: String) -> Bool = { _ in false }, say: (Line) -> Void
) throws -> Bool {
  let line = planNoteLine(reviewer, commit: plan.commit, isFirst: plan.isFirst, end: end)
  let isNoted = try appendNote(
    [line], on: plan.commit, of: reviewer, in: plan.root, again: again,
    answer: plan.answer(of: reviewer, home: home), unless: isAnothers, say: say)
  if isNoted {
    say(
      .passed("one-gate review: noted on origin's \(reviewNotesOnOrigin)\(reviewer.name): \(line)"))
  }
  return isNoted
}

/// The most UTF-16 units of an answer that are told, whose bytes are three times as many at the most: the message is one
/// word of a command, and Linux starts no program with a word of 128 KiB. It leaves room for what a program that tells
/// writes around the message, as one that sends it on by a command of its own.
private let toldOfAnAnswer = 32 * 1024

/// The points of a review that is noted as finished, and so not made again, did not reach the repository's session, or may
/// not have: `failing` says it after a signal too, as nothing else tells anyone to send them.
struct PointsNotTold: Error, CustomStringConvertible {
  let description: String
}

/// `message` told to the session of `repository` by the program that `reviewer` gives for it, whose name is answered. Where
/// it did not take it, or may not have, that is thrown: `noted` is what the note says already, `what` the message is about,
/// and `toSend` what is to be sent by hand.
func tellTheSession(
  of repository: String, _ message: String, by reviewer: Reviewer, noted: String, what: String,
  toSend: String
) throws -> String {
  let words = reviewer.tell.map {
    $0 == "{repository}" ? repository : $0 == "{message}" ? message : $0
  }
  switch ToldASession(by: words, stoppingAfter: networkBound) {
  case .taken: return words[0]
  case .notSent(let why):
    // a refusal to start it may hold the whole message, one of its words
    throw PointsNotTold(
      description:
        "\(noted) is noted, and \(what) were not told: \(why.replacing(message, with: "{message}")); send "
        + "\(toSend) to the session of \(repository)")
  case .notKnown(let why):
    throw PointsNotTold(
      description:
        "\(noted) is noted, and whether \(what) were told is not known: \(why.replacing(message, with: "{message}"))"
        + "; look first whether the session of \(repository) has them, and send it \(toSend) only where it has not"
    )
  }
}

/// The points of a finished review told to the repository's session: the answer, or of one past `toldOfAnAnswer` its
/// beginning and the file that holds it whole.
private func tell(
  _ points: Int, of plan: PlanToReview, by reviewer: Reviewer, home: String, say: (Line) -> Void
) throws {
  guard points > 0 else {
    return say(.passed("one-gate review: \(reviewer.name) raised no point, so nobody is told"))
  }
  let answer = plan.answer(of: reviewer, home: home)
  let (beginning, leavesOut) = cutWithoutKeys(
    try String(contentsOfFile: answer, encoding: .utf8), to: .firstCharacters(toldOfAnAnswer))
  let host = shortHostName()
  let message =
    "A review of the plan \(plan.plans.joined(separator: ", ")) of \(plan.repository), commit "
    + "\(plan.commit.prefix(12)), by \(reviewer.name) (\(reviewer.model)), from one-gate review on "
    + "\(host). Weigh each point against the plan and the code, change the plan where one "
    + "holds, then build it. "
    + (leavesOut
      ? "Its answer is too long to be told whole: read the file \(answer) on \(host), which begins:\n\n"
      : "Its answer:\n\n")
    + beginning.trimmingCharacters(in: .whitespacesAndNewlines)
  let program = try tellTheSession(
    of: plan.repository, message, by: reviewer, noted: "the review", what: "its points",
    toSend: answer)
  say(
    .passed(
      leavesOut
        ? "one-gate review: of the answer with its \(points) points the beginning alone was told by \(program), as it is "
          + "too long, with the file that holds it whole, \(answer)"
        : "one-gate review: its \(points) points told by \(program)"))
}

/// Appends `lines` to the note of `commit` in origin's ref of the reviewer, as origin has it, and pushes that. After a push
/// that failed origin's ref is taken first: where it holds the commit, origin took the push and its answer was lost, so the
/// note is there. Where another push came first, by git's words or by what origin's ref is then, the lines are appended to
/// what it holds now and pushed again, `pushesOfOneChange` times at the most. It is
/// written in a ref of OneGate's own, deleted after, so that the checkout's own notes stay as they are and a push that
/// origin refuses leaves none. The refusal says what to run `again`, and where the review's `answer` is. Whether they were
/// appended: not where one of the lines that origin has on the commit as they are written `isAnothers`, of the same review,
/// which is said.
@discardableResult
func appendNote(
  _ lines: [String], on commit: String, of reviewer: Reviewer, in root: String, again: String,
  answer file: String?, unless isAnothers: (_ line: String) -> Bool = { _ in false },
  say: (Line) -> Void
) throws -> Bool {
  try holdingTheRefsOfReviews(of: root, say: say) {
    try appendNoteWithTheRefsHeld(
      lines, on: commit, of: reviewer, in: root, again: again, answer: file, unless: isAnothers,
      say: say)
  }
}

private func appendNoteWithTheRefsHeld(
  _ lines: [String], on commit: String, of reviewer: Reviewer, in root: String, again: String,
  answer file: String?, unless isAnothers: (_ line: String) -> Bool, say: (Line) -> Void
) throws -> Bool {
  let ref = "\(reviewNotesOnOrigin)\(reviewer.name)"
  let writing = "refs/notes/one-gate-review-writing/\(reviewer.name)"
  func written() throws -> String { try answer(git(["rev-parse", writing]), in: root) }
  /// The commit of origin's ref, which `writing` is made, nil where origin has no such ref.
  func takeOrigins() throws -> String? {
    _ = try attempt(git(["update-ref", "-d", writing]), in: root)
    let there = try answer(
      git(["ls-remote", "origin", ref]), in: root, stoppingAfter: networkBound)
    if there.isEmpty { return nil }
    _ = try answer(
      git(["fetch", "--quiet", "--no-tags", "--refmap=", "origin", "+\(ref):\(writing)"]),
      in: root, stoppingAfter: networkBound)
    return try written()
  }
  defer { deleteAWrittenRef(writing, in: root, say: say) }
  var there = try takeOrigins()
  for push in 1...pushesOfOneChange {
    if there != nil,
      let line = try linesOfTheNote(on: commit, in: writing, repository: root).first(
        where: isAnothers)
    {
      say(
        .passed(
          "one-gate review: nothing of this review is noted or told, as another machine noted it meanwhile: \(line)"
            + (file.map { "; the answer of this one is \($0)" } ?? "")))
      return false
    }
    try inFolder { folder in
      // by a file, as Linux starts no program with a word of 128 KiB, and paths may stand in the lines
      let words = "\(folder)/lines"
      try Data(lines.joined(separator: "\n").utf8).write(to: URL(fileURLWithPath: words))
      _ = try answer(
        git([
          "-c", "user.name=one-gate", "-c", "user.email=one-gate@localhost", "notes", "--ref",
          writing, "append", "--file", words, commit,
        ]), in: root)
    }
    let its = try written()
    let pushed = try attempt(
      git(["push", "--quiet", "origin", "\(writing):\(ref)"]), in: root,
      stoppingAfter: networkBound)
    if pushed.end == .exited(0) { return true }
    try refuseIfInterrupted()
    let words = pushed.text.asOneLog
    let ended = "ended with \(pushed.end): \(why(words))"
    let said = "the note \(lines[0]) was not pushed to origin's \(ref): git push \(ended)"
    let answered = file.map { "; the review's answer is \($0)" } ?? ""
    let now: String?
    let isThere: Bool
    do {
      now = try takeOrigins()
      isThere =
        try now.map { try isReached(its, by: $0, called: "origin's \(ref)", in: root) } ?? false
    } catch {
      try refuseIfInterrupted()
      throw Refused(
        "\(said), unless origin took it all the same, which is not known, as \(error): run \(again) again once that is "
          + "mended\(answered)")
    }
    if isThere {
      say(
        .passed(
          "one-gate review: \(saidOfAPushThatLanded(String(its.prefix(12)), on: "origin's \(ref)", ended))"
        ))
      return true
    }
    guard now != there || saysThatAnotherPushCameFirst(words) else {
      throw Refused("\(said); run \(again) again once that is mended\(answered)")
    }
    guard push < pushesOfOneChange else {
      throw Refused(
        "\(said); another push came first \(push) times in a row: run \(again) again\(answered)")
    }
    there = now
    say(
      .passed(
        "one-gate review: another push to origin's \(ref) came first, so the note is written over what it holds now, and "
          + "pushed again (push \(push + 1) of \(pushesOfOneChange) at the most)"))
  }
  return false
}

/// Origin's branches and its review notes fetched into `clone`, so that the reviews read what origin holds.
func fetchForReviews(_ clone: String, say: (Line) -> Void) throws {
  try fetchBranches(of: clone, say: say)
  try fetchReviewNotes(repository: clone, bound: networkBound, say: say)
}

/// Origin's branches fetched into `clone`.
private func fetchBranches(of clone: String, say: (Line) -> Void) throws {
  _ = try holdingTheRefsOfReviews(of: clone, say: say) {
    try answer(
      git(["fetch", "--quiet", "--prune", "origin"]), in: clone, stoppingAfter: networkBound)
  }
}

/// The commits of a clone that add a plan standing on a branch of origin, in a commit of documents alone, each with
/// those of `reviewers` that have no plan's review of it noted, finished or failed, in origin's notes as
/// `fetchForReviews` fetched them. A failed review is not run again here, as its failure is to be mended first, nor one
/// whose quota was spent, which holds no work back, as each run would note it again while the quota stays spent.
///
/// A reviewer added to the machine's file has reviewed nothing yet, and the plans that stand may be built long since: one
/// from before its ranges begin that another reviewer finished is not reviewed by it, and is said in `said`, as the
/// history of its ranges waits for someone to ask. It is one the start reaches, or one committed before the start was
/// noted, as on a branch that is not merged: every plan that stands is, while no start is noted, and the look after says
/// the same of it. One that nobody finished is reviewed, whenever it was made.
func plansToReview(in clone: String, by reviewers: [String]) throws -> (
  plans: [(commit: String, by: [String])], said: [String]
) {
  let branches = try answer(
    git(["for-each-ref", "--format=%(refname)", "refs/remotes/origin/"]), in: clone
  ).split(separator: "\n").map(String.init).filter { $0 != "refs/remotes/origin/HEAD" }
  let starts = try Dictionary(
    uniqueKeysWithValues: reviewers.map { ($0, try startOfItsRanges(by: $0, in: clone)) })
  // by the start's line, read once from the notes' history for all the plans
  var noted: [String: Date] = [:]
  func isBeforeTheStart(_ commit: String, of reviewer: String) throws -> Bool {
    switch starts[reviewer] {
    case .atTheTip?: return true
    case .after(let ofTheReviewer)?:
      return try ofTheReviewer.contains { start in
        if try isReached(
          commit, by: start.tip,
          called: "the start \(start.tip.prefix(12)) of the ranges of \(reviewer)", in: clone)
        {
          return true
        }
        let time = try noted[start.line] ?? timeNoted(start.line, by: reviewer, in: clone)
        noted[start.line] = time
        return try timeCommitted(commit, in: clone) < time
      }
    case nil: return false
    }
  }
  var plans: [(commit: String, by: [String])] = []
  var before: [String: Int] = [:]
  var looked: Set<String> = []
  for branch in branches {
    let standing = try answer(
      git(["ls-tree", "-r", "-z", "--name-only", branch, "--", plansFolder]), in: clone
    ).split(separator: "\0").map(String.init).filter(isAPlan)
    for plan in standing {
      let added = try commitThatAdded(plan, inHistoryOf: branch, repository: clone)
      guard !added.isEmpty, looked.insert(added).inserted else { continue }
      let parents =
        try answer(git(["rev-list", "--parents", "-n", "1", added]), in: clone)
        .split(separator: " ").count - 1
      let files = try answer(
        git([
          "diff-tree", "-r", "--root", "--no-commit-id", "--name-only", "-z", "--no-renames", added,
        ]),
        in: clone
      ).split(separator: "\0").map(String.init)
      // a merge, or a commit beside code, is refused by the gate with its own fix, and reviewed as no plan
      guard parents <= 1, !files.isEmpty, files.allSatisfy(isADocument) else { continue }
      let lines = try reviewLines(of: added, repository: clone).filter(isOfAPlan)
      let isFinished = lines.contains(where: isAFinishedPlanReview)
      var left: [String] = []
      for name in reviewers where !lines.contains(where: { $0.hasPrefix("\(name) ") }) {
        if isFinished, try isBeforeTheStart(added, of: name) {
          before[name, default: 0] += 1
        } else {
          left.append(name)
        }
      }
      if !left.isEmpty { plans.append((added, left)) }
    }
  }
  let said = reviewers.compactMap { name in
    before[name].map {
      "\($0) plans that another reviewer finished are from before the ranges of \(name) begin, so it does not review them"
    }
  }
  return (plans, said)
}

/// Where a reviewer's ranges of a repository begin.
private enum StartOfItsRanges {
  /// It has not begun (`hasBegunItsRanges`): they will begin at the tip.
  case atTheTip
  /// After the commit of each of these start lines (`startsNoted`): none where its first range was the repository's whole
  /// history.
  case after([StartNoted])
}

private func startOfItsRanges(by reviewer: String, in clone: String) throws -> StartOfItsRanges {
  let lines = try linesNoted(by: reviewer, in: clone)
  guard try hasBegunItsRanges(reviewer, lines: lines, in: clone) else { return .atTheTip }
  return .after(try startsNoted(by: reviewer, lines: lines, in: clone))
}
