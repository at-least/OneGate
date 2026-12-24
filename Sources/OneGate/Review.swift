import Foundation

/// The machine's file that `one-gate review` goes by, under the home folder (`ReviewMachineFile`): a JSON object whose
/// key `findings` is the git address of the private repository of findings, which this public repository does not name.
package let reviewFileInHome = ".config/one-gate/review.json"
/// OneGate's own clone of the findings, under the home folder, which nobody works in: each command makes it origin's
/// main again before it reads or writes, so what a killed run left is gone.
package let findingsCloneInHome = ".cache/one-gate/findings"

/// A file of the repository of findings: `<repository>/<name>.md`, its id `<repository>/<name>`, its proofs in the
/// folder `<id>/` beside it. The file is a line `---`, a line `<field>: <value>` for each field, a line `---`, the title
/// as `# <title>`, and the text. The fields a session is shown or that closing changes are read here; the others
/// (reviewer, model, reviewed, point, failures, machine) are kept as they stand.
package struct Finding: Equatable, Sendable {
  package let id: String
  package let title: String
  /// The header's lines in their order, as `field: value`.
  private(set) var header: [String]
  /// What follows the title, its blank lines at the end left out.
  private(set) var text: String

  package init?(id: String, file: String) {
    let lines = file.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else {
      return nil
    }
    let after = lines[(end + 1)...].drop { $0.isEmpty }
    guard let title = after.first, title.hasPrefix("# ") else { return nil }
    var text = Array(after.dropFirst())
    while text.last?.isEmpty == true { text.removeLast() }
    self.id = id
    self.title = String(title.dropFirst(2))
    self.header = Array(lines[1..<end])
    self.text = text.joined(separator: "\n")
    guard self["state"] != nil else { return nil }
  }

  package subscript(_ field: String) -> String? {
    header.lazy.compactMap { line -> String? in
      guard line.hasPrefix("\(field):") else { return nil }
      return String(line.dropFirst(field.count + 1).drop { $0 == " " })
    }.first
  }

  package var isOpen: Bool { self["state"] == "open" }

  package var file: String {
    (["---"] + header + ["---", "# \(title)"]).joined(separator: "\n") + "\n" + text + "\n"
  }

  /// Closed, at `time`: its state, the outcome and the time in the header, and at its end what was said of it and when, a
  /// key in it by its kind. Of one closed before, the header has the new outcome alone, and the text keeps each closing,
  /// the last one last.
  func closed(_ closing: Closing, at time: String) -> Finding {
    var closed = self
    closed.header =
      header.filter { !$0.hasPrefix("outcome:") && !$0.hasPrefix("closed:") }.map {
        $0.hasPrefix("state:") ? "state: closed" : $0
      } + ["outcome: \(closing.outcome)", "closed: \(time)"]
    if let before = self["closed"], !text.contains("\n\n## Closed at \(before)\n"),
      let heading = text.range(of: "\n\n## Closed\n", options: .backwards)
    {
      // an older OneGate wrote the time in the header alone, where this closing's takes its place
      closed.text.replaceSubrange(heading, with: "\n\n## Closed at \(before)\n")
    }
    closed.text += "\n\n## Closed at \(time)\n\n\(withoutKeys(closing.words))"
    return closed
  }
}

/// What a session did about a finding.
package enum Closing: Equatable, Sendable {
  /// It held, and the commit, whole, mends it.
  case mended(commit: String)
  /// It did not hold, and why.
  case noFault(why: String)
  /// Nobody weighed it, as one of a part that stands still, and why: whether it holds is not known, so whoever counts a
  /// reviewer's points that held counts it as neither.
  case notTakenUp(why: String)
  /// A failed review's, closed by OneGate once the same reviewer reviewed a range holding its tip: that range,
  /// `<A>[,<A>…]..<B>`.
  case reviewed(range: String)

  var outcome: String {
    switch self {
    case .mended(let commit): "mended \(commit)"
    case .noFault: "no-fault"
    case .notTakenUp: "not-taken-up"
    case .reviewed(let range): "reviewed \(range)"
    }
  }

  var words: String {
    switch self {
    case .mended(let commit): "Held, and mended in commit \(commit)."
    case .noFault(let why): "Did not hold: \(why)"
    case .notTakenUp(let why): "Not weighed, so not known to hold or not: \(why)"
    case .reviewed(let range):
      "Its commits were reviewed in the range \(range), by the same reviewer."
    }
  }
}

