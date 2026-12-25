import Foundation
import OneGateFixtures
import Synchronization
import Testing

@testable import OneGate
@testable import OneGateSteps

private let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux
private let server = Part("server") { (steps) throws(PartStopped) in try steps.step("unit") {} }

/// A clone, as one machine has it, of an origin whose one commit every part passed for there.
private func withPassedClone(
  of parts: [Part], image: String = "swift:6.4.3-trixie",
  _ work: (_ clone: Repository, _ folder: String) throws -> Void
) throws {
  try inRepository(["a": "1", containerFile: "FROM \(image)\n"]) { origin in
    let folder = URL(fileURLWithPath: origin).deletingLastPathComponent().path
    let clone = try cloned(origin, as: "clone", in: folder)
    guard runGate(parts, repository: clone.root, run: .all, say: { _ in }) == 0 else {
      throw Refused("the parts given failed")
    }
    try work(clone, folder)
  }
}

private func cloned(_ origin: String, as name: String, in folder: String) throws -> Repository {
  try git(["clone", "--quiet", origin, "\(folder)/\(name)"], in: folder)
  for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
    try git(["config", key, value], in: "\(folder)/\(name)")
  }
  return try Repository(holding: "\(folder)/\(name)")
}

private func refusal(_ work: () throws -> Void) -> String? {
  do {
    try work()
    return nil
  } catch {
    return "\(error)"
  }
}

/// What one machine's record cannot say: each has its own, and neither runs the other's parts.
@Test func aCommitPassedOnceEachSystemOfTheGateHasANoteOfIt() throws {
  try withPassedClone(of: [server]) { clone, folder in
    let systems = GateSystem.allCases
    let none = refusal { try refuseUnlessPassed("HEAD", on: systems, in: clone) { _ in } }
    #expect(none?.contains("has no pass of every step on Linux and macOS") == true)

    try notePass(of: ["server"], on: try toolchain(), for: systems, in: clone) { _ in }
    // read in another clone, as on another machine
    let there = try cloned("\(folder)/repository", as: "there", in: folder)
    let half = refusal { try refuseUnlessPassed("HEAD", on: systems, in: there) { _ in } }
    #expect(half?.contains("has no pass of every step on \(other.rawValue): ") == true)
    try refuseUnlessPassed("HEAD", on: [.current], in: there) { _ in }

    // the other system's, pushed by its own machine
    let passed = try gitAnswer(["rev-parse", "HEAD"], in: there.root)
    try there.pushNote(of: passed, to: noteRef(of: other), say: { _ in }) { _ in
      "\(other.rawValue), Swift 1: app"
    }
    var said: [Line] = []
    try refuseUnlessPassed("HEAD", on: systems, in: clone) { said.append($0) }
    #expect(said.count == 2)
    #expect(
      said.contains(.passed("gate: \(passed.prefix(12)) passed: \(other.rawValue), Swift 1: app")))

    // a commit after it has none
    try write(["a": "2"], in: clone.root)
    try commit("second", in: clone.root)
    #expect(refusal { try refuseUnlessPassed("HEAD", on: systems, in: clone) { _ in } } != nil)
    #expect(refusal { try refuseUnlessPassed("HEAD~1", on: systems, in: clone) { _ in } } == nil)
  }
}

@Test func aNoteIsAddedToThoseAnotherCloneOfTheSystemPushed() throws {
  try withPassedClone(of: [server]) { clone, folder in
    try notePass(of: ["server"], on: try toolchain(), for: [.current], in: clone) { _ in }
    // a clone made anew, whose refs know nothing of the note, passes a later commit
    let anew = try cloned("\(folder)/repository", as: "anew", in: folder)
    let first = try gitAnswer(["rev-parse", "HEAD"], in: anew.root)
    try write(["a": "2"], in: anew.root)
    try commit("second", in: anew.root)
    #expect(runGate([server], repository: anew.root, run: .all) { _ in } == 0)
    try notePass(of: ["server"], on: try toolchain(), for: [.current], in: anew) { _ in }
    for name in [first, "HEAD"] {
      try refuseUnlessPassed(name, on: [.current], in: anew) { _ in }
    }
    var said: [Line] = []
    try notePass(of: ["server"], on: try toolchain(), for: [.current], in: anew) { said.append($0) }
    #expect(said.map { "\($0)".contains("origin has the note") } == [true])
  }
}

