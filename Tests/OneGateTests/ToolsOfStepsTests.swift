import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Node, as a program that prints what the file `version` beside the repository holds, which no step reads.
private func node(in folder: String) -> ToolOfAStep {
  ToolOfAStep(.node, askedBy: ["cat", "../version"], environment: [:], in: nil)
}

private func run(in folder: String, node version: String, _ run: Run = .changed) throws -> [Line] {
  try version.write(
    toFile: "\(folderHolding(folder))/version", atomically: true, encoding: .utf8)
  let tool = node(in: folder)
  let part = Part("p", kinds: [.nodeTest, .run], tools: [tool]) { (steps) throws(PartStopped) in
    try steps.step("web", of: [.nodeTest], with: [tool], reads: ["a"]) {}
    try steps.step("other", of: [.run], with: [], reads: ["a"]) {}
  }
  var said: [Line] = []
  _ = runGate([part], repository: folder, run: run) { said.append(withoutTheMachine($0)) }
  return said
}

private let runsWithAnother =
  "p: web runs again, though nothing it reads changed since it passed by OneGate \(oneGateVersion), as it runs with node "
  + "v24.0.0 now, and ran with node v22.1.0 (said of the first step alone that runs for it)"

@Test func aStepRunsAgainWithAnotherVersionOfTheToolOneGateStartsForIt() throws {
  try inRepository(["a": "1"]) { folder in
    _ = try run(in: folder, node: "v22.1.0\n")
    let skipped = Line.passed("p: skipped web other")
    #expect(try run(in: folder, node: "v22.1.0\n").contains(skipped))
    let again = try run(in: folder, node: "v24.0.0\n")
    #expect(again.contains(.passed(runsWithAnother)), "\(again)")
    #expect(again.contains(.passed("p: passed web; skipped other")), "\(again)")
    // the pass by the one before is kept, as a machine may go back to it
    #expect(try run(in: folder, node: "v22.1.0\n").contains(skipped))
  }
}

/// A whole run's pass, by which a step with no end of its own kept is skipped, names the tools too.
@Test func aCommitsPassServesAStepWithTheToolsItNamesAlone() throws {
  try inRepository(["a": "1"]) { folder in
    _ = try run(in: folder, node: "v22.1.0\n", .all)
    let records = "\(folder)/.git/gate-records"
    let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let line = try #require(try linesOfARecord("\(records)/\(tree)").last)
    #expect(line.hasSuffix(": p; run by node v22.1.0"), "\(line)")
    // the files are a run's of all already, whatever the machine's tools are by now
    #expect(
      try run(in: folder, node: "v24.0.0\n").contains { "\($0)".contains("already passed") })
    try FileManager.default.removeItem(atPath: "\(records)/steps")
    try write(["b": "1"], in: folder)
    try commit("what no step reads", in: folder)
    let again = try run(in: folder, node: "v24.0.0\n")
    #expect(again.contains(.passed(runsWithAnother)), "\(again)")
    #expect(again.contains(.passed("p: passed web; skipped other")), "\(again)")
    try FileManager.default.removeItem(atPath: "\(records)/steps")
    #expect(
      try run(in: folder, node: "v22.1.0\n").contains(.passed("p: skipped web other")))
  }
}

@Test func theLineOfAWholeRunsPassIsReadWithItsToolsAndWithWhatItLeft() throws {
  let on = "Linux, Swift 6.4.3, OneGate 0.1.2 (0123456789ab)"
  let tools: Set = ["java 21.0.9", "node v22.1.0"]
  for left in ["", "; left to macOS: app"] {
    let line = entry(of: ["a", "b"], on: on) + saidOfTools(tools) + left
    let read = try #require(LineOfAPass(line))
    #expect(read.tools == tools)
    #expect(read.names == "a b")
    #expect(isPass(line, of: entry(of: ["a", "b"], on: on)))
    #expect(!isPass(line, of: entry(of: ["a"], on: on)))
    #expect(leftToTheOther(in: line) == (left.isEmpty ? [] : ["app"]))
  }
  #expect(LineOfAPass(entry(of: ["a"], on: on))?.tools == [])
}

/// Each tool's own words, a Java's options told before them.
@Test func theVersionOfEachToolIsReadFromWhatItPrints() {
  let java = """
    Picked up JAVA_TOOL_OPTIONS: -Dx=1
    openjdk version "21.0.9" 2025-10-21
    OpenJDK Runtime Environment (build 21.0.9+10-1)
    """
  #expect(ToolOfAStep.version(of: .java, in: java) == "21.0.9")
  #expect(ToolOfAStep.version(of: .node, in: "v22.1.0\n") == "v22.1.0")
  let xcode = "Xcode 26.0\nBuild version 17A324\n"
  #expect(ToolOfAStep.version(of: .xcode, in: xcode) == "26.0 17A324")
  for name in [ToolOfAStep.Name.java, .node, .xcode] {
    #expect(ToolOfAStep.version(of: name, in: "The operation couldn't be completed.") == nil)
  }
}

@Test func aToolThatDoesNotRunIsOfNoKnownVersion() throws {
  let versions = VersionsOfTools(root: "/")
  let tools: Set = [
    ToolOfAStep(.java, askedBy: ["/no/bin/java"], environment: [:], in: nil),
    ToolOfAStep(.node, askedBy: ["false"], environment: [:], in: nil),
  ]
  #expect(try versions.said(of: tools) == ["java unknown", "node unknown"])
}