/// How a finding is closed, as a session is told it.
func closingCommands(_ id: String) -> String {
  "`one-gate review close \(id) mended <commit>`, the commit of this checkout that mends it, pushed, or "
    + "`one-gate review close \(id) no-fault \"<why>\"` where it does not hold, or `one-gate review close \(id) "
    + "not-taken-up \"<why>\"` where nobody weighs it, as of a part that stands still"
}

/// The open findings in the order a session is shown them: the points, the newest first, then the reviews that failed,
/// whose fault is the review's and not the repository's.
package func inTheOrderToHandle(_ findings: [Finding]) -> [Finding] {
  let newest = newestFirst(findings)
  return newest.filter { $0["kind"] != "failed" } + newest.filter { $0["kind"] == "failed" }
}

/// By the time each was raised, which each machine writes in its own zone, so never by the text of it; one that gives no
/// time (`reviewTimeFormat`) is the oldest. Those of one time are in the order of their ids.
private func newestFirst(_ findings: [Finding]) -> [Finding] {
  let format = reviewTimeFormat()
  let timed = findings.map { finding -> (finding: Finding, raised: Date) in
    let raised = finding["raised"].flatMap { format.date(from: $0) }
    return (finding, raised ?? .distantPast)
  }
  return timed.sorted { a, b in
    guard a.raised == b.raised else { return a.raised > b.raised }
    return a.finding.id.compare(b.finding.id, options: .numeric) == .orderedAscending
  }.map(\.finding)
}

/// How many of the open findings `one-gate review findings`, given the words after it, is asked for: the newest so many,
/// or nil for every one.
private func newestAskedFor(by words: [String]) throws -> Int? {
  let ways =
    "run one-gate review findings for every open finding, or one-gate review findings --newest <n> for the newest n"
  guard let first = words.first else { return nil }
  guard first == "--newest" else {
    throw Refused(
      "one-gate review findings takes no \(first)"
        + (first == "--all" ? ", as it lists every open finding by itself" : "") + ": \(ways)")
  }
  let given = words.dropFirst()
  guard given.count == 1, let count = given.first.flatMap({ Int($0) }), count >= 1 else {
    throw Refused(
      "--newest takes one number, 1 or more, and was given "
        + "\(given.isEmpty ? "nothing" : given.joined(separator: " ")): \(ways)")
  }
  return count
}

/// The end of a command some of whose reviewers failed, each said before.
private func refuse(failed: [String]) throws {
  guard failed.isEmpty else {
    throw Refused("failed by \(failed.joined(separator: ", ")), each said above")
  }
}

