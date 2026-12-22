import Foundation
import OneGate
import OneGateFixtures
import Testing

private let system = GateSystem.current.rawValue

/// A clone as another program makes it on the machine a whole gate is sent to: `origin` is where the notes go, and the
/// runs' outputs are kept in `home`.
private struct Sent {
  let origin: String
  let clone: String
  let home: String

  /// As in the container, which the whole gate on Linux is run in, as no test here has docker.
  func onegate(_ words: String...) throws -> (end: End, text: String) {
    try attempt(
      ["\(try folderOfOnegate())/onegate"] + words, in: clone,
      environment: ["ONEGATE_CONTAINER": "a test", "HOME": home])
  }

  func unattended() throws -> (end: End, text: String, last: String) {
    let ran = try onegate("test", "--all", "--note", "--unattended")
    return (ran.end, ran.text, String(ran.text.split(separator: "\n").last ?? ""))
  }

  func note(_ ref: String) -> String? {
    try? gitAnswer(["notes", "--ref=\(ref)", "show", "main"], in: origin)
  }
}

/// `script` is the gate's one step, `src/unit`.
private func withAGate(
  _ script: String, checks: [String] = [], files: [String: String] = [:],
  _ work: (Sent) throws -> Void
) throws {
  let gate = describedGate(describedStep("unit", script), checks: checks)
  try inRepository(["src/a": "1", "onegate.json": gate].merging(files) { $1 }) { origin in
    let folder = URL(fileURLWithPath: origin).deletingLastPathComponent().path
    let sent = Sent(origin: origin, clone: "\(folder)/clone", home: "\(folder)/home")
    try FileManager.default.createDirectory(atPath: sent.home, withIntermediateDirectories: true)
    try git(["clone", "--quiet", origin, sent.clone], in: folder)
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: sent.clone)
    }
    try work(sent)
  }
}

private func refuseEachPush(to origin: String) throws {
  try write([".git/hooks/update": "#!/bin/sh\nexit 1\n"], in: origin)
  try makeExecutable("\(origin)/.git/hooks/update")
  try git(["config", "core.hooksPath", "\(origin)/.git/hooks"], in: origin)
}

@Test func anUnattendedPassIsNotedAndSaidLast() throws {
  try withAGate("true") { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(0), "\(ran.text)")
    #expect(ran.last.contains(" on \(system) passed every step, and origin has the note"))
    #expect(sent.note("gate/\(system.lowercased())")?.hasPrefix("\(system), Swift ") == true)
    #expect(sent.note("gate-failed") == nil)
  }
}

@Test func anUnattendedFailureIsNotedAndItsLastLinesSayWhatFailed() throws {
  try withAGate("echo the cause; grep -q 1 src/a") { sent in
    #expect(try sent.unattended().end == .exited(0))
    let passed = try gitAnswer(["rev-parse", "--short=12", "HEAD"], in: sent.clone)
    try write(["src/a": "2"], in: sent.clone)
    try commit("the commit that breaks it", in: sent.clone)
    try git(["checkout", "--quiet", "--detach"], in: sent.origin)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: sent.clone)

    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(ran.last.hasSuffix(" on \(system): failed at src/unit (exit status 1)"), "\(ran.last)")
    #expect(
      ran.text.contains(
        "did not pass: failed at src/unit; run once more, it ended so: failed at src/unit."),
      "\(ran.text)")
    let message = try #require(ran.text.components(separatedBy: " did not pass: ").last)
    #expect(message.contains("the cause\n"), "\(message)")
    #expect(
      message.contains("All it printed: \(sent.home)/.cache/onegate/unattended/"), "\(message)")
    #expect(
      message.contains("Commits since the last full pass, \(passed), the newest first:\n"),
      "\(message)")
    #expect(message.contains(" the commit that breaks it\n"), "\(message)")
    #expect(sent.note("gate-failed")?.hasSuffix("\ngate: failed at src/unit") == true)

    let asked = try sent.onegate("passed")
    #expect(asked.end == .exited(1))
    #expect(asked.text.contains(" failed on \(system): failed at src/unit: "), "\(asked.text)")
    // the system no run was noted of is named beside it
    #expect(asked.text.contains(" has no pass of every step on "), "\(asked.text)")
  }
}

/// It fails each first run, and passes as its step runs once more.
@Test func anUnattendedRunThatPassesTheSecondTimeIsNotedAsNeither() throws {
  let script = "[ -e ../again ] && { rm ../again; exit 0; }; touch ../again; exit 1"
  try withAGate(script) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(76), "\(ran.text)")
    #expect(
      ran.last.hasSuffix(": failed at src/unit, and passed when it ran once more (exit status 76)"),
      "\(ran.last)")
    #expect(sent.note("gate-failed") == nil)
    #expect(sent.note("gate/\(system.lowercased())") == nil)
    let undecided = "gate-undecided/\(system.lowercased())"
    let once = " failed at src/unit; then passed when it ran once more"
    #expect(sent.note(undecided)?.hasSuffix(once) == true)
    let asked = try sent.onegate("passed")
    #expect(
      asked.text.contains(
        " has no pass on \(system), and no failure that is surely its own: failed at src/unit; then passed"
      ),
      "\(asked.text)")
  }
}

