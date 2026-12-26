import Foundation

let notesFolder = "refs/notes/gate/"

/// Each system writes a ref of its own, so that neither's push meets the other's.
func noteRef(of system: GateSystem) -> String { notesFolder + system.rawValue.lowercased() }

/// The exit status where what was asked for was done to its end and origin has no note of it, as origin did not take it or
/// git could not tell what is to be noted: of `one-gate test --all --note`, each of whose steps passed, so that the same
/// words note it once that is mended, but as `whatNotingAgainDoes` says where the image may have another Swift by then; and
/// of `one-gate review one`, whose reviewer was started (`EndOfOneReview`).
package let doneWithNoNote: Int32 = 75

/// The exit status of `one-gate test --all --note --unattended` where the first run failed as the commit's failure does
/// (`isOfTheCommit`), and the second passed, or found a pass of every step recorded meanwhile.
let passedAtTheSecondRunAlone: Int32 = 76

/// The exit status of `one-gate test --all --note --unattended` where the run failed and the cause may be the machine's, the
/// network's or another repository's crash (`isOfTheCommit`), whether or not it passed when it ran once more, so that a
/// program that starts it asks for no mend of the commit, as it does at 1.
let notSurelyTheCommits: Int32 = 78

/// The exit status where a machine could not do what another program sent it, so that nothing is known of the commit and
/// nothing is noted of it: of `one-gate test --all --note --unattended`, no run of which came to an end, of `one-gate test
/// --all --note` in a process that is traced (`refuseANoteWhereTraced`), and of `one-gate review one`, which started no
/// reviewer (`EndOfOneReview`).
package let couldNotRun: Int32 = 77

/// What the command that notes a recorded pass (`typedToNoteThePass`) does, said after it as its subject: `noStep`, which
/// says that no step runs, but where the container's file leaves the Swift open, as the pass is then of the Swift of its
/// day and the image may have another.
func whatNotingAgainDoes(in root: String, elseSaying noStep: String) throws -> String {
  guard let open = try whatLeavesTheSwiftOpenHere(repository: root) else { return noStep }
  return
    "builds the image to ask its Swift, as \(open) fixes none, and notes this pass with no step run again where that is "
    + "the Swift that passed, and else runs every step"
}

struct NotNoted: Error, CustomStringConvertible {
  let description: String
}

/// Tells of the pass of every step that is recorded here for HEAD's files: a git note on the commit, its record's line
/// (`entry(of:on:counts:)`, with the tools and what was left to another system, as `; left to macOS: app`), pushed to origin, where `one-gate passed` reads it on any machine.
func notePass(
  of names: [String], on toolchain: String, for systems: [GateSystem], in repository: Repository,
  say: (Line) -> Void
) throws {
  let toNote = typedToNoteThePass(by: try ownProgram())
  let does = try whatNotingAgainDoes(
    in: repository.root, elseSaying: "runs no step where the pass is recorded")
  func recorded() throws -> (commit: String, line: String)? {
    do {
      // which throws where git cannot read HEAD, as the questions after it take that for a HEAD that is not there
      guard try headOrNoFile(of: repository.root) == "HEAD" else { return nil }
      guard let commit = try repository.commit("HEAD"), let tree = try repository.tree(of: "HEAD")
      else {
        throw Refused(
          "git gives no commit or no tree of the HEAD of \(repository.root), though it has one\n"
            + "\(try mendOfWhatIsLacking(in: repository.root))")
      }
      return try passRecorded(
        in: try repository.recordFile(of: tree), for: entry(of: names, on: toolchain)
      ).map { (commit, $0) }
    } catch {
      try refuseIfInterrupted()
      throw NotNoted(
        description:
          "every step passed, but the record of it cannot be read, so origin has no note of it and one-gate passed does not "
          + "know: once git answers, run \(toNote) again, which \(does): \(error)"
      )
    }
  }
  guard let (commit, line) = try recorded() else {
    throw Refused(
      "the pass is recorded for no files HEAD holds, and a note is a commit's: commit what is not, and run "
        + "\(toNote) again; what the gate itself wrote in the checkout while it ran, it is to write elsewhere"
    )
  }
  for system in GateSystem.allCases
  where !systems.contains(system) && line.contains(leftMark + system.rawValue) {
    throw Refused(
      "\(line): yet the gate does not say that it runs on \(system.rawValue): add \"\(system.described)\" to \(said(.systems))"
    )
  }
  let ref = noteRef(of: .current)
  let short = commit.prefix(12)
  var wasThere = false
  let refusal = try pushed(commit, to: ref, in: repository, say: say) {
    wasThere = $0 == line
    return wasThere ? nil : line
  }
  if let refusal {
    throw NotNoted(
      description:
        "every step passed and is recorded here, but origin has no note of it, so one-gate passed does not know: run "
        + "\(toNote) again, which \(does): \(refusal)")
  }
  say(
    .passed(
      wasThere
        ? "gate: origin has the note of this pass on \(short): \(line)"
        : "gate: noted on \(short) and pushed, \(ref): \(line)"))
}