/// `one-gate review` given `words`, run in `folder`, which a checkout holds, with `home` the user's home folder.
package func review(
  _ words: [String], in folder: String, home: String, say: (Line) -> Void
) throws {
  let began = ContinuousClock.now
  let usage = usage(of: "review")
  switch words.first {
  case "findings":
    let asked = try newestAskedFor(by: Array(words.dropFirst()))
    let checkout = try ReviewedCheckout(holding: folder)
    let (open, from, clone) = try withFindings(home: home, say: say) { findings in
      (
        try findings.of(checkout.name).filter(\.isOpen),
        "\(findings.origin) at \(findings.tip)", findings.clone
      )
    }
    guard !open.isEmpty else {
      say(
        .passed(
          "one-gate review: no open finding of \(checkout.name) in \(from) (\(seconds(since: began))s)"
        ))
      return
    }
    func counted(_ count: Int, _ kind: String) -> String {
      "\(count) \(kind) finding\(count == 1 ? "" : "s")"
    }
    let shown = inTheOrderToHandle(
      // a failed review is as new as a point raised then
      Array(newestFirst(open).prefix(asked ?? open.count)))
    let left = open.count - shown.count
    let lines = shown.map { finding in
      let of = [finding["kind"], finding["system"], finding["raised"].map { "raised \($0)" }]
        .compactMap { $0 }.joined(separator: ", ")
      return "- \(finding.id) (\(of)): \(finding.title)"
    }
    // begun as no finding's line is, as the lines of findings are counted
    let notShown =
      left > 0
      ? [
        "Not shown: \(counted(left, "more open")). one-gate review findings lists all \(open.count)."
      ] : []
    say(
      .passed(
        (([
          "one-gate review: \(counted(open.count, "open")) of \(checkout.name), "
            + "\(left > 0 ? "the newest \(shown.count)" : "all") shown here, in \(from) "
            + "(\(seconds(since: began))s): handle them before new work. Each is the file "
            + "\(clone)/<id>.md, which holds the point, its proofs and how to handle it. Close each by "
            + "\(closingCommands("<id>")); several of one outcome take one call, their ids side by side."
        ] + lines + notShown).joined(separator: "\n"))))
  case "close" where words.count >= 2:
    try close(Array(words.dropFirst()), in: folder, home: home, say: say)
  case "plan" where words.count == 2:
    let machine = try ReviewMachineFile(home: home)
    let unfinished = try reviewPlan(
      words[1], in: folder, by: try machine.givenReviewers(), shown: machine.shown, home: home,
      say: say)
    try refuse(failed: unfinished.failed)
  case "range" where words.count == 1:
    let machine = try ReviewMachineFile(home: home)
    try refuse(
      failed: try reviewRangeOfACheckout(
        in: folder, by: try machine.givenReviewers(), shown: machine.shown, home: home, say: say))
  case "waiting" where words.dropFirst().first == eachClone:
    try reviewWaiting(Array(words.dropFirst(2)), from: folder, home: home, say: say)
  default:
    throw Refused(
      "one-gate review takes \(usage), and was given \(words.isEmpty ? "nothing" : words.joined(separator: " "))"
    )
  }
}

/// `one-gate review close <id> [<id>…] mended <commit>|no-fault <why>|not-taken-up <why>`, given the words after close:
/// every one of them closed in one commit and one push, or none, where the refusal names each that cannot be. One that was
/// closed as another outcome is closed anew.
private func close(
  _ words: [String], in folder: String, home: String, say: (Line) -> Void
) throws {
  let began = ContinuousClock.now
  let checkout = try ReviewedCheckout(holding: folder)
  // an id holds a /, so where no word is an outcome the first with none was meant for one
  let outcome =
    words.firstIndex { outcomesOfASession.contains($0) }
    ?? words.dropFirst().firstIndex { !$0.contains("/") } ?? words.endIndex
  guard outcome > 0 else {
    throw Refused(
      "nothing closed: no finding's id stands before \(words[0]): write one or more, as one-gate review findings lists "
        + "them")
  }
  let closing = try closingRead(Array(words[outcome...]), in: checkout.root)
  var ids: [String] = []
  var seen: Set<String> = []
  var wrong: [String] = []
  for given in words[..<outcome] {
    do {
      let id = try findingId(given, of: checkout.name)
      if seen.insert(id).inserted { ids.append(id) } else { wrong.append("\(id) is given twice") }
    } catch let refused as Refused { wrong.append(refused.description) }
  }
  try withFindings(home: home, say: say) { findings in
    var closed: [Finding] = []
    // by the outcome's word alone, as each commit that mends one is another
    var before: [String: Int] = [:]
    let time = timestamp()
    for id in ids {
      do {
        let finding = try findings.toClose(id, as: closing.outcome)
        if !finding.isOpen {
          before[String(finding["outcome"]?.prefix { $0 != " " } ?? "no outcome"), default: 0] += 1
        }
        closed.append(finding.closed(closing, at: time))
      } catch let refused as Refused {
        try refuseIfInterrupted()
        wrong.append(refused.description)
      }
    }
    guard wrong.isEmpty else {
      throw Refused("nothing closed: \(wrong.joined(separator: "\n"))")
    }
    let count = "\(ids.count) finding\(ids.count == 1 ? "" : "s") of \(checkout.name)"
    let pushed = try findings.change(
      closed, message: "\(closing.outcome): \(count) closed\n\n\(ids.joined(separator: "\n"))")
    let anew =
      before.isEmpty
      ? ""
      : ", \(before.values.reduce(0, +)) of them closed before ("
        + before.sorted { $0.key < $1.key }.map { "\($0.value) as \($0.key)" }.joined(
          separator: ", ")
        + ")"
    say(
      .passed(
        "one-gate review: closed \(ids.count == 1 ? ids[0] : count) as \(closing.outcome)\(anew), pushed to "
          + "\(findings.origin) as \(pushed), whose message names \(ids.count == 1 ? "it" : "each") "
          + "(\(seconds(since: began))s)"))
  }
}