/// After a check the second run is of every step, whose pass is none to be noted by the next run in the clone.
@Test func aCheckThatPassesTheSecondTimeLeavesNoPassForTheNextRun() throws {
  let flaky = describedCheck(
    "build", "[ -e ../again ] && { rm ../again; exit 0; }; touch ../again; exit 1")
  try withAGate("true", checks: [flaky]) { sent in
    for _ in 1...2 {
      let ran = try sent.unattended()
      #expect(ran.end == .exited(76), "\(ran.text)")
      #expect(sent.note("gate/\(system.lowercased())") == nil)
    }
    let lines = sent.note("gate-undecided/\(system.lowercased())")?.split(separator: "\n").count
    #expect(lines == 2)
  }
}

/// It may be docker's, the network's or the machine's as well as the commit's, and is said to be neither; nothing it
/// printed goes into the note, as that may name a machine's folders.
@Test func anUnattendedFailureThatNamesNoStepIsNotNotedAsTheCommits() throws {
  try withAGate("true", files: ["src/b.swift": "let  a=1\n"]) { sent in
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(sent.note("gate-failed") == nil)
    let note = try #require(sent.note("gate-undecided/\(system.lowercased())"))
    #expect(note.contains("no step it names, and why is in the run's output alone"), "\(note)")
    #expect(!note.contains(sent.clone), "\(note)")
  }
}

@Test func anUnattendedRunWhoseNoteIsRefusedSaysSo() throws {
  try withAGate("true") { sent in
    try refuseEachPush(to: sent.origin)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(75), "\(ran.text)")
    #expect(ran.last.contains("passed every step, and the note of it could not be pushed"))
  }
  try withAGate("false") { sent in
    try refuseEachPush(to: sent.origin)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(1), "\(ran.text)")
    #expect(ran.text.contains("How it ended is NOT noted on the commit"), "\(ran.text)")
    #expect(sent.note("gate-failed") == nil)
  }
}

/// None of these is the commit's failure, so none is noted: another machine may run it.
@Test func aRunThatCannotBeginIsToldByAStatusOfItsOwnAndNotNoted() throws {
  try withAGate("true") { sent in
    let without = try sent.onegate("test", "--all", "--unattended")
    #expect(without.end == .exited(77), "\(without.text)")
    #expect(without.text.contains("onegate test --all --note --unattended"), "\(without.text)")
    let noSwift = try attempt(
      ["\(try folderOfOnegate())/onegate", "test", "--all", "--note", "--unattended"],
      in: sent.clone, environment: ["HOME": sent.home, "PATH": "\(sent.home)/empty"])
    #expect(noSwift.end == .exited(77), "\(noSwift.text)")

    #if os(Linux)
      // a docker that does not answer is the machine's, not the commit's
      try write(["bin/docker": "#!/bin/sh\necho no daemon; exit 1\n"], in: sent.home)
      try makeExecutable("\(sent.home)/bin/docker")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      let noDocker = try attempt(
        ["env"] + onThisMachine() + [
          "\(try folderOfOnegate())/onegate", "test", "--all", "--note", "--unattended",
        ], in: sent.clone, environment: ["HOME": sent.home, "PATH": "\(sent.home)/bin:\(path)"])
      #expect(noDocker.end == .exited(77), "\(noDocker.text)")
      #expect(noDocker.text.contains("docker does not answer"), "\(noDocker.text)")
    #endif

    try write(["src/a": "not committed"], in: sent.clone)
    let ran = try sent.unattended()
    #expect(ran.end == .exited(77), "\(ran.text)")
    #expect(ran.last.hasSuffix("the lines above say why (exit status 77)"), "\(ran.last)")
    #expect(try gitAnswer(["for-each-ref", "refs/notes"], in: sent.origin).isEmpty)
  }
}

#if os(Linux)
  /// The look is noted on the commit, whatever it found, and changes nothing of how it ended.
  @Test func aLookAtTheReadsIsNotedOnItsCommitWhereItIsAsked() throws {
    try withAGate("cat other") { sent in
      try write(["other": "1"], in: sent.clone)
      try commit("other", in: sent.clone)
      try git(["checkout", "--quiet", "--detach"], in: sent.origin)
      try git(["push", "--quiet", "origin", "HEAD:main"], in: sent.clone)
      let unasked = try sent.onegate("reads")
      #expect(unasked.end == .exited(1), "\(unasked.text)")
      #expect(sent.note("gate-reads") == nil)
      let look = try sent.onegate("reads", "--note")
      #expect(look.end == .exited(1), "\(look.text)")
      #expect(look.text.contains("reads files its reads do not name"), "\(look.text)")
      #expect(sent.note("gate-reads")?.contains(#""judged":true"#) == true)
    }
    try withAGate("cat src/a") { sent in
      // what a machine lacks is no look, so another may do it
      try write(["strace": "#!/bin/sh\nexit 1\n"], in: sent.home)
      try makeExecutable("\(sent.home)/strace")
      let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
      let without = try attempt(
        ["\(try folderOfOnegate())/onegate", "reads", "--note"], in: sent.clone,
        environment: [
          "ONEGATE_CONTAINER": "a test", "HOME": sent.home, "PATH": "\(sent.home):\(path)",
        ])
      #expect(without.end == .exited(69), "\(without.text)")
      #expect(sent.note("gate-reads") == nil)
      try refuseEachPush(to: sent.origin)
      let look = try sent.onegate("reads", "--note")
      #expect(look.end == .exited(75), "\(look.text)")
    }
  }
#endif