@Test func aPassOfFilesHEADDoesNotHoldIsNotNoted() throws {
  try withPassedClone(of: [server]) { clone, _ in
    try write(["a": "2"], in: clone.root)
    try commit("not run", in: clone.root)
    let why = refusal {
      try notePass(of: ["server"], on: try toolchain(), for: [.current], in: clone) { _ in }
    }
    #expect(why?.contains("the pass is recorded for no files HEAD holds") == true)
  }
}

/// Every step passed for the files, which are HEAD's: a commit or a tree that git has lost is no reason to commit them.
@Test(arguments: [
  ("HEAD", "whether HEAD is a commit is not known in "),
  ("HEAD^{tree}", "git gives no commit or no tree of the HEAD of "),
])
func aPassWhoseCommitGitHasLostIsNotNotedAndNoFaultOfTheFiles(lost: String, says: String) throws {
  try withPassedClone(of: [server]) { clone, _ in
    let toolchain = try toolchain()
    try loseTheObject(try gitAnswer(["rev-parse", lost], in: clone.root), in: clone.root)
    let refused = #expect(throws: NotNoted.self) {
      try notePass(of: ["server"], on: toolchain, for: [.current], in: clone) { _ in }
    }
    #expect(
      refused?.description.contains(says) == true,
      "\(refused?.description ?? "")")
  }
}

private final class Ran: Sendable {
  let times = Mutex(0)
}

/// A release asks one-gate passed, which knows nothing of a pass no note tells, and to run every step again for the note
/// may take an hour.
@Test func aPassWithNoNoteIsToldWithTheCommandThatNotesItAndRunsNoStep() throws {
  let ran = Ran()
  let counted = Part("server") { (steps) throws(PartStopped) in
    try steps.step("unit") { ran.times.withLock { $0 += 1 } }
  }
  try withPassedClone(of: [counted]) { clone, _ in
    /// As by hand on the machine, where a whole run begins a container on Linux, but where the pass is found before.
    func test(_ words: String...) -> (status: Int32, said: [Line]) {
      var said: [Line] = []
      let status = gateRun(
        ["test"] + words, on: [.current], repository: clone.root, inAContainer: false,
        say: { said.append($0) }, privateRepositories: { [] }
      ) { [counted] }
      return (status, said)
    }
    let toNote =
      "gate: this clone knows no note of this pass, and one-gate passed, which a release and a library's tag ask, reads notes "
      + "alone: "
    let notNoted = test("--all")
    #expect(notNoted.status == 0, "\(notNoted.said)")
    // this process's own file, as no one-gate on the PATH is it
    let again = typedInAShell([try ownProgram(), "test", "--all", "--note"])
    let told = Line.passed("\(toNote)\(again) notes it, and runs no step again")
    #expect(notNoted.said.last == told)

    let noted = test("--all", "--note")
    #expect(noted.status == 0, "\(noted.said)")
    try refuseUnlessPassed("HEAD", on: [.current], in: clone) { _ in }
    #expect(ran.times.withLock { $0 } == 1)
    let after = test("--all")
    #expect(!after.said.contains(told), "\(after.said)")
    // one-gate passed takes the note of another machine's Swift or OneGate too
    let head = try #require(try clone.commit("HEAD"))
    let refusal = try pushed(head, to: noteRef(of: .current), in: clone, say: { _ in }) { noted in
      noted == "another: server" ? nil : "another: server"
    }
    #expect(refusal == nil)
    let byAnother = test("--all")
    #expect(!byAnother.said.contains(told), "\(byAnother.said)")

    try write(["a": "2"], in: clone.root)
    #expect(runGate([counted], repository: clone.root, run: .all, say: { _ in }) == 0)
    let notCommitted = test("--all")
    #expect(
      notCommitted.said.last
        == .passed(
          "\(toNote)a note is a commit's, and HEAD holds other files: commit these, then run \(again)"
        ))
  }
}