/// The checkout a session works in, and the name its findings are filed by.
private struct ReviewedCheckout {
  let root: String
  let name: String

  init(holding folder: String) throws {
    root = try Repository(holding: folder).root
    name = try reviewedName(of: root)
  }
}

private func isAName(_ name: String) -> Bool {
  !name.isEmpty && !name.hasPrefix(".") && name.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil
}

/// The id given, as the list names it, or as the path of its file: one of `repository`'s findings.
private func findingId(_ given: String, of repository: String) throws -> String {
  var id = Substring(given)
  if let at = id.range(of: "/\(findingsCloneInHome)/") { id = id[at.upperBound...] }
  if id.hasSuffix(".md") { id = id.dropLast(3) }
  let parts = id.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
  guard parts.count == 2, parts.allSatisfy(isAName) else {
    throw Refused(
      "\(given) is no finding's id, which is <repository>/<name>, as one-gate review findings lists it"
    )
  }
  guard parts[0] == repository else {
    throw Refused(
      "\(given) is a finding of \(parts[0]), and this checkout is of \(repository): close it in a "
        + "checkout of \(parts[0])")
  }
  return parts.joined(separator: "/")
}

/// The words by which a session says what it did about a finding.
private let outcomesOfASession: Set = ["mended", "no-fault", "not-taken-up"]

/// `mended <commit>`, the commit looked up in `root` and given whole, `no-fault <why>` or `not-taken-up <why>`.
private func closingRead(_ words: [String], in root: String) throws -> Closing {
  let wanted =
    "write `mended <commit>` for one that held, `no-fault \"<why>\"` for one that did not, or `not-taken-up "
    + "\"<why>\"` for one that nobody weighed"
  switch words.first {
  case "mended" where words.count == 2:
    let asked = "nothing closed: whether \(words[1]) is a commit"
    guard let commit = try commitNamed(words[1], whichTells: asked, in: root) else {
      throw Refused(
        "nothing closed: there is no commit \(words[1]) in \(root): run it in the checkout that holds the commit"
      )
    }
    // on origin, so that the finding names a commit others can read, which no amend or rebase takes away
    let fetched = try attempt(git(["fetch", "--quiet", "origin"]), in: root, stoppingAfter: 120)
    guard fetched.end == .exited(0) else {
      throw Refused(
        "nothing closed: git fetch origin in \(root) ended with \(fetched.end): \(why(fetched.text.asOneLog)); the commit "
          + "is looked for on origin, so mend the fetch and run the command again")
    }
    let holding = try answer(
      git(["branch", "--remotes", "--contains", commit, "--format=%(refname)"]), in: root)
    guard holding.split(separator: "\n").contains(where: { $0.hasPrefix("refs/remotes/origin/") })
    else {
      throw Refused(
        "nothing closed: commit \(commit.prefix(12)) is on no branch of origin: push it, then close the finding, "
          + "so that it names a commit others can read")
    }
    return .mended(commit: commit)
  case "no-fault" where words.dropFirst().contains(where: { !$0.allSatisfy(\.isWhitespace) }):
    return .noFault(why: words.dropFirst().joined(separator: " "))
  case "not-taken-up" where words.dropFirst().contains(where: { !$0.allSatisfy(\.isWhitespace) }):
    return .notTakenUp(why: words.dropFirst().joined(separator: " "))
  case "mended": throw Refused("nothing closed: mended takes one commit: \(wanted)")
  case "no-fault": throw Refused("nothing closed: no-fault takes why it is none: \(wanted)")
  case "not-taken-up":
    throw Refused("nothing closed: not-taken-up takes why nobody weighed it: \(wanted)")
  default:
    throw Refused(
      "nothing closed: \(words.first.map { "`\($0)` says no outcome" } ?? "no outcome stands after the ids"): \(wanted)"
    )
  }
}

