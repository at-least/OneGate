import Foundation
import Yams

/// OneGate's own rules on the schemes whose tests an `"xcodebuild-test"` runs, by the name a finding gives in its brackets.
enum SchemeRule: String, CaseIterable {
  /// The tests of a target that run one after another, as nobody said why, hide the faults that show side by side alone: a
  /// value two of them share, an order they lean on, a race of the app's own.
  case testsRunTogether = "tests-run-together"

  /// A rule is refused but where it is said here to be coming.
  var stage: StageOfARule {
    switch self {
    case .testsRunTogether: .coming
    }
  }

  static func of(_ stage: StageOfARule) -> [Self] { allCases.filter { $0.stage == stage } }
}

/// How Xcode runs a target's tests, as the file that names the target for a scheme says it. Seen with xcodegen 2.46 and
/// Xcode 27.2, and held by the tests of this file's rule on macOS: with the word left out Swift Testing's run together in
/// one process, by an .xcscheme and an .xctestplan, and xcodegen writes NO for a project.yml that leaves it out.
private enum HowTestsRun {
  /// The file has no word of it, or one that its reader takes for none, which is then given.
  case notSaid(readAsNone: String?)
  case oneAfterAnother
  case inWorkerProcesses
}

/// A test target that a scheme or a test plan names.
private struct TargetOfTests {
  let name: String
  /// The name alone, as the entry of a project.yml's list is written that has no place for a word more.
  var writtenAsAName: String?
  /// Whether it is of the project itself, and not of a package's or another project's.
  var isOfTheProject = true
  let line: Int
  let runs: HowTestsRun
  /// Whether a comment beside the word gives a reason.
  var hasAReason = false
}

private struct SchemeOfTests {
  /// The file it is written in.
  let file: String
  var targets: [TargetOfTests] = []
  /// The test plan a run with no `-testPlan` takes, by its path from the folder of the project, in whose place Xcode reads
  /// none of the scheme's own targets, nor its environment variables.
  var plan: PlanNamed?
}

private struct PlanNamed {
  let path: String
  /// Of the scheme's file, where it names the plan.
  let line: Int
  let comment: String
}

/// What `rules` find in the schemes that the `"xcodebuild-test"`s of `one-gate.json` name, each as
/// `file:line: what is there [rule]` with its fix on the next line. A scheme is read in the project.yml beside its project,
/// or, where that has none of its name, in an .xcscheme of the project that git holds, as xcodegen writes over that of one
/// it has; and in the test plan that it names, of which it is said where git lists none there. A file that its own reader
/// would refuse is left to that one, the standard's or xcodebuild.
func whatTheSchemeRulesFind(
  _ rules: [SchemeRule], repository: String, frozen: Set<String>
) throws -> [String] {
  if !rules.contains(.testsRunTogether) { return [] }
  let listed = try Repository(holding: repository).files()
  guard let description = try descriptionRead(repository: repository, files: listed) else {
    return []
  }
  let files = Set(
    try filesWrittenByHand(
      endingIn: ["project.yml", ".xcscheme", ".xctestplan"], repository: repository, frozen: frozen)
  )
  func text(_ file: String) throws -> String? {
    files.contains(file) ? try textInUTF8(ofFile: "\(repository)/\(file)") : nil
  }
  func said(_ what: String, _ fix: String, at file: String, _ line: Int) -> String {
    "\(file):\(line): \(what) [\(SchemeRule.testsRunTogether.rawValue)]\n  fix: \(fix)"
  }
  // each once, by its place and the name of the target or the path of the plan it is of
  var found: [(file: String, line: Int, of: String, said: String)] = []
  for (project, name) in schemesTested(by: description) {
    let folder = folderHolding(project)
    let specs = inPackage(folder.isEmpty ? "." : folder, "project.yml")
    let spec = try text(specs).flatMap { XcodeSpec($0, of: specs) }
    let written = "\(project)/xcshareddata/xcschemes/\(name).xcscheme"
    let ofUITests = spec?.targetsOfUITests ?? []
    if let scheme = try spec?.scheme(name)
      ?? text(written).map({ schemeWritten(as: $0, in: written) })
    {
      let place = Place(scheme: name, project: project, targets: scheme.targets)
      var targets = scheme.targets
      var file = scheme.file
      if let plan = scheme.plan {
        let path = fromTheRoot(plan.path, in: folder)
        guard let path, listed.contains(path) else {
          let (what, fix) = place.finding(ofNoPlanAt: path, named: plan.path, from: folder)
          if !found.contains(where: { $0 == (file, plan.line, plan.path, $0.said) }) {
            found.append((file, plan.line, plan.path, said(what, fix, at: file, plan.line)))
          }
          continue
        }
        file = path
        targets =
          try text(file).map { targetsOfAPlan($0, explainedBy: plan.comment) } ?? []
      }
      for target in targets where !ofUITests.contains(target.name) {
        guard let (what, fix) = place.finding(of: target, in: file, namedBy: scheme.file),
          !found.contains(where: { $0 == (file, target.line, target.name, $0.said) })
        else { continue }
        found.append((file, target.line, target.name, said(what, fix, at: file, target.line)))
      }
    }
  }
  return found.sorted { ($0.file, $0.line) < ($1.file, $1.line) }.map(\.said)
}