/// Whoever is told to run the gate again for the note alone waits for a build and maybe for every step, where the image may
/// have another Swift than the one that passed.
@Test(arguments: ["swift:6.4.3-trixie", "swiftlang/swift:nightly-main-trixie"])
func theCommandThatNotesAPassSaysWhatItRunsWhereTheSwiftIsOpen(image: String) throws {
  try withPassedClone(of: [server], image: image) { clone, _ in
    let isOpen = image.contains("nightly") && GateSystem.current == .linux
    let does =
      "builds the image to ask its Swift, as \(containerFile):1: FROM \(image) fixes none, and notes this pass with no "
      + "step run again where that is the Swift that passed, and else runs every step"
    let command = typedInAShell([try ownProgram(), "test", "--all", "--note"])
    let toolchain = try toolchain()
    var said: [Line] = []
    try sayWhereThePassHasNoNote(["server"], on: toolchain, in: clone) { said.append($0) }
    let told = "\(said)"
    #expect(
      told.contains("\(command) \(isOpen ? does : "notes it, and runs no step again")"), "\(told)")

    func refused() -> String {
      refusal { try notePass(of: ["server"], on: toolchain, for: [.current], in: clone) { _ in } }
        ?? ""
    }
    try git(["remote", "set-url", "origin", "/nowhere"], in: clone.root)
    let notTaken = refused()
    #expect(
      notTaken.contains(
        "\(command) again, which \(isOpen ? does : "runs no step where the pass is recorded"): "),
      "\(notTaken)")
    try loseTheObject(try gitAnswer(["rev-parse", "HEAD"], in: clone.root), in: clone.root)
    let notRead = refused()
    #expect(
      notRead.contains(
        "\(command) again, which \(isOpen ? does : "runs no step where the pass is recorded"): "),
      "\(notRead)")
  }
}

/// A pass is of the program that gave it, and the installed one, which `one-gate` names in a shell, may be another: by
/// it every step would run again.
@Test func theCommandThatRunsThisProgramAgainNamesItsFileWhereOneGateIsAnother() throws {
  try inFolder { folder in
    let own = "\(folder)/a checkout/one-gate"
    try write(
      ["a checkout/one-gate": "#!/bin/sh\n", "installed/one-gate": "#!/bin/sh\n"], in: folder)
    for program in [own, "\(folder)/installed/one-gate"] { try makeExecutable(program) }
    try FileManager.default.createDirectory(
      atPath: "\(folder)/linked", withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/linked/one-gate", withDestinationPath: own)
    let byItsPath = "'\(own)' test --all"
    for (path, typed) in [
      ("\(folder)/a checkout:\(folder)/installed", "one-gate test --all"),
      ("\(folder)/linked", "one-gate test --all"),
      ("\(folder)/installed:\(folder)/linked", byItsPath), ("\(folder)", byItsPath),
      ("", byItsPath),
    ] {
      #expect(typedToRunThisAgain(["test", "--all"], program: own, path: path) == typed, "\(path)")
    }
  }
}

@Test func aMistypedNoteIsRefusedWithEveryWordOfTheRun() {
  let refused = #expect(throws: Refused.self) { try Run.asked(by: ["--all", "--notes"]) }
  #expect(refused?.description.hasSuffix(": \(usage(of: "test"))") == true)
}

/// The clone's own ref holds a note the push did not bring: it was taken for origin's.
@Test func aNoteOriginRefusedIsNeverSaidToBeThere() throws {
  try withPassedClone(of: [server]) { clone, folder in
    try hook("update", "exit 1", in: "\(folder)/repository")
    let why = refusal {
      try notePass(of: ["server"], on: try toolchain(), for: [.current], in: clone) { _ in }
    }
    #expect(
      why?.hasPrefix("every step passed and is recorded here, but origin has no note") == true)
    #expect(refusal { try refuseUnlessPassed("HEAD", on: [.current], in: clone) { _ in } } != nil)
    // and nothing of the tries is left in the clone
    #expect(try gitAnswer(["for-each-ref", "refs/notes"], in: clone.root).isEmpty)
  }
}