/// The form of the time of a finding's header and of a range's line, as `2026-12-21T00:44:05+0800`.
func reviewTimeFormat() -> DateFormatter {
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
  return format
}

/// Now, in `reviewTimeFormat`.
func timestamp() -> String { reviewTimeFormat().string(from: Date()) }

/// `work`'s answer, given OneGate's clone of the findings made origin's main again, which no other process changes
/// while it works.
func withFindings<Made>(
  home: String, say: (Line) -> Void, _ work: (FindingsClone) throws -> Made
) throws -> Made {
  let origin = try findingsOrigin(home: home)
  let clone = "\(home)/\(findingsCloneInHome)"
  try FileManager.default.createDirectory(
    atPath: folderHolding(clone), withIntermediateDirectories: true)
  return try whileHolding("\(clone).lock", what: "OneGate's clone of the findings", say: say) {
    try work(FindingsClone(origin: origin, clone: clone))
  }
}

/// OneGate's clone of the findings, made origin's main again.
struct FindingsClone {
  let origin: String
  let clone: String
  /// Origin's main as it was taken, by its short hash.
  let tip: String

  init(origin: String, clone: String) throws {
    self.origin = origin
    self.clone = clone
    if !FileManager.default.fileExists(atPath: "\(clone)/.git") {
      let cloned = try attempt(
        git(["clone", "--quiet", "--no-checkout", origin, clone]), stoppingAfter: 120)
      guard cloned.end == .exited(0) else {
        throw Refused(
          "git clone \(origin) ended with \(cloned.end): \(why(cloned.text.asOneLog)); look at the address `findings` in the "
            + "machine's file ~/\(reviewFileInHome), and at this machine's sign-in to it")
      }
    }
    let configured = try configuredOrigin(of: clone) ?? "no origin"
    guard configured == origin else {
      throw Refused(
        "\(clone) is a clone of \(configured), and the machine's file \(reviewFileInHome) names \(origin): delete "
          + "\(clone), which one-gate makes again")
    }
    _ = try answer(
      git(["-C", clone, "fetch", "--quiet", "origin", "+refs/heads/main:refs/remotes/origin/main"]),
      stoppingAfter: 120)
    // forced, so that a file a killed run wrote, which origin has changed since, does not stop the checkout
    _ = try answer(
      git(["-C", clone, "checkout", "--quiet", "--force", "-B", "main", "origin/main"]))
    _ = try answer(git(["-C", clone, "clean", "--quiet", "-d", "--force", "-x"]))
    tip = try answer(git(["-C", clone, "rev-parse", "--short", "HEAD"]))
  }

  func of(_ repository: String) throws -> [Finding] {
    let folder = "\(clone)/\(repository)"
    guard FileManager.default.fileExists(atPath: folder) else { return [] }
    return try FileManager.default.contentsOfDirectory(atPath: folder).filter {
      $0.hasSuffix(".md")
    }
    .sorted().compactMap { try finding("\(repository)/\($0.dropLast(3))") }
  }