/// `one-gate test`'s look by the rules it refuses by.
func refuseWhatTheSchemeRulesFind(repository: String, frozen: Set<String>) throws {
  let found = try whatTheSchemeRulesFind(
    SchemeRule.of(.refused), repository: repository, frozen: frozen)
  if !found.isEmpty {
    throw Refused(
      "\(found.joined(separator: "\n"))\nOneGate's rules on the schemes whose tests a step runs report the above"
    )
  }
}

/// Each project and scheme that a step or a check tests, once, in the order written.
private func schemesTested(by description: Description) -> [(project: String, scheme: String)] {
  description.parts.flatMap { $0.checks + $0.steps }.reduce(into: []) { schemes, entry in
    guard case .xcodebuildTest(let tests) = entry.kind,
      !schemes.contains(where: { $0 == (tests.project, tests.scheme) })
    else { return }
    schemes.append((tests.project, tests.scheme))
  }
}

/// What a finding says of a scheme beside the target's own line.
private struct Place {
  let scheme: String
  let project: String
  let targets: [TargetOfTests]

  /// Nil where the tests run together, or the reason why they do not is given, or they run in worker processes, which only
  /// somebody who wrote it has them do.
  func finding(of target: TargetOfTests, in file: String, namedBy named: String) -> (
    what: String, fix: String
  )? {
    let isASpec = file.hasSuffix("project.yml")
    switch target.runs {
    case .inWorkerProcesses: return nil
    case .oneAfterAnother where target.hasAReason: return nil
    case .notSaid where !isASpec: return nil
    case .notSaid(let word):
      return (
        "the scheme \(scheme) \(word.map { "gives parallelizable of \(target.name) as \($0), which xcodegen reads as no word of it" } ?? "says nothing of parallelizable for its test target \(target.name)"), "
          + "so xcodegen writes NO and Xcode runs these tests one after another, by which a fault that shows only as they run "
          + "side by side is never met",
        "\(byAPlan) Or, \(keptInARow) \(inYAML(target)) \(notInWorkers)"
      )
    case .oneAfterAnother:
      let what =
        "the \(isASpec || file.hasSuffix(".xcscheme") ? "scheme \(scheme)" : "test plan") has the tests of \(target.name) run "
        + "one after another and gives no reason, by which a fault that shows only as they run side by side is never met"
      if isASpec { return (what, "\(byAPlan) Or, \(keptInARow) \(inYAML(target)) \(notInWorkers)") }
      if file.hasSuffix(".xcscheme") {
        return (
          what,
          "delete parallelizable = \"NO\", by which the tests run together in one process. \(firstRuns) Or, \(keptInARow) "
            + "the reason in a comment above the TestableReference: <!-- they share <what> --> \(notInWorkers)"
        )
      }
      return (
        what,
        "delete \"parallelizable\" there, by which the tests run together in one process. \(firstRuns) Or, \(keptInARow) the "
          + "reason, with the target's name, in a comment beside the plan's path in \(named), as the plan's JSON holds none: "
          + "\(named.hasSuffix(".xcscheme") ? "<!-- \(target.name) shares <what> -->" : "# \(target.name) shares <what>") \(notInWorkers)"
      )
    }
  }

