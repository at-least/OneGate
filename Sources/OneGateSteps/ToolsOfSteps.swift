import Foundation

/// A tool that OneGate itself starts for a step of a kind, and how its version is asked: a step's pass is of it, as it is of
/// the Swift. What a `"run"` starts nobody knows, and README's "The two runs" says what its writer does.
package struct ToolOfAStep: Hashable, Sendable {
  package enum Name: String, Sendable {
    case java
    case node
    case xcode = "Xcode"
  }

  /// The kind of the step it is started for. Two kinds may start another of one name: Gradle the Java of `JAVA_HOME`, detekt
  /// the one of the PATH.
  let kind: KindOfAStep
  let question: Question

  /// How the version is asked, the same for two kinds that start the same.
  struct Question: Hashable {
    let name: Name
    /// The program asked, with the step's own variables and in the folder it runs in, by the root: a version may be chosen by
    /// either.
    let words: [String]
    let environment: [String: String]
    let folder: String?
  }

  init(
    _ name: Name, for kind: KindOfAStep, askedBy words: [String], environment: [String: String],
    in folder: String?
  ) {
    self.kind = kind
    question = Question(name: name, words: words, environment: environment, folder: folder)
  }

  /// As a record names it, before its version: `gradle-test's java`.
  var named: String { "\(kind.rawValue)'s \(question.name.rawValue)" }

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
    let itsKind = kind.kindOfAStep
    return switch kind {
    case .run, .swiftTest, .refuseLines: nil
    case .nodeTest:
      ToolOfAStep(
        .node, for: itsKind, askedBy: ["node", "--version"], environment: environment, in: folder)
    case .xcodebuildTest:
      ToolOfAStep(
        .xcode, for: itsKind, askedBy: ["xcodebuild", "-version"], environment: environment,
        in: nil)
    case .gradleTest(let tests):
      javaOfGradle(running: under + tests.words, in: tests.project)
    case .gradleDetekt(let detekt): javaOfGradle(running: gradle([detekt.task]), in: detekt.project)
    case .detekt:
      ToolOfAStep(
        .java, for: itsKind, askedBy: ["java", "-version"], environment: [:], in: nil)
    }
  }

  /// The Java that Gradle's wrapper starts Gradle with, as `javaRefusal` finds it.
  private func javaOfGradle(running words: [String], in project: String) -> ToolOfAStep {
    let home = homesOfJava(startedBy: words, environment: environment).first ?? nil
    return ToolOfAStep(
      .java, for: kind.kindOfAStep, askedBy: [home.map { "\($0)/bin/java" } ?? "java", "-version"],
      environment: environment, in: project)
  }
}

/// The tools of a step, or of every step of a run, as they are on this machine.
package struct ToolsHere: Equatable, Sendable {
  /// Each as a record holds it, `node-test's node v22.1.0`: by the kind of step it is started for, so that a step goes by no
  /// other's.
  var known: Set<String> = []
  /// The names of those of which no program is found, as in a shell that no login's file set up: what the step passed with
  /// is not run here, and nothing says that it is another now.
  var notFound: Set<String> = []
  /// Why the version of each other is not known, by its name.
  var unknown: [String: String] = [:]

  /// As a record holds them: one of no known version as `node-test's node unknown`, by which no pass serves.
  package var written: Set<String> {
    known.union(notFound.union(unknown.keys).map(withNoVersion))
  }

  /// Whether a pass with `tools` serves by them: it names each that is known, and some version of one that is not found
  /// here. None serves a step of whose tools one's version is not known, now or then. A look for a commit that serves every
  /// step passes over those of now (`leavingOutTheUnknown`), as no commit serves their steps.
  package func areServed(byAPassWith tools: Set<String>, leavingOutTheUnknown: Bool = false) -> Bool
  {
    (leavingOutTheUnknown || unknown.isEmpty) && differences(from: tools).isEmpty
  }

  /// Whether a step's own end with `tools` was of these: its last one counts, a failure too, whatever version of one that
  /// is not found here it names.
  func are(those tools: Set<String>) -> Bool {
    let others = tools.subtracting(known)
    return known.isSubset(of: tools)
      && notFound.union(unknown.keys).allSatisfy { !of($0, in: tools).isEmpty }
      && others.allSatisfy {
        notFound.contains(nameOfATool($0)) || (isOfNoVersion($0) && unknown[nameOfATool($0)] != nil)
      }
  }

  /// How a pass with `tools` was of others, each as the end of a sentence on it: `it ran with node-test's node v22.1.0, and
  /// node-test's node v24.0.0 runs here`.
  package func differences(from tools: Set<String>) -> [String] {
    Set(known.map(nameOfATool)).union(notFound).subtracting(unknown.keys).sorted().compactMap {
      name in
      let here = of(name, in: known)
      let another = here.filter { !tools.contains($0) }
      let then = of(name, in: tools)
      let wasUnknown = then.contains(withNoVersion(name))
      if another.isEmpty, !wasUnknown, !then.isEmpty { return nil }
      let before = then.filter { !known.contains($0) }.map {
        isOfNoVersion($0) ? "\(name), whose version was not known" : $0
      }
      let now = another.isEmpty ? here : another
      // each it names runs here too, beside another of the kind's
      let isOfSomeAlone = before.isEmpty && !then.isEmpty
      let ran = isOfSomeAlone ? then : before
      return
        (ran.isEmpty
        ? "it names no \(name)"
        : "it ran with \(ran.joined(separator: " and "))\(isOfSomeAlone ? " alone" : "")")
        + ", and "
        + (now.isEmpty
          ? "\(name) is not found here"
          : "\(now.joined(separator: " and ")) \(now.count == 1 ? "runs" : "run") here"
            + (isOfSomeAlone ? " too" : ""))
    }
  }

  /// What the line of a step says that is skipped by a pass with `tools`, where one of its own is not found here.
  func saidOfThoseNotFound(goingBy tools: Set<String>) -> String {
    notFound.sorted().map {
      "; \($0) is not found here, so it goes by the pass of \(of($0, in: tools).joined(separator: " and "))"
    }.joined()
  }

  private func of(_ name: String, in tools: Set<String>) -> [String] {
    tools.filter { nameOfATool($0) == name }.sorted()
  }
}

