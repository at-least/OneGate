import Foundation

/// The line of a whole run's pass, of a tree's record or a commit's note, as a step with no end of its own kept is skipped
/// by it, whatever version gave it.
struct LineOfAPass: Equatable {
  /// `Linux, Swift 6.4.3`.
  let on: String
  let version: String
  let counts: CountsWritten
  /// Those its steps ran with, `web/unit's node v22.1.0`.
  let tools: Set<String>
  /// The parts' names, as the line has them.
  let names: String

  /// Nil of a line that holds no counts, as of a OneGate that wrote none, and of one that is no whole run's.
  init?(_ line: String) {
    guard let program = line.range(of: ofOneGate),
      let from = line.range(of: ", \(CountsWritten.beginning)"),
      let end = line.range(of: ": ", range: from.upperBound..<line.endIndex),
      program.upperBound <= from.lowerBound,
      let counts = CountsWritten(line[from.lowerBound..<end.lowerBound].dropFirst(2)),
      let version = line[program.upperBound..<from.lowerBound].split(separator: " ").first
    else { return nil }
    on = String(line[..<program.lowerBound])
    self.version = String(version)
    self.counts = counts
    let names = line[end.upperBound...]
    self.names = String(names.prefix { $0 != ";" })
    tools = OneGateSteps.tools(in: String(names))
  }
}

/// What stands before the version in a toolchain (`toolchain(printedBy:)`), after the system and the Swift.
let ofOneGate = ", OneGate "

/// The system and the Swift of a toolchain, `Linux, Swift 6.4.3`: what a step's pass is of beside its counts.
func systemAndSwift(of toolchain: String) -> String {
  String(toolchain[..<(toolchain.range(of: ofOneGate)?.lowerBound ?? toolchain.endIndex)])
}

/// The kinds of the steps that `parts` run on this system, and of what those rest on.
func kindsRunHere(by parts: [Part]) -> Set<KindOfAStep> {
  parts.filter { $0.system == nil || $0.system == .current }.reduce(into: []) {
    $0.formUnion($1.kinds)
  }
}

/// The tools OneGate starts for those.
func toolsRunHere(by parts: [Part]) -> Set<ToolOfAStep> {
  parts.filter { $0.system == nil || $0.system == .current }.reduce(into: []) {
    $0.formUnion($1.tools)
  }
}

/// A commit every step passed for, by which OneGate, which counts and with which tools, and how many commits of HEAD came after it.
struct CommitThatPassed {
  let commit: String
  let tree: String
  let after: Int
  let version: String
  let counts: CountsWritten
  let tools: Set<String>
}

/// What a look for the last commits every step passed for came to.
struct LookForPasses {
  /// The newest commit by each counts and tools that a pass was given by, the newest first, up to `servingEachStep`, beyond which
  /// no step needs one.
  let passes: [CommitThatPassed]
  /// The newest whose counts serve a step of each kind asked for, and which names each tool.
  let servingEachStep: CommitThatPassed?
  /// The commits it was looked for among, as a line that none was found says it: the last as many as the look's bound, or,
  /// where HEAD's history is shorter, all of it this clone holds, as a shallow one holds a part.
  let among: String

  /// Which of `passes` was the newest where none serves each step, by whose counts or by which tools it does not; nil where
  /// there is none.
  let saidOfTheLastBefore: String?
}

/// The most tools that a run's first line and its last name, as each step may have another.
private let toolsSaidAtMost = 3

/// What is said of the newest pass, which does not serve each step of `kinds` that runs by `counts` and with `tools`.
private func saidOf(
  _ last: CommitThatPassed, notServing kinds: Set<KindOfAStep>, by counts: CountsOfSteps,
  with tools: ToolsHere
) -> String {
  let others = tools.differences(from: last.tools)
  let what = [
    last.counts.serve(kinds, by: counts) ? nil : "counts", others.isEmpty ? nil : "tools",
  ].compactMap { $0 }.joined(separator: " and ")
  let more =
    others.count > toolsSaidAtMost ? "; and so of \(others.count - toolsSaidAtMost) more" : ""
  return
    " by the \(what) of now, the last one before being \(last.commit.prefix(12)), by OneGate \(last.version)"
    + (others.isEmpty ? "" : " (\(others.prefix(toolsSaidAtMost).joined(separator: "; "))\(more))")
}

extension Repository {
  /// Looks for the newest of HEAD's last `bound` commits that every step of the parts `names` passed for on the system and
  /// with the Swift of `toolchain`, by the record of its tree or by the note of it, as GitHub's run leaves one, that this
  /// clone holds: the newest whose counts serve a step of each of `kinds` and which the `tools` of now are served by,
  /// and the newer ones by others.
  func lookForPasses(
    of names: [String], on toolchain: String, servingEach kinds: Set<KindOfAStep>,
    with tools: ToolsHere,
    by counts: CountsOfSteps = countsOfSteps, amongTheLast bound: Int = commitsLookedBack
  ) throws -> LookForPasses {
    let history = "HEAD's history in this clone"
    guard try commit("HEAD") != nil else {
      return LookForPasses(
        passes: [], servingEachStep: nil, among: history, saidOfTheLastBefore: nil)
    }
    let folder = try recordFolder()
    // a commit's note follows its ids, and a NUL each commit
    let commits = paths(
      try read(
        [
          "log", "-z", "--format=%H %T %N", "--notes=\(noteRef(of: .current))", "-n",
          "\(bound)",
          "HEAD",
        ]))
    let among = commits.count < bound ? history : "the last \(bound)"
    let (on, parts) = (systemAndSwift(of: toolchain), names.joined(separator: " "))
    var passes: [CommitThatPassed] = []
    for (after, line) in commits.enumerated() {
      let words = line.split(separator: " ", maxSplits: 2).map(String.init)
      guard words.count >= 2 else { continue }
      let note = words.count == 3 ? words[2].split(separator: "\n").map(String.init) : []
      let recorded = try linesOfARecord("\(folder)/\(words[1])")
      for line in (note + recorded.reversed()).compactMap(LineOfAPass.init)
      where line.on == on && line.names == parts
        && !passes.contains(where: { $0.counts == line.counts && $0.tools == line.tools })
      {
        passes.append(
          CommitThatPassed(
            commit: words[0], tree: words[1], after: after, version: line.version,
            counts: line.counts, tools: line.tools))
      }
      if let whole = passes.first(where: {
        $0.counts.serve(kinds, by: counts)
          && tools.areServed(byAPassWith: $0.tools, leavingOutTheUnknown: true)
      }) {
        return LookForPasses(
          passes: passes, servingEachStep: whole, among: among, saidOfTheLastBefore: nil)
      }
    }
    return LookForPasses(
      passes: passes, servingEachStep: nil, among: among,
      saidOfTheLastBefore: passes.first.map {
        saidOf($0, notServing: kinds, by: counts, with: tools)
      })
  }

  /// What each step may be skipped by, of the files as `tree` has them.
  func whatChanged(since look: LookForPasses, to tree: String) throws -> [LastPass] {
    try look.passes.map {
      LastPass(
        commit: String($0.commit.prefix(12)), version: $0.version, counts: $0.counts,
        tools: $0.tools,
        changed: try changed(from: $0.tree, to: tree))
    }
  }
}