/// Says after a run that noted nothing that its pass, where it is recorded, has no note, and what notes it: `one-gate
/// passed` would refuse the commit, and nothing else says so before a release or a tag asks it. It is silent where this
/// clone knows of a note, by another Swift or OneGate too, as `one-gate passed` takes any; origin is not asked, whose newer
/// one the command that is told fetches.
func sayWhereThePassHasNoNote(
  _ names: [String], on toolchain: String, in repository: Repository, say: (Line) -> Void
) throws {
  let isCommitted: Bool
  do {
    let (tree, untrusted) = try repository.writeTree()
    guard untrusted == nil,
      try passRecorded(
        in: try repository.recordFile(of: tree), for: entry(of: names, on: toolchain)) != nil
    else { return }
    isCommitted = try tree == repository.tree(of: "HEAD")
    if isCommitted, let commit = try repository.commit("HEAD"),
      try repository.note(of: commit, in: noteRef(of: .current)) != nil
    {
      return
    }
  } catch {
    try refuseIfInterrupted()
    say(
      .failed(
        "gate: whether this pass has a note, which one-gate passed reads, is not known: \(error)"))
    return
  }
  let toNote = typedToNoteThePass(by: try ownProgram())
  let does = try whatNotingAgainDoes(
    in: repository.root, elseSaying: "notes it, and runs no step again")
  say(
    .passed(
      "gate: this clone knows no note of this pass, and one-gate passed, which a release and a library's tag ask, reads notes "
        + "alone: "
        + (isCommitted
          ? "\(toNote) \(does)"
          : "a note is a commit's, and HEAD holds other files: commit these, then run \(toNote)")
    ))
}

/// How often a note is made and pushed, as another run may push its own between the fetch and the push.
private let triesOfANote = 3

/// Gives the commit the note that `text` makes of what origin's has, nil where that is to stay, and answers why origin
/// does not have it, nil once it has. It is made and pushed anew, `triesOfANote` times in all and each said, where origin
/// refused the push or has another note after it: anything else that fails, as a fetch, ends it.
func pushed(
  _ commit: String, to ref: String, in repository: Repository, say: (Line) -> Void,
  _ text: (_ noted: String?) -> String?
) throws -> String? {
  var refusal = ""
  for number in 1...triesOfANote {
    do {
      try repository.fetchNotes([ref])
      guard let wanted = try repository.pushNote(of: commit, to: ref, say: say, text) else {
        return nil
      }
      try repository.fetchNotes([ref])
      if try repository.note(of: commit, in: ref) == wanted { return nil }
      refusal = "origin does not give back the note pushed"
    } catch let error as PushRefused {
      try refuseIfInterrupted()
      refusal = "\(error)"
    } catch {
      try refuseIfInterrupted()
      return number == 1
        ? "\(error)" : "at try \(number), \(error)\nafter this at the one before: \(refusal)"
    }
    if number < triesOfANote {
      say(
        .passed(
          "gate: origin did not take the note of \(commit.prefix(12)) in \(ref) at try \(number) of \(triesOfANote), and it is "
            + "made and pushed anew of what origin has now, as another run may have pushed its own meanwhile: \(refusal)"
        ))
    }
  }
  return "after \(triesOfANote) tries, \(refusal)"
}

/// Adds a line to those the commit's note has, as `pushed` gives it one.
func pushed(
  line: String, to ref: String, of commit: String, in repository: Repository, say: (Line) -> Void
) throws -> String? {
  try pushed(commit, to: ref, in: repository, say: say) { noted in
    let lines = (noted ?? "").split(separator: "\n").map(String.init)
    return lines.contains(line) ? nil : (lines + [line]).joined(separator: "\n")
  }
}