  /// `path` is the plan's from the root, nil where it is outside the repository, and `folder` the project's.
  func finding(ofNoPlanAt path: String?, named: String, from folder: String) -> (
    what: String, fix: String
  ) {
    let why = path.map { "and git lists no \($0)" } ?? "which is outside the repository"
    return (
      "the scheme \(scheme) names the test plan \(named), \(why), so whether its tests run together is not known",
      "write the plan's path from \(folder.isEmpty ? "the repository's root" : "the folder \(folder)") on"
        + (path == nil ? "" : ", or, where git ignores the plan, have git hold it")
    )
  }

  private var firstRuns: String {
    "Its first runs may fail for tests that lean on their order: each of those is a fault that was there, to be mended, and "
      + "no reason to put the tests back in a row."
  }

  private var keptInARow: String {
    "where the tests share what the process or the machine has one of, as a Keychain service or a server, write"
  }

  /// The reason has a line of its own, as a comment inside an entry on one line would hide the entry's end.
  private func inYAML(_ target: TargetOfTests) -> String {
    let entry =
      target.writtenAsAName.map {
        "{ name: \($0), parallelizable: false } in place of \($0)"
      } ?? "parallelizable: false in its entry"
    return "\(entry), and the reason on a line of its own above the entry: # they share <what>."
  }

  private var notInWorkers: String {
    "Not parallelizable: true: xcodegen can write YES or NO alone, and YES runs the tests in worker processes, of which "
      + "xcodebuild prints how each test ended and none of its words."
  }

  private var byAPlan: String {
    let container = (project as NSString).lastPathComponent
    let named = targets.filter(\.isOfTheProject).map(\.name)
      .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
    let list = named.map {
      "{ \"target\": { \"containerPath\": \(quotedInJSON("container:\(container)")), \"name\": \(quotedInJSON($0)) } }"
    }.joined(separator: ", ")
    return
      "give the scheme a test plan in place of its test targets, by which the tests run together in one process: "
      + "testPlans: [{ path: \(scheme).xctestplan, defaultPlan: true }], and beside the project.yml the file "
      + "\(scheme).xctestplan: { \"configurations\": [{ \"id\": \"5F0C1A52-7C4E-4E0B-9C5D-6B1B7D1E2A30\", \"name\": \"All\", "
      + "\"options\": {} }], \"defaultOptions\": {}, \"testTargets\": [\(list)], \"version\": 1 }, which the step's \"\(DescriptionKey.reads.rawValue)\" name too. "
      + (targets.allSatisfy(\.isOfTheProject)
        ? ""
        : "A test target of a package or of another project goes into it by that one's containerPath, as Xcode writes it. ")
      + "What else the scheme gives its tests, as environment variables or tests that are skipped, Xcode does not read beside "
      + "a plan, so it goes into the plan. \(firstRuns)"
  }
}

// MARK: project.yml

/// A project.yml as xcodegen reads it for its schemes: a target's or a scheme's templates are laid beneath it, and lists
/// are joined.
private struct XcodeSpec {
  private let file: String
  private let root: Node
  /// Broken where YAML breaks one, by which its marks count: at a CRLF too, which is one Character.
  private let lines: [Substring]

  /// Nil for one that does not parse, or holds nothing.
  init?(_ text: String, of file: String) {
    guard let root = try? parsedYAML(text, by: xcodegenResolver) else { return nil }
    self.file = file
    self.root = root
    lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
  }

  func scheme(_ name: String) -> SchemeOfTests? {
    for (written, layers) in named("schemes", templates: "schemeTemplates") where written == name {
      return scheme(
        targets: values(["test", "targets"], in: layers),
        plans: values(["test", "testPlans"], in: layers))
    }
    for (target, layers) in targets {
      let own = values(["scheme"], in: layers)
      if own.isEmpty { continue }
      let variants = values(["configVariants"], in: own).flatMap(elements).compactMap(yamlString)
      let names = namesBuilt(of: target, layers).flatMap { built in
        variants.isEmpty ? [built] : variants.map { "\(built) \($0)" }
      }
      if names.contains(name) {
        return scheme(
          targets: values(["testTargets"], in: own), plans: values(["testPlans"], in: own))
      }
    }
    return nil
  }

