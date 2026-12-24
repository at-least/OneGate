import Foundation

/// A tool that OneGate itself starts for a step of a kind, and how its version is asked: a step's pass is of it, as it is of
/// the Swift. What a `"run"` starts nobody knows, and README's "What it runs" says what its writer does.
package struct ToolOfAStep: Hashable, Sendable {
  package enum Name: String, Sendable {
    case java
    case node
    case xcode = "Xcode"
  }

  let name: Name
  /// The program asked, with the step's own variables and in the folder it runs in, by the root: a version may be chosen by
  /// either.
  let words: [String]
  let environment: [String: String]
  let folder: String?

  init(_ name: Name, askedBy words: [String], environment: [String: String], in folder: String?) {
    self.name = name
    self.words = words
    self.environment = environment
    self.folder = folder
  }

  /// The version in what the tool printed; nil where it has none.
  static func version(of name: Name, in printed: String) -> String? {
    switch name {
    // a JAVA_TOOL_OPTIONS is told before it
    case .java: printed.firstMatch(of: /\ version "([^"\s]+)"/).map { String($0.1) }
    case .node: printed.firstMatch(of: /^(v\d\S*)$/.anchorsMatchLineEndings()).map { String($0.1) }
    // two betas of one Xcode differ in the build alone
    case .xcode:
      printed.firstMatch(of: /^Xcode (\S+)\s+Build version (\S+)/.anchorsMatchLineEndings()).map {
        "\($0.1) \($0.2)"
      }
    }
  }
}

extension DescribedEntry {
  /// The tool this entry's kind starts, beside Swift, whose version every record holds; nil of a kind that starts none, and
  /// of `"run"`.
  var tool: ToolOfAStep? {
    switch kind {
    case .run, .swiftTest, .refuseLines: nil
    case .nodeTest:
      ToolOfAStep(.node, askedBy: ["node", "--version"], environment: environment, in: folder)
    case .xcodebuildTest:
      ToolOfAStep(.xcode, askedBy: ["xcodebuild", "-version"], environment: environment, in: nil)
    case .gradleTest(let tests):
      javaOfGradle(running: under + tests.words, in: tests.project)
    case .gradleDetekt(let detekt): javaOfGradle(running: gradle([detekt.task]), in: detekt.project)
    case .detekt: ToolOfAStep(.java, askedBy: ["java", "-version"], environment: [:], in: nil)
    }
  }

  /// The Java that Gradle's wrapper starts Gradle with, as `javaRefusal` finds it.
  private func javaOfGradle(running words: [String], in project: String) -> ToolOfAStep {
    let home = homesOfJava(startedBy: words, environment: environment).first ?? nil
    return ToolOfAStep(
      .java, askedBy: [home.map { "\($0)/bin/java" } ?? "java", "-version"],
      environment: environment, in: project)
  }
}

/// The versions of the tools that the steps of one run are of, each asked once, when the first step of it is looked at.
package final class VersionsOfTools: ~Sendable {
  private let root: String
  private var asked: [ToolOfAStep: String] = [:]

  package init(root: String) { self.root = root }

  /// Each as a record holds it, `node v22.1.0`. One that does not run here, or prints no version, is `node unknown`: no step
  /// that OneGate starts with it passes, so no pass is of it, and the step says itself what is wrong.
  package func said(of tools: Set<ToolOfAStep>) throws -> Set<String> {
    try Set(tools.map { "\($0.name.rawValue) \(try version(of: $0))" })
  }

  private func version(of tool: ToolOfAStep) throws -> String {
    if let known = asked[tool] { return known }
    var version: String?
    do {
      let (end, printed) = try attempt(
        tool.words, in: tool.folder.map { "\(root)/\($0)" } ?? root,
        environment: .ofThisProcess(adding: tool.environment),
        stoppingAfter: secondsForAVersion)
      if end == .exited(0) { version = ToolOfAStep.version(of: tool.name, in: printed.asOneLog) }
    } catch {
      try refuseIfInterrupted()
    }
    asked[tool] = version ?? "unknown"
    return version ?? "unknown"
  }
}

/// Far more than a tool takes to print its version, on a busy machine too.
private let secondsForAVersion = 60

/// What stands before the tools in the line of a whole run's pass, after its parts' names.
private let toolsMark = "; run by "

/// The end of a whole run's pass that names the tools its steps ran with, before what it left to another system; empty where
/// none is known but Swift.
package func saidOfTools(_ tools: Set<String>) -> String {
  tools.isEmpty ? "" : toolsMark + tools.sorted().joined(separator: ", ")
}

/// The tools that the line of a whole run's pass names, as `saidOfTools` wrote them.
package func tools(in line: String) -> Set<String> {
  guard let from = line.range(of: toolsMark)?.upperBound else { return [] }
  let rest = line[from...]
  let end = rest.range(of: leftMark)?.lowerBound ?? rest.endIndex
  return Set(rest[..<end].components(separatedBy: ", "))
}