/// The parts a note's line names, and what its system left to each other one (`app`, `site/screens`).
private func read(_ note: String) -> (parts: Set<String>, left: Set<String>) {
  let whole = note.components(separatedBy: leftMark)
  func names(_ text: String) -> Set<String> {
    Set((text.components(separatedBy: ": ").last ?? "").split(separator: " ").map(String.init))
  }
  return (names(String(whole[0].prefix { $0 != ";" })), Set(leftToTheOther(in: note)))
}

/// What a line of a record or a note says was left to the other system, in the line's order.
func leftToTheOther(in line: String) -> [String] {
  let halves = line.components(separatedBy: leftMark)
  guard halves.count == 2 else { return [] }
  return (halves[1].components(separatedBy: ": ").last ?? "").split(separator: " ").map(String.init)
}

/// What one system left to the other that the other did not run either: it has no such part, as where an `#if os` hides
/// it, or left it in its turn.
private func ranNowhere(_ notes: [String]) -> [String] {
  let read = notes.map(read)
  return read.indices.flatMap { one in
    read[one].left.filter { name in
      let part = name.split(separator: "/").first.map(String.init) ?? name
      return !read.indices.contains {
        $0 != one && read[$0].parts.contains(part) && !read[$0].left.contains(name)
          && !read[$0].left.contains(part)
      }
    }
  }.sorted()
}

/// Refuses a commit without a pass noted of each system the gate runs on, naming those it failed on, with what failed,
/// and those that miss, and says each that has one.
func refuseUnlessPassed(
  _ name: String, on systems: [GateSystem], in repository: Repository, say: (Line) -> Void
) throws {
  guard let commit = try repository.commit(name) else {
    throw Refused("\(name) names no commit of \(repository.root): give a commit's name or hash")
  }
  try repository.fetchNotes([notesFolder, failuresRef, undecidedFolder])
  let failure = FailureNote(try repository.note(of: commit, in: failuresRef) ?? "")
  var missing: [GateSystem] = []
  var failed: [String] = []
  var notes: [String] = []
  for system in systems {
    if let note = try repository.note(of: commit, in: noteRef(of: system)) {
      say(.passed("gate: \(commit.prefix(12)) passed: \(note)"))
      notes.append(note)
    } else if let what = failure.whatFailed(on: system) {
      failed.append(
        "\(commit.prefix(12)) failed on \(system.rawValue): \(what): \(failuresRef) has its note (git notes "
          + "--ref=gate-failed show \(commit.prefix(12))). Mend it and ask of the mend's commit; where no file of the "
          + "repository is at fault, one-gate test --all --note on this commit runs it again")
    } else if let what = undecidedEnds(
      in: try repository.note(of: commit, in: undecidedRef(of: system))
    ).last {
      failed.append(
        "\(commit.prefix(12)) has no pass on \(system.rawValue), and no failure that is surely its own: \(what): "
          + "find why, and one-gate test --all --note on this commit gives it a pass")
    } else {
      missing.append(system)
    }
  }
  if missing.isEmpty, failed.isEmpty {
    let nowhere = Set(ranNowhere(notes)).sorted()
    if nowhere.isEmpty { return }
    throw Refused(
      "each system passed, but \(nowhere.joined(separator: " ")) ran on none: the one that left it says the other runs "
        + "it, and the other has no such part or left it too: give the part to both, with \"only-on\" in \(descriptionFile) where one alone runs it"
    )
  }
  if missing.isEmpty { throw Refused(failed.joined(separator: "\n")) }
  let names = missing.map(\.rawValue).joined(separator: " and ")
  let failures = failed.map { "\($0)\n" }.joined()
  // a clone of a checkout asks that checkout, which has the notes its own last fetch brought
  if let folder = try repository.originThatIsAFolder() {
    throw Refused(
      "\(failures)\(commit.prefix(12)) has no pass of every step on \(names): this clone's origin is \(folder), a checkout on "
        + "this machine, and the runs of GitHub and of the machines' timers note theirs on that one's origin: ask "
        + "there, one-gate passed "
        + "\(commit.prefix(12)) in \(folder)")
  }
  throw Refused(
    "\(failures)\(commit.prefix(12)) has no pass of every step on \(names): one-gate test --all --note \(Run.unattended), which "
      + "a timer starts for main's newest commit on a machine of each system missing, or for Linux GitHub's run of "
      + "\(gateWorkflow) where the repository has one, notes it once it passed: wait for it, or run one-gate test --all "
      + "--note on this commit on a machine of each"
  )
}