/// Between the read of a commit's note and the push of the one made of it, another machine pushes a line of its own and
/// another command of this clone fetches the notes: the line stays.
@Test func aNoteFetchedWhileAnotherIsMadeOfTheOlderOneIsNotLost() throws {
  try withPassedClone(of: [server]) { clone, folder in
    let there = try cloned("\(folder)/repository", as: "there", in: folder)
    let head = try #require(try clone.commit("HEAD"))
    var tries = 0
    let refusal = try pushed(head, to: readsRef, in: clone, say: { _ in }) { noted in
      tries += 1
      if tries == 1 {
        #expect(throws: Never.self) {
          try there.pushNote(of: head, to: readsRef, say: { _ in }) { _ in "theirs" }
          try clone.fetchNotes([readsRef])
        }
      }
      return [noted, "ours"].compactMap { $0 }.joined(separator: "\n")
    }
    #expect(refusal == nil)
    let note = try gitAnswer(
      ["notes", "--ref=\(readsRef)", "show", head], in: "\(folder)/repository")
    #expect(note == "theirs\nours")
    #expect(tries == 2)
  }
}

/// Has the clone start `script` in place of the program of origin's that `side` of git's names, each start counted, and
/// answers how many there were.
private func counting(
  _ side: String, of clone: Repository, in folder: String, running script: String,
  _ work: () throws -> Void
) throws -> Int {
  let count = "\(folder)/starts-of-\(side)"
  try write(["starts-of-\(side)": ""], in: folder)
  try git(["config", "remote.origin.\(side)", "echo 1 >>'\(count)'; \(script)"], in: clone.root)
  try work()
  return try String(contentsOfFile: count, encoding: .utf8).split(separator: "\n").count
}

/// What a second try mends is a ref of origin's that another run moved: an origin that does not answer is asked once, and
/// its answer is the refusal.
@Test func aNoteIsTriedAgainForNoOriginThatDoesNotAnswer() throws {
  for side in ["uploadpack", "receivepack"] {
    try withPassedClone(of: [server]) { clone, folder in
      let head = try #require(try clone.commit("HEAD"))
      var said: [Line] = []
      var refusal: String?
      let starts = try counting(side, of: clone, in: folder, running: "false") {
        refusal = try pushed(head, to: readsRef, in: clone, say: { said.append($0) }) { _ in "x" }
      }
      #expect(starts == 1, "\(side)")
      #expect(said.isEmpty, "\(said)")
      let why = try #require(refusal)
      #expect(why.contains(side == "uploadpack" ? "git fetch " : "git push "), "\(why)")
    }
  }
}

/// Each try is said as it comes, and how many there were with the refusal.
@Test func aPushThatOriginRefusesIsTriedThreeTimesAndEachTryIsSaid() throws {
  try withPassedClone(of: [server]) { clone, folder in
    try hook("update", "echo 1 >>\(folder)/refused; exit 1", in: "\(folder)/repository")
    let head = try #require(try clone.commit("HEAD"))
    var said: [String] = []
    let refusal = try pushed(head, to: readsRef, in: clone, say: { said.append("\($0)") }) { _ in
      "x"
    }
    let refused = try String(contentsOfFile: "\(folder)/refused", encoding: .utf8)
    #expect(refused == "1\n1\n1\n")
    #expect(said.count == 2, "\(said)")
    for (line, number) in zip(said, 1...) {
      #expect(line.contains("gate: origin did not take the note of "), "\(line)")
      #expect(line.contains("at try \(number) of 3, and it is made and pushed anew"), "\(line)")
    }
    #expect(refusal?.hasPrefix("after 3 tries, git push ") == true, "\(refusal ?? "none")")
  }
}

@Test func aPushRefusedOnceIsTriedAgain() throws {
  try withPassedClone(of: [server]) { clone, folder in
    try hook("update", "[ -e again ] || { touch again; exit 1; }", in: "\(folder)/repository")
    try notePass(of: ["server"], on: try toolchain(), for: [.current], in: clone) { _ in }
    try refuseUnlessPassed("HEAD", on: [.current], in: clone) { _ in }
  }
}

/// A hook of `repository`'s own, run whatever the machine's git configuration says: a core.hooksPath there (a global
/// hooks folder) would hide .git/hooks, so the repository names its own.
private func hook(_ name: String, _ script: String, in repository: String) throws {
  try write([".git/hooks/\(name)": "#!/bin/sh\n\(script)\n"], in: repository)
  try makeExecutable("\(repository)/.git/hooks/\(name)")
  try git(["config", "core.hooksPath", "\(repository)/.git/hooks"], in: repository)
}