  /// The targets of UI tests, which share the screen, by the names that a scheme gives them. xcodegen takes the type in
  /// full too.
  var targetsOfUITests: Set<String> {
    let types = ["bundle.ui-testing", "com.apple.product-type.bundle.ui-testing"]
    return Set(
      targets.filter { types.contains(yamlString(values(["type"], in: $0.layers).first) ?? "") }
        .flatMap { namesBuilt(of: $0.name, $0.layers) + [$0.name] })
  }

  private var targets: [(name: String, layers: [Node])] {
    named("targets", templates: "targetTemplates") + named("aggregateTargets", templates: nil)
  }

  /// One written for several platforms is a target for each.
  private func namesBuilt(of target: String, _ layers: [Node]) -> [String] {
    guard let platform = values(["platform"], in: layers).first, case .sequence = platform else {
      return [target]
    }
    let prefix = yamlString(values(["platformPrefix"], in: layers).first) ?? ""
    let suffix = yamlString(values(["platformSuffix"], in: layers).first)
    return elements(platform).compactMap(yamlString).map {
      "\(prefix)\(target)\(suffix ?? "_\($0)")"
    }
  }

  /// Each thing named under `key` with what it says, itself first and then its templates, a stronger one before a weaker.
  private func named(_ key: String, templates: String?) -> [(name: String, layers: [Node])] {
    let held = templates.flatMap { yamlValue(of: $0, in: root) }
    func add(templatesOf node: Node, to layers: inout [Node], _ names: inout Set<String>) {
      for name in elements(yamlValue(of: "templates", in: node)).compactMap(yamlString).reversed()
      where names.insert(name).inserted {
        guard let template = yamlValue(of: name, in: held) else { continue }
        layers.append(template)
        add(templatesOf: template, to: &layers, &names)
      }
    }
    guard case .mapping(let mapping)? = yamlValue(of: key, in: root) else { return [] }
    return entries(of: mapping).map { entry in
      var layers = [entry.value]
      var names: Set<String> = []
      add(templatesOf: entry.value, to: &layers, &names)
      return (entry.name, layers)
    }
  }

  /// What stands at the keys `path` in each of `layers`, the strongest first; one marked `:REPLACE` hides the weaker ones.
  private func values(_ path: [String], in layers: [Node]) -> [Node] {
    guard let key = path.first else { return layers }
    var found: [Node] = []
    for case .mapping(let mapping) in layers {
      guard let entry = entries(of: mapping).first(where: { xcodegenName($0) == key }) else {
        continue
      }
      found.append(entry.value)
      if entry.name != key { break }
    }
    return values(Array(path.dropFirst()), in: found)
  }

  private func scheme(targets: [Node], plans: [Node]) -> SchemeOfTests {
    var scheme = SchemeOfTests(file: file)
    scheme.targets = targets.reversed().flatMap(elements).compactMap(target)
    let plans = plans.reversed().flatMap(elements)
    let taken =
      plans.first { yamlValue(of: "defaultPlan", in: $0).flatMap(yamlBool) == true } ?? plans.first
    if let taken, case .mapping(let mapping) = taken,
      let path = entries(of: mapping).first(where: { $0.name == "path" }),
      let written = yamlString(path.value)
    {
      scheme.plan = PlanNamed(
        path: written, line: path.key.mark?.line ?? 0,
        comment: comment(beside: path.key, of: taken))
    }
    return scheme
  }