/// Of a tool as a record holds it, `ToolOfAStep.named`: its first two words, as a version may be of several.
private func nameOfATool(_ tool: String) -> String {
  tool.split(separator: " ").prefix(2).joined(separator: " ")
}

private func withNoVersion(_ name: String) -> String { "\(name) unknown" }

/// Whether a record holds the tool with no version.
func isOfNoVersion(_ tool: String) -> Bool { tool == withNoVersion(nameOfATool(tool)) }

/// The versions of the tools that the steps of one run are of, each asked once, when the first step of it is looked at.
package final class VersionsOfTools: ~Sendable {
  private enum Answer {
    case version(String)
    case notFound
    case unknown(why: String)
  }

  private let root: String
  private var asked: [ToolOfAStep.Question: Answer] = [:]

  package init(root: String) { self.root = root }

  package func here(_ tools: Set<ToolOfAStep>) throws -> ToolsHere {
    var here = ToolsHere()
    for tool in tools {
      let name = tool.named
      switch try answer(to: tool.question) {
      case .version(let version): here.known.insert("\(name) \(version)")
      case .notFound: here.notFound.insert(name)
      case .unknown(let why): here.unknown[name] = why
      }
    }
    return here
  }

  private func answer(to question: ToolOfAStep.Question) throws -> Answer {
    if let known = asked[question] { return known }
    let answer = try ask(question)
    asked[question] = answer
    return answer
  }

  private func ask(_ tool: ToolOfAStep.Question) throws -> Answer {
    // what they stand for is made as the step runs, which is after its passes are looked at
    for placeholder in ["{folder}", "{udid}"]
    where (tool.words + tool.environment.values).contains(where: { $0.contains(placeholder) }) {
      return .unknown(
        why:
          "the step gives it \(placeholder) by a variable, which stands for nothing before the step runs"
      )
    }
    let program = tool.words[0]
    if program.hasPrefix("/"), !FileManager.default.isExecutableFile(atPath: program) {
      return .notFound
    }
    let words = named(tool.words)
    do {
      let (end, text) = try attempt(
        tool.words, in: tool.folder.map { "\(root)/\($0)" } ?? root,
        environment: .ofThisProcess(adding: tool.environment),
        stoppingAfter: secondsForAVersion)
      let printed = text.asOneLog
      if end == .exited(0), let version = ToolOfAStep.version(of: tool.name, in: printed) {
        return .version(version)
      }
      return .unknown(
        why: inOneLine(
          (end == .exited(0)
            ? "\(words) ended well and named no version" : "\(words) ended with \(end)")
            + (printed.isEmpty ? ", and printed nothing" : ", and printed: \(printed)")))
    } catch {
      try refuseIfInterrupted()
      if (error as? Refused)?.notOnThePath?.program == program { return .notFound }
      return .unknown(why: inOneLine("\(error)"))
    }
  }
}

/// What a program said of its version, or why it said nothing, as part of a line of the gate's.
private func inOneLine(_ text: String) -> String {
  cutWithoutKeys(onOneLineWithoutKeys(text), to: .firstCharacters(500)).text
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
