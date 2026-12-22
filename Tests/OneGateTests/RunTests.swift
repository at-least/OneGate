import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

@Test func theRunIsAllWhenAskedForAndAnotherWordIsRefused() throws {
  #expect(try Run.asked(by: []) == Asked(run: .changed))
  #expect(try Run.asked(by: ["--all"]) == Asked(run: .all))
  #expect(try Run.asked(by: ["--all", "--give-way"]).givesWay)
  #expect(try Run.asked(by: ["--note", "--all"]).notes)
  // a run of the changed steps is an agent's, who waits for it
  #expect(throws: Refused.self) { try Run.asked(by: ["--give-way"]) }
  #expect(
    try Run.asked(by: ["--all", "--note", "--unattended"]) == Asked(run: .all, notes: true))
  for words in [["--all"], ["--note"], ["--all", "--note", "--give-way"]] {
    let refused = #expect(throws: Refused.self) { try Run.asked(by: words + ["--unattended"]) }
    #expect(refused?.description.hasSuffix(": onegate test --all --note --unattended") == true)
  }
  let refused = #expect(throws: Refused.self) { try Run.asked(by: ["--al"]) }
  #expect(
    refused?.description
      == "onegate test takes no --al: --all runs every step (onegate test --all), and with none the steps that read a "
      + "change run (onegate test): \(usage(of: "test"))")
}

private final class Said {
  var lines: [Line] = []
}

private func gate(
  _ arguments: [String], on systems: [GateSystem] = [.linux, .macOS], _ said: Said,
  parts: @escaping () throws -> [Part] = { [] }
) -> Int32 {
  gateRun(
    arguments, on: systems, repository: FileManager.default.currentDirectoryPath,
    say: { said.lines.append($0) }, parts: parts)
}

/// Each subcommand stands in the usage once at least, with the words it takes, and a word it does not take is refused
/// with its own usage alone.
@Test func aWordASubcommandDoesNotTakeIsRefusedWithItsUsage() {
  for command in subcommands {
    #expect(usage().contains("onegate \(command.name)"), "\(command.name)")
    #expect(usage(of: command.name).hasPrefix("onegate \(command.name)"))
  }
  #expect(Set(subcommands.map(\.name)).count == subcommands.count)
  let shipped = "onegate shipped <folder>"
  for (words, refusal) in [
    (["format", "x"], "onegate format takes no x: onegate format"),
    (["times", "x"], "onegate times takes no x: onegate times"),
    (["systems", "x"], "onegate systems takes no x: onegate systems"),
    (["reads", "x"], "onegate reads takes no x: onegate reads [--give-way] [--note]"),
    (["shipped", ""], "onegate shipped takes no empty word: \(shipped)"),
    (["shipped"], "onegate shipped takes the folder to copy the shipped files into: \(shipped)"),
    (
      // the gate runs from the repository's root, so a folder of the caller's is written whole
      ["shipped", "out"],
      "onegate shipped takes the folder as an absolute path, as the gate runs from the repository's root: "
        + "onegate shipped \"$PWD/out\""
    ),
  ] {
    let said = Said()
    #expect(gate(words, said) == 1)
    #expect(said.lines == [.failed("gate: \(refusal)")])
  }
}

private let other: GateSystem = GateSystem.current == .linux ? .macOS : .linux

@Test func aTestOnASystemTheGateDoesNotNameIsRefused() {
  for (systems, part, says) in [
    (
      [other], Part("p") { _ in },
      "the gate runs on \(other.described) alone, as "
    ),
    // else a commit would pass with the part run nowhere
    ([.current], Part("p", on: other) { _ in }, "the part p is left to \(other.rawValue), where"),
  ] as [([GateSystem], Part, String)] {
    let said = Said()
    #expect(gate(["test"], on: systems, said) { [part] } == 1)
    #expect(said.lines.last.map { "\($0)".contains(says) } == true, "\(said.lines)")
  }
}