  /// Nil for one that xcodegen passes over, as it names no target, and for one that is skipped.
  private func target(_ node: Node) -> TargetOfTests? {
    if let name = yamlString(node) {
      return TargetOfTests(
        name: name.split(separator: "/").last.map(String.init) ?? name, writtenAsAName: name,
        isOfTheProject: !name.contains("/"), line: node.mark?.line ?? 0,
        runs: .notSaid(readAsNone: nil))
    }
    guard case .mapping(let mapping) = node else { return nil }
    let entries = entries(of: mapping)
    func value(_ key: String) -> Node? { entries.first { $0.name == key }?.value }
    if value("skipped").flatMap(yamlBool) == true { return nil }
    let kinds = ["name", "local", "project", "package"]
    guard
      let name = kinds.compactMap({ yamlString(value($0)) }).first
        ?? kinds.compactMap({ yamlString(yamlValue(of: $0, in: value("target"))) }).first
    else { return nil }
    let said = entries.first { $0.name == "parallelizable" }
    let runs: HowTestsRun =
      switch said.map({ yamlBool($0.value) }) {
      case true??: .inWorkerProcesses
      case false??: .oneAfterAnother
      case nil?: .notSaid(readAsNone: said.map { asWritten($0.value) })
      case nil: .notSaid(readAsNone: nil)
      }
    return TargetOfTests(
      name: name.split(separator: "/").last.map(String.init) ?? name,
      isOfTheProject: !name.contains("/"), line: said?.line ?? node.mark?.line ?? 0, runs: runs,
      hasAReason: said.map { isAReason(comment(beside: $0.key, of: node)) } ?? false)
  }

  /// What the comments say that stand behind the key on its line, on the line above it and above the entry of the list it
  /// is in.
  private func comment(beside key: Node, of entry: Node) -> String {
    guard let mark = key.mark else { return "" }
    return [
      commentAtTheEnd(of: lines[mark.line - 1].unicodeScalars.dropFirst(mark.column - 1)),
      commentAbove(mark.line), commentAbove(entry.mark?.line ?? mark.line),
    ].joined(separator: "\n")
  }

  private func commentAbove(_ line: Int) -> String {
    guard line > 1 else { return "" }
    let above = lines[line - 2].drop { $0 == " " }.unicodeScalars
    return above.first == "#" ? commentAtTheEnd(of: above) : ""
  }
}

private func elements(_ node: Node?) -> [Node] {
  guard case .sequence(let sequence)? = node else { return [] }
  return Array(sequence)
}

/// The boolean xcodegen reads there: YAML 1.1's words for one (`no`, `Off`), written plain.
private func yamlBool(_ node: Node) -> Bool? {
  guard case .scalar(let scalar) = node, hasTag(node, .bool) else { return nil }
  return Bool.construct(from: scalar)
}

private func asWritten(_ node: Node) -> String {
  let written = yamlWritten(node)
  if written.isEmpty { return "nothing" }
  return hasTag(node, .str) ? "the text \"\(written)\"" : written
}

/// Whether a comment is of some words.
private func isAReason(_ comment: some StringProtocol) -> Bool {
  comment.contains(where: \.isLetter)
}

/// The comment that a line of YAML ends in from there on: behind a `#` with a space before it, in no quotes. By scalars,
/// as a mark with a combining one after it is another Character.
private func commentAtTheEnd(of rest: some Sequence<Unicode.Scalar>) -> String {
  var quote: Unicode.Scalar?
  var before: Unicode.Scalar = " "
  var comment: String?
  for scalar in rest {
    if comment != nil {
      comment?.unicodeScalars.append(scalar)
    } else if let open = quote {
      if scalar == open { quote = nil }
    } else if scalar == "#", before == " " || before == "\t" {
      comment = ""
    } else if scalar == "\"" || scalar == "'", !before.properties.isAlphabetic {
      quote = scalar
    }
    before = scalar
  }
  return comment ?? ""
}

// MARK: .xcscheme and .xctestplan