  /// The finding of the file `<id>.md`, nil where there is none; a file that is no finding is refused.
  func finding(_ id: String) throws -> Finding? {
    let path = "\(clone)/\(id).md"
    guard FileManager.default.fileExists(atPath: path) else { return nil }
    guard let finding = Finding(id: id, file: try String(contentsOfFile: path, encoding: .utf8))
    else {
      throw Refused(
        "\(path), in \(origin) at \(tip), is no finding: a finding's file is a line ---, a line <field>: <value> for "
          + "each field with state among them, a line ---, then # <title> and the text, each line ending with LF; "
          + "mend the file in the repository of findings")
    }
    return finding
  }

  /// The finding of `id`, refused where there is none, or where it was closed as `outcome` last: one that was closed as
  /// another is closed anew, as a wrong closing is put right so.
  func toClose(_ id: String, as outcome: String) throws -> Finding {
    guard let finding = try finding(id) else {
      throw Refused(
        "there is no \(clone)/\(id).md in \(origin) at \(tip): an id is the path of its file there, without .md, as "
          + "one-gate review findings lists it")
    }
    guard finding.isOpen || finding["outcome"] != outcome else {
      throw Refused(
        "\(id) was closed as \(outcome) already, at \(finding["closed"] ?? "a time not written")")
    }
    return finding
  }

  /// Writes the findings, and each proof, a file of the machine copied to its path in the clone, commits them as
  /// `message` and pushes that to origin's main: the commit's short hash. A push origin refuses (another machine pushed
  /// first) leaves the clone as origin has it, and says that `nothing` was done and to run the command again.
  func change(
    _ findings: [Finding], proofs: [(from: String, to: String)] = [], message: String,
    nothing: String = "nothing closed"
  ) throws -> String {
    for finding in findings {
      try FileManager.default.createDirectory(
        atPath: folderHolding("\(clone)/\(finding.id)"),
        withIntermediateDirectories: true)
      try Data(finding.file.utf8).write(to: URL(fileURLWithPath: "\(clone)/\(finding.id).md"))
    }
    for proof in proofs {
      let to = "\(clone)/\(proof.to)"
      try FileManager.default.createDirectory(
        atPath: folderHolding(to), withIntermediateDirectories: true)
      if FileManager.default.fileExists(atPath: to) {
        try FileManager.default.removeItem(atPath: to)
      }
      try FileManager.default.copyItem(atPath: proof.from, toPath: to)
    }
    // the program's own author, and no hook: the user's hooks are for what a session commits, and this repository is
    // private, so no message of it is read for private names
    let own = [
      "-C", clone, "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgSign=false", "-c",
      "user.name=one-gate",
      "-c", "user.email=one-gate@localhost",
    ]
    // by files, as Linux starts no program with a word of 128 KiB, which the message of some thousand ids is
    try inFolder { folder in
      let (paths, words) = ("\(folder)/paths", "\(folder)/message")
      try Data((findings.map { "\($0.id).md" } + proofs.map(\.to)).joined(separator: "\0").utf8)
        .write(to: URL(fileURLWithPath: paths))
      try Data(message.utf8).write(to: URL(fileURLWithPath: words))
      // by force, as a proof may be a .gitignore that another of them matches
      _ = try answer(
        git(own + ["add", "--force", "--pathspec-from-file=\(paths)", "--pathspec-file-nul"]))
      _ = try answer(git(own + ["commit", "--quiet", "--file", words]))
    }
    let pushed = try attempt(
      git(own + ["push", "--quiet", "origin", "HEAD:refs/heads/main"]), stoppingAfter: 120)
    guard pushed.end == .exited(0) else {
      _ = try answer(git(["-C", clone, "reset", "--quiet", "--hard", "origin/main"]))
      throw Refused(
        "\(nothing): git push to \(origin) ended with \(pushed.end): \(why(pushed.text.asOneLog)); the clone is origin's "
          + "main again, so where git's words say that another push came first, run the same command again, and "
          + "else mend what they name first")
    }
    return try answer(git(["-C", clone, "rev-parse", "--short", "HEAD"]))
  }
}