@Test func whatEachSystemLeftToTheOtherIsNoPass() throws {
  try withPassedClone(of: [server]) { clone, _ in
    let head = try gitAnswer(["rev-parse", "HEAD"], in: clone.root)
    for (linux, macOS, nowhere) in [
      ("a b; left to macOS: b", "a b; left to Linux: a", nil),
      // hidden by an #if os
      ("a b; left to macOS: b", "a", "b"),
      ("a; left to macOS: a/x", "a; left to Linux: a/x", "a/x"),
      ("a; left to macOS: a/x", "a", nil),
    ] as [(String, String, String?)] {
      try clone.fetchNotes()
      try clone.pushNote(of: head, to: noteRef(of: .linux), say: { _ in }) { _ in
        "Linux, Swift 1: \(linux)"
      }
      try clone.pushNote(of: head, to: noteRef(of: .macOS), say: { _ in }) { _ in
        "macOS, Swift 1: \(macOS)"
      }
      let why = refusal {
        try refuseUnlessPassed("HEAD", on: GateSystem.allCases, in: clone) { _ in }
      }
      #expect(why?.contains("but \(nowhere ?? "") ran on none") == nowhere.map { _ in true })
    }
  }
}

@Test func aStepForAnotherSystemThanItsPartsIsRefused() throws {
  let part = Part("p", on: .current) { (steps) throws(PartStopped) in
    try steps.step("screens", on: other) {}
  }
  try inRepository(["a": "1"]) { folder in
    var said: [Line] = []
    #expect(runGate([part], repository: folder, run: .all) { said.append($0) } == 1)
    #expect(said.contains { "\($0)".contains("so it runs on none") })
  }
}

/// Else the step would be run nowhere, and the commit taken as passed.
@Test func aStepLeftToASystemTheGateDoesNotNameIsRefused() throws {
  let site = Part("site") { (steps) throws(PartStopped) in try steps.step("screens", on: other) {} }
  try withPassedClone(of: [site]) { clone, _ in
    let why = refusal {
      try notePass(of: ["site"], on: try toolchain(), for: [.current], in: clone) { _ in }
    }
    #expect(why?.contains("add \"\(other.described)\" to \"systems\" of one-gate.json") == true)
  }
}

/// The runs of all are GitHub's, whose passes are in no clone's record: without them each clone's last pass grows old.
@Test func aChangedRunGoesByThePassAnotherMachineNoted() throws {
  let steps = Part("server") { (steps) throws(PartStopped) in
    try steps.step("a", reads: ["a"]) {}
    try steps.step("any") {}
  }
  try withPassedClone(of: [steps]) { clone, folder in
    try write(["b/x": "1"], in: clone.root)
    try commit("a gate", in: clone.root)
    try git(["config", "receive.denyCurrentBranch", "ignore"], in: "\(folder)/repository")
    try git(["push", "--quiet", "origin", "HEAD:refs/heads/main"], in: clone.root)
    #expect(runGate([steps], repository: clone.root, run: .all) { _ in } == 0)
    let there = try cloned("\(folder)/repository", as: "there", in: folder)
    try notePass(of: ["server"], on: try toolchain(), for: [.current], in: clone) { _ in }
    try write(["c": "1"], in: there.root)
    var said: [Line] = []
    #expect(
      runGate([steps], repository: there.root, run: .changed) { said.append($0) } == 0
    )
    let lines = said.map { "\($0)" }
    #expect(lines.contains { $0.contains("server: a skipped: nothing it reads changed since") })
    #expect(lines.contains { $0.contains("server: any passed") })

    func after(_ on: String) throws -> Int? {
      try there.lookForPasses(of: ["server"], on: on, servingEach: [.run], with: ToolsHere())
        .servingEachStep?.after
    }
    let own = try toolchain()
    #expect(try after(own.replacing(#/Swift [^,]+/#, with: "Swift 0.1")) == nil)

    // origin gone, as with no network: what was fetched before still counts
    try git(["remote", "set-url", "origin", "\(folder)/gone"], in: there.root)
    #expect(try after(own) == 0)
  }
}

@Test func aPassIsAskedOfTheCheckoutAClonesOriginIs() throws {
  try withPassedClone(of: [server]) { clone, folder in
    let why = refusal { try refuseUnlessPassed("HEAD", on: [.current], in: clone) { _ in } }
    #expect(
      why?.contains(
        "this clone's origin is \(folder)/repository, a checkout on this machine") == true)
  }
}
