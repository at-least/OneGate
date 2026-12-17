import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private let workflowFile = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .appending(path: "../../.github/workflows/gate-on-github.yml")

/// The shell script of the workflow's step `name`, with the inputs and the matrix's system as a run of 30 minutes on
/// Linux has them.
private func script(ofStep name: String) throws -> String {
  let workflow = try String(contentsOf: workflowFile, encoding: .utf8)
  let step = try #require(
    workflow.components(separatedBy: "      - name: \(name)\n").dropFirst().first)
  let body = try #require(step.components(separatedBy: "        run: |\n").dropFirst().first)
  return body.split(separator: "\n", omittingEmptySubsequences: false)
    .prefix { $0.isEmpty || $0.hasPrefix("          ") }
    .map { $0.dropFirst(min(10, $0.count)) }.joined(separator: "\n")
    .replacingOccurrences(of: "${{ inputs.minutes }}", with: "30")
    .replacingOccurrences(of: "${{ matrix.system }}", with: "Linux")
}

/// The note of a failed run, as the step that keeps it writes it from what the gate printed and how it ended.
private func failureNote(printed: String, status: String?) throws -> String {
  try inFolder { temp in
    try Data(printed.utf8).write(to: URL(fileURLWithPath: "\(temp)/gate.txt"))
    if let status {
      try Data("\(status)\n".utf8).write(to: URL(fileURLWithPath: "\(temp)/status"))
    }
    let kept = try script(ofStep: "the end of what a failed run printed is kept")
    try run(["bash", "-c", kept], environment: ["RUNNER_TEMP": temp, "HOME": temp])
    return try String(contentsOfFile: "\(temp)/failed/Linux.txt", encoding: .utf8)
  }
}

/// A gate that ended by itself, whatever its last line, came to an end of its own: one that passed and could not push
/// its note (75), or left a folder it could not remove, is no run ended at its bound.
@Test func aRunThatEndedByItselfIsToldByItsStatus() throws {
  let passedWithNoNote = try failureNote(
    printed:
      "p: passed a\ngate: every step passed and is recorded here, but origin has no note of it\n",
    status: "75")
  #expect(!passedWithNoNote.contains("came to no end of its own"), "\(passedWithNoNote)")
  #expect(passedWithNoNote.contains("gate test --all --note ended with exit status 75"))
  let left = try failureNote(
    printed: "gate: left /tmp/x, which cannot be removed: delete it\n", status: "1")
  #expect(!left.contains("came to no end of its own"), "\(left)")
}

/// No status written: the step was ended at its bound.
@Test func aRunWithNoStatusIsToldAsEndedAtItsBound() throws {
  let ended = try failureNote(printed: "p: a started\n", status: nil)
  #expect(ended.contains("it came to no end of its own: it was ended after 30 minutes"), "\(ended)")
}

/// The step that runs the gate writes how it ended, for the step after it to read.
@Test func theGatesStepWritesItsStatus() throws {
  try inFolder { temp in
    try FileManager.default.createDirectory(
      atPath: "\(temp)/bin", withIntermediateDirectories: true)
    for (name, text) in [
      ("gate", "echo 'gate: failed at p/a'; exit 1"), ("swift", "echo 'Swift version 6'"),
    ] {
      try Data("#!/bin/sh\n\(text)\n".utf8).write(to: URL(fileURLWithPath: "\(temp)/bin/\(name)"))
      try run(["chmod", "+x", "\(temp)/bin/\(name)"])
    }
    let gateStep = try script(ofStep: "gate test --all --note")
    let path = "\(temp)/bin:\(ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")"
    let (end, _) = try attempt(
      ["bash", "-c", gateStep],
      environment: ["RUNNER_TEMP": temp, "RUNNER_OS": "Linux", "PATH": path])
    #expect(end == .exited(1))
    #expect(try String(contentsOfFile: "\(temp)/status", encoding: .utf8) == "1\n")
  }
}

/// The macOS machine's label names the Xcode major version the default of `xcode` is of, as the run looks for that
/// Xcode's folder on it.
@Test func theMacOSLabelIsOfTheXcodeTheWorkflowTakes() throws {
  let workflow = try String(contentsOf: workflowFile, encoding: .utf8)
  let label = try #require(workflow.firstMatch(of: /'xcode-(?<major>\d+)'/)?.output.major)
  let given = try #require(
    workflow.firstMatch(of: /\n {6}xcode:\n(?: {8}.*\n)*? {8}default: "(?<version>[\d.]+)"/)?.output
      .version)
  #expect(given.split(separator: ".").first == label, "label xcode-\(label), default \(given)")
}