/// The machine's file, `reviewFileInHome`: a JSON object whose keys are `findings`, the git address of the private
/// repository of findings, and `reviewers`, a list of the agents that review (`Reviewer`), in whose order they do. Each
/// command needs its own key alone, and a key that is not one of these is refused, so a misspelt one is not passed over;
/// `plans`, the key of the one reviewer before 0.38.0, and `reviewer`, before 0.39.0, are refused with what to write.
struct ReviewMachineFile {
  let path: String
  let findings: String?
  /// None on a machine that reviews nothing.
  let reviewers: [Reviewer]
  /// The files and folders of the machine's own tools, by their whole paths, that a review's sandbox shows read-only
  /// where they stand, beside the system's own (`ReviewSandbox`). None of them may hold a key, as each reviewer reads it.
  let shown: [String]

  static let findingsWanted =
    "\"findings\": \"<the git address of the private repository of findings>\""

  init(home: String) throws {
    path = "\(home)/\(reviewFileInHome)"
    let wanted =
      "write \(path) as a JSON object of \(Self.findingsWanted), and on a machine that reviews "
      + "\"reviewers\": [\(Reviewer.wanted), …] and \"shown\": [\"<whole path of the machine's tools that a review may "
      + "run>\", …]"
    guard let data = FileManager.default.contents(atPath: path) else {
      throw Refused("there is no \(path): \(wanted)")
    }
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw Refused("\(path) is no JSON object: \(wanted)")
    }
    if object["plans"] != nil {
      throw Refused(
        "\(path) has the key plans, which is reviewers since OneGate 0.39.0, a list, and the reviewer's own key "
          + "reviewer is name, and its prompt plan-prompt: \(wanted)")
    }
    if object["reviewer"] != nil {
      throw Refused(
        "\(path) has the key reviewer, which is reviewers since OneGate 0.39.0, a list: write the reviewer it gives as "
          + "one of the list, with the key environment, {} where it is given no variable: \(wanted)"
      )
    }
    if let other = object.keys.sorted().first(where: {
      !["findings", "reviewers", "shown"].contains($0)
    }) {
      throw Refused("\(path) has the key \(other), which one-gate review does not read: \(wanted)")
    }
    if let given = object["findings"] {
      guard let origin = given as? String, !origin.isEmpty else {
        throw Refused("\(path)'s findings is no address: write \(Self.findingsWanted)")
      }
      findings = origin
    } else {
      findings = nil
    }
    let file = path
    if let given = object["reviewers"] {
      guard let list = given as? [Any], !list.isEmpty else {
        throw Refused("\(path)'s reviewers is no list of one or more: \(wanted)")
      }
      reviewers = try list.enumerated().map {
        try Reviewer($0.element, number: $0.offset + 1, in: file)
      }
    } else {
      reviewers = []
    }
    guard let shown = (object["shown"] ?? [String]()) as? [String],
      shown.allSatisfy({ $0.hasPrefix("/") })
    else {
      throw Refused("\(path)'s shown is no list of whole paths: \(wanted)")
    }
    self.shown = shown
    guard reviewers.isEmpty || object["shown"] != nil else {
      throw Refused(
        "\(path) gives reviewers and no shown, the machine's tools a review may run, [] for none: \(wanted)"
      )
    }
    let names = reviewers.map(\.name)
    if let twice = names.first(where: { name in names.count { $0 == name } > 1 }) {
      throw Refused(
        "\(path) gives two reviewers the name \(twice), by which their notes, findings and locks are kept apart: "
          + "write a name of its own in each")
    }
  }

  func findingsOrigin() throws -> String {
    guard let findings else {
      throw Refused("\(path) gives no findings: write \(Self.findingsWanted) in it")
    }
    return findings
  }

  func givenReviewers() throws -> [Reviewer] {
    guard !reviewers.isEmpty else {
      throw Refused(
        "\(path) gives no reviewers, so this machine reviews nothing: write \"reviewers\": [\(Reviewer.wanted), …] in "
          + "it, on a Linux machine where each is signed in")
    }
    return reviewers
  }
}

/// The address of the findings, from the machine's file.
private func findingsOrigin(home: String) throws -> String {
  try ReviewMachineFile(home: home).findingsOrigin()
}