/// Read by its marks, as Xcode and xcodegen write one.
private func schemeWritten(as text: String, in file: String) -> SchemeOfTests {
  var scheme = SchemeOfTests(file: file)
  var above = ""
  var testable: (line: Int, attributes: Substring, hasAReason: Bool)?
  func attribute(_ name: String, in attributes: Substring) -> String? {
    attributes.matches(of: /([A-Za-z]+)\s*=\s*"([^"]*)"/).first { $0.output.1 == name }
      .map { String($0.output.2) }
  }
  let marks =
    /(?s)<!--(?<comment>.*?)-->|<TestableReference\b(?<testable>[^>]*)>|<TestPlanReference\b(?<plan>[^>]*)>|BlueprintName\s*=\s*"(?<name>[^"]*)"|<(?<end>\/)(?:TestableReference|TestPlanReference)>|<(?!\/?BuildableReference\b)\/?[A-Za-z][^>]*>/
  func line(of mark: Range<String.Index>) -> Int {
    text[..<mark.lowerBound].utf8.count { $0 == UInt8(ascii: "\n") } + 1
  }
  var plans: [(named: PlanNamed, isDefault: Bool)] = []
  for mark in text.matches(of: marks) {
    if let comment = mark.comment {
      above += comment
    } else if let attributes = mark.testable {
      testable = (line(of: mark.range), attributes, isAReason(above))
    } else if let attributes = mark.plan {
      let path = attribute("reference", in: attributes) ?? ""
      plans.append(
        (
          PlanNamed(
            path: path.hasPrefix("container:") ? String(path.dropFirst("container:".count)) : path,
            line: line(of: mark.range), comment: above),
          attribute("default", in: attributes) == "YES"
        ))
      // one that closes itself has no end after it, by which its comment is of it alone
      if attributes.hasSuffix("/") { above = "" }
    } else if let name = mark.name {
      guard let (line, attributes, reason) = testable,
        attribute("skipped", in: attributes) != "YES"
      else { continue }
      let said = attribute("parallelizable", in: attributes)
      scheme.targets.append(
        TargetOfTests(
          name: String(name), line: line,
          runs: said == nil
            ? .notSaid(readAsNone: nil) : said == "YES" ? .inWorkerProcesses : .oneAfterAnother,
          hasAReason: reason || isAReason(above)))
    } else if mark.end != nil || testable == nil {
      // a comment is of the element that follows it, and of none after that
      (testable, above) = (nil, "")
    }
  }
  scheme.plan = (plans.first(where: \.isDefault) ?? plans.first)?.named
  return scheme
}

/// The test targets of a test plan that run, none of one that is no JSON. Its reader takes no comment, so the reason stands
/// where the plan is named, with the name of the target it is of: one that is added later has none by it.
private func targetsOfAPlan(_ text: String, explainedBy comment: String) -> [TargetOfTests] {
  func member(_ key: String, of value: JSONWithLines?) -> (line: Int, value: JSONWithLines)? {
    guard case .object(let members)? = value?.value else { return nil }
    return members.first { $0.key == key }.map { ($0.line, $0.value) }
  }
  let plan = try? jsonWithLines(Data(text.utf8))
  guard case .array(let targets)? = member("testTargets", of: plan)?.value.value else { return [] }
  return targets.compactMap { target in
    guard
      case .string(let name)? = member("name", of: member("target", of: target)?.value)?.value.value
    else { return nil }
    if case .bool(false)? = member("enabled", of: target)?.value.value { return nil }
    let said = member("parallelizable", of: target)
    let runs: HowTestsRun =
      switch said?.value.value {
      case .bool(true)?: .inWorkerProcesses
      case .bool(false)?: .oneAfterAnother
      default: .notSaid(readAsNone: nil)
      }
    return TargetOfTests(
      name: name, line: said?.line ?? target.line, runs: runs,
      hasAReason: explains(comment, name))
  }
}

/// Whether a comment names the target, and says more than its name.
private func explains(_ comment: String, _ name: String) -> Bool {
  // a hyphen is of a name (Kite-iOS), and a dash with a space beside it of none
  func isOfAWord(_ character: Character) -> Bool {
    character.isLetter || character.isNumber || character == "_" || character == "-"
  }
  let named = comment.ranges(of: name).filter {
    comment[..<$0.lowerBound].last.map(isOfAWord) != true
      && comment[$0.upperBound...].first.map(isOfAWord) != true
  }
  if named.isEmpty { return false }
  let ends = [comment.startIndex] + named.map(\.upperBound)
  return zip(ends, named.map(\.lowerBound) + [comment.endIndex]).contains {
    isAReason(comment[$0..<$1])
  }
}