/// What a run looks at before its parts, in each way it is asked for.
@Test func onegateTestLooksAtTheStandardTheCommitsAndThePlansBeforeItsParts() throws {
  try inRepository(["src": "1\n", ".gitignore": ".build/\n"]) { folder in
    let part = Part("p") { (steps) throws(PartStopped) in try steps.step("a", reads: ["src"]) {} }
    func gate(
      _ words: [String], on systems: [GateSystem] = [.linux, .macOS], inAContainer: Bool = true
    ) -> (status: Int32, lines: [Line]) {
      var lines: [Line] = []
      let status = gateRun(
        words, on: systems, repository: folder, inAContainer: inAContainer,
        say: { lines.append($0) }
      ) { [part] }
      return (status, lines)
    }
    for words in [["test"], ["test", "--all"], ["test", "--all"]] {
      let (status, lines) = gate(words)
      #expect(status == 0, "\(words): \(lines)")
    }
    let again = gate(["test", "--all"]).lines
    #expect(again.last.map { "\($0)".contains("so nothing ran") } == true)
    #expect(
      again.dropFirst().first
        == .passed("gate: the files met the standard as they are, so it was not checked again"))

    // noted on origin, which onegate passed asks
    let origin = "\(folder)/../origin"
    try git(["init", "--quiet", "--bare", origin], in: folder)
    try git(["remote", "add", "origin", origin], in: folder)
    // the commit stands on origin: a first push would publish it, and its message has no trailers
    try git(["push", "--quiet", "origin", "main"], in: folder)
    for (key, value) in [("user.name", "gate"), ("user.email", "gate@example.com")] {
      try git(["config", key, value], in: folder)
    }
    #expect(gate(["passed"], on: [.current]).status == 1)
    let noted = gate(["test", "--all", "--note"], on: [.current])
    #expect(noted.status == 0, "\(noted.lines)")
    #expect(gate(["passed"], on: [.current]).status == 0)
    #expect(gate(["passed", "HEAD"]).status == 1)
    #expect(gate(["systems"]).lines == [.passed("Linux macOS")])
    try FileManager.default.removeItem(atPath: origin)
    #expect(gate(["test", "--all", "--note"], on: [.current]).status == passedWithNoNote)

    // a commit a push would publish is refused a message whose trailers git does not read
    try git(["init", "--quiet", "--bare", origin], in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try write(["notes.md": "a\n"], in: folder)
    try commit("Notes\n\nA body run into them.\nGate: none\nUntested: none", in: folder)
    // whatever the record holds of the tree, and before a container is begun, so the gate that starts one looks
    let untrailed = gate(["test"], inAContainer: false)
    #expect(untrailed.status == 1)
    #expect(gate(["test"]).status == 0, "a run in a container reads no message")
    #expect(
      untrailed.lines.contains {
        guard case .failed(let said) = $0 else { return false }
        return said.contains("Notes: git reads no Gate: and Untested: trailer in its message")
      }, "\(untrailed.lines)")
    try git(["reset", "--quiet", "--hard", "HEAD~1"], in: folder)

    // work beside a plan not reviewed is refused outside a container, and looked for by the gate that starts one
    try write(["plans/20261218-a.md": "# A\n"], in: folder)
    try commit("Plan\n\nGate: none\nUntested: none", in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["fetch", "--quiet", "origin"], in: folder)
    try write(["src.txt": "a\n"], in: folder)
    let held = gate(["test"], inAContainer: false)
    #expect(held.status == 1)
    #expect(
      held.lines.contains {
        guard case .failed(let said) = $0 else { return false }
        return said.contains("plans/20261218-a.md, added by commit ")
      }, "\(held.lines)")
    #expect(
      gate(["test"]).lines.contains(
        .passed(
          "gate: private repositories' names, whether the repository is to have GitHub's workflow, the plans' reviews and "
            + "the commits' trailers were looked at by the gate that started this container"))
    )
    try FileManager.default.removeItem(atPath: "\(folder)/src.txt")
    try git(["rm", "--quiet", "plans/20261218-a.md"], in: folder)
    try commit("Done\n\nGate: none\nUntested: none", in: folder)
    try git(["push", "--quiet", "origin", "HEAD:main"], in: folder)
    try git(["update-ref", "-d", "refs/remotes/origin/main"], in: folder)
    try FileManager.default.removeItem(atPath: origin)
  }
}

/// The files held to the standard with the gate's own settings, and nothing else run: a mend's next look in seconds.
@Test func gateStandardHoldsTheFilesToTheStandardAloneWithTheGatesSettings() throws {
  try inRepository(["old.sh": "echo  'laid out otherwise'\n"]) { folder in
    let kept = try sha256(of: "\(folder)/old.sh")
    var partsMade = 0
    func gate(_ words: [String], frozen: [String: String]) -> (status: Int32, lines: [Line]) {
      var lines: [Line] = []
      let status = gateRun(
        words, on: [.linux, .macOS], frozen: frozen, repository: folder,
        say: { lines.append($0) }
      ) {
        partsMade += 1
        return []
      }
      return (status, lines)
    }
    let off = gate(["standard"], frozen: [:])
    #expect(off.status == 1)
    guard case .failed(let refusal)? = off.lines.last else {
      Issue.record("onegate standard refused nothing: \(off.lines)")
      return
    }
    #expect(refusal.contains("old.sh"), "\(refusal)")
    // the file frozen, as onegate.json gives it, the standard holds it to nothing else
    let met = gate(["standard"], frozen: ["old.sh": kept])
    #expect(met.status == 0, "\(met.lines)")
    // a check that took long, as on a busy machine, is said with its time before the pass
    let said = met.lines.filter { line in
      if case .passed(let text) = line { !text.hasPrefix("gate: the standard: ") } else { true }
    }
    guard said.count == 1, case .passed(let passed)? = said.first else {
      Issue.record("onegate standard said other than its pass: \(met.lines)")
      return
    }
    #expect(passed.hasPrefix("gate: the files meet the standard ("), "\(passed)")
    #expect(partsMade == 0)
    let word = gate(["standard", "old.sh"], frozen: [:])
    #expect(word.status == 1)
    guard case .failed(let usage)? = word.lines.first else {
      Issue.record("onegate standard took a word: \(word.lines)")
      return
    }
    #expect(
      usage.hasPrefix(
        "gate: onegate standard takes no old.sh: onegate standard, onegate standard --each "),
      "\(usage)")
  }
}

/// An error of the system that no refusal was made for says where the run was and that no fix is known; a refusal's own
/// words stand alone, as they hold the fix.
@Test func anErrorNoRefusalWasMadeForIsSaidWithWhereTheRunWas() {
  let path = "/a/repository/src/kite.txt"
  let error = CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: path])
  let said = saidOfAnEnd(by: error, in: "the check of the standard")
  #expect(said.hasPrefix("in the check of the standard, the system gave an error"), "\(said)")
  #expect(said.contains("it knows no fix: "), "\(said)")
  #expect(said.contains(path), "\(said)")
  #expect(saidOfAnEnd(by: Refused("mend it"), in: "the check of the standard") == "mend it")
}
