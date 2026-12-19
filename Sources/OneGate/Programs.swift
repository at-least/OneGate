import Foundation
// again, so that a gate that imports OneGate alone has its names: a package's gate goes with the library product
@_exported public import ProcessRunner

/// Why OneGate starts no such words, or nil.
func startRefusal(_ words: [String], environment: [String: String]) -> String? {
  gradleRefusal(words) ?? xcodebuildRefusal(words, environment: environment)
    ?? javaRefusal(words, environment: environment) ?? simulatorRefusal(words)
}

/// Starts a program of a gate's by `start`: refuses before what would run by the project's own settings, and writes the
/// files of the standard its words name. `isOwn` is of OneGate's own programs, which may be what it refuses of another:
/// its simctl. `start` is given the variables to leave out: this gate's place, which a gate among its programs would
/// write over.
private func started(
  _ words: [String], environment: [String: String] = [:], isOwn: Bool = false,
  by start: (_ without: [String]) throws -> ProcessRunner.Running
) throws -> ProcessRunner.Running {
  if !isOwn, let why = startRefusal(words, environment: environment) { throw Refused(why) }
  try writeStandardFiles(namedIn: words)
  reportSignalsByTheGate()
  do {
    return try start([placeVariable])
  } catch let refused as Refused {
    throw refusedInTheContainer(refused, beginning: "cannot start \(named(words)): ") ?? refused
  }
}

/// A refusal of a program no folder of the PATH holds, with what to install where the gate is in its container, else nil.
private func refusedInTheContainer(_ refused: Refused, beginning: String = "") -> Refused? {
  guard isInTheContainer, let missing = refused.notOnThePath else { return nil }
  return Refused(
    "\(beginning)no folder of the PATH holds \(missing.program) (\(missing.path)): every step of gate test --all runs in "
      + "a container, which has what \(containerFile) puts there: \(debianPackageToAdd(for: missing.program))"
  )
}

public enum Waited: ~Copyable, Sendable {
  case ended(End)
  case running(Running)
}

/// `ProcessRunner`'s, for a program `started` lets start.
public struct Running: ~Copyable, Sendable {
  private let program: ProcessRunner.Running

  private init(_ program: consuming ProcessRunner.Running) { self.program = program }

  public init(
    _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
    input: String = "/dev/null", output: String? = nil, errors: String? = nil
  ) throws {
    program = try started(words, environment: environment) {
      try ProcessRunner.Running(
        words, in: folder, environment: environment, without: $0, input: input, output: output,
        errors: errors)
    }
  }

  /// For a program that is a gate itself, which needs longer than its own programs to end: both its outputs go to
  /// `output`, and once asked to end it has `grace` seconds.
  package init(
    _ words: [String], in folder: String, environment: [String: String], output: String,
    endingWithin grace: Int
  ) throws {
    program = try started(words, environment: environment, isOwn: true) {
      try ProcessRunner.Running(
        words, in: folder, environment: environment, without: $0, output: output, errors: output,
        endingWithin: grace)
    }
  }

  /// Starts what `startRefusal` would refuse of a gate too: OneGate's own simctl, and the gate itself under strace.
  init(
    starting words: [String], in folder: String? = nil, output: String? = nil,
    errors: String? = nil,
    endingWithin grace: Int = ProcessRunner.Running.secondsToEnd
  ) throws {
    program = try started(words, isOwn: true) {
      try ProcessRunner.Running(
        words, in: folder, without: $0, output: output, errors: errors, endingWithin: grace)
    }
  }

  public consuming func wait(stoppingAfter seconds: Int = programBound) throws -> End {
    try program.wait(stoppingAfter: seconds)
  }

  public consuming func wait(upTo seconds: Double) throws -> Waited {
    switch try program.wait(upTo: seconds) {
    case .ended(let end): .ended(end)
    case .running(let still): .running(Running(still))
    }
  }

  consuming func killAlone() { program.killAlone() }
}

/// The Debian package that holds a program whose package has another name, as trixie names them: OneGate's own
/// (node for basedpyright, java for detekt) and ps (`theDebianPackagesARefusalNamesHoldTheirPrograms` installs each
/// and finds the program).
let debianPackages = ["java": "default-jre-headless", "node": "nodejs", "ps": "procps"]

/// What Gate/Dockerfile is told to add for a program its container lacks: the package by its own name where it is
/// known, else how to find it, as a package of another name than its program's is not guessed.
func debianPackageToAdd(for program: String) -> String {
  if let package = debianPackages[program] {
    return "add the Debian package \(package), which holds \(program), to its apt-get install"
  }
  return
    "add the Debian package that holds \(program) to its apt-get install (where its name is another, apt-file "
    + "search --regexp 'bin/\(program)$' names it)"
}

/// The file a program of that name is started from. In the full run's container the refusal says what to install there.
public func programOnPath(_ program: String, path: String? = nil) throws -> String {
  do {
    return try ProcessRunner.programOnPath(program, path: path)
  } catch let refused as Refused {
    throw refusedInTheContainer(refused) ?? refused
  }
}

func named(_ words: [String]) -> String { ProcessRunner.Running.firstWords(of: words) }

/// A program's end to the caller that may give it a longer bound: in a package's gate by the argument, named here; a
/// described step names its key itself.
private func said(of end: End) -> String {
  if case .stopped = end, !TheGate.fromTheDescription {
    "\(end) (stoppingAfter:)"
  } else {
    "\(end)"
  }
}

public func run(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
  stoppingAfter seconds: Int = programBound
) throws {
  let end = try Running(words, in: folder, environment: environment).wait(stoppingAfter: seconds)
  guard end == .exited(0) else {
    throw Refused("\(named(words)) ended with \(said(of: end))", end: end)
  }
}

/// What the program printed, its errors apart: refused, they come before how it ended (its output when it wrote no
/// error); passed, they are dropped.
public func answer(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
  stoppingAfter seconds: Int = programBound
) throws -> String {
  try inFolder { scratch in
    let output = "\(scratch)/output"
    let errors = "\(scratch)/errors"
    let end = try Running(
      words, in: folder, environment: environment, output: output, errors: errors
    ).wait(stoppingAfter: seconds)
    guard end == .exited(0) else {
      // a program that writes its errors to its output is read there
      let errorsText = try trimmedText(ofFile: errors)
      let lines = why(errorsText.isEmpty ? try trimmedText(ofFile: output) : errorsText)
      let said = "\(named(words)) ended with \(OneGate.said(of: end))"
      throw Refused(lines.isEmpty ? said : "\(lines)\n\(said)", end: end)
    }
    return try trimmedText(ofFile: output)
  }
}

public func attempt(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
  stoppingAfter seconds: Int = programBound
) throws -> (end: End, text: String) {
  try inFolder { scratch in
    let output = "\(scratch)/output"
    let end = try Running(
      words, in: folder, environment: environment, output: output, errors: output
    ).wait(stoppingAfter: seconds)
    let text = try trimmedText(ofFile: output)
    // an XCTest's alone has no reader of its own, as Swift Testing's counts have
    RunTimer.current?.tests(in: text)
    return (end, text)
  }
}

@discardableResult
public func passing(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
  stoppingAfter seconds: Int = programBound, marks: [String] = failureMarks, fix: String,
  passed: (String) -> Bool = { _ in true }
) throws -> String {
  let (end, output) = try attempt(
    words, in: folder, environment: environment, stoppingAfter: seconds)
  guard end == .exited(0), passed(output) else {
    let said = end == .exited(0) ? fix : "\(named(words)) ended with \(end): \(fix)"
    throw Refused(
      failure(output, why: why(output, marks: marks), said: said),
      end: end == .exited(0) ? nil : end)
  }
  return output
}

/// What a line that says why a build or a test run failed holds, Swift's and Go's.
public let failureMarks = [
  "✘", "↳", "error:", "Test run with", "--- FAIL", "FAIL\t", "panic:",
]

/// Whether a line holds a mark and tells no failure: Swift Testing's of its version and the platform, and an app's in
/// the system's log, `2026-12-16 02:11:05.123 App[812:9931] …`, where an error is often a service the simulator lacks.
private func isOfNoFailure(_ line: Substring) -> Bool {
  line.hasPrefix("↳ Testing Library Version: ") || line.hasPrefix("↳ Target Platform: ")
    || line.prefixMatch(of: /\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+\S* \S+\[\d+:\w+\]\s/) != nil
}

/// How many lines of an issue's description past its own line are kept with it: the first, as a program's own words
/// come first, and the whole output stays in the file `kept` names.
public let issueLinesKept = 100

/// The lines Swift Testing starts with a mark of its own, which end the description of the issue before them.
private let swiftTestingMarks: [Character] = ["✘", "◇", "↳", "✔", "⚠", "􀢄", "􀟈", "􀄵", "􀁡"]

/// The lines after each Swift Testing issue shown, up to its next line or `issueLinesKept` of them: a caught error's
/// description runs on past a newline, as a program's own words do in it.
private func descriptions(of issues: [Int], in lines: [Substring]) -> [Int] {
  issues.filter { lines[$0].contains("✘ Test ") && lines[$0].contains(" recorded an issue") }
    .flatMap { issue in
      lines.indices[(issue + 1)...].prefix { at in
        !swiftTestingMarks.contains(lines[at].drop { $0 == " " }.first ?? " ")
      }.prefix(issueLinesKept)
    }
}

/// The lines that hold a mark, the first 60 and the last 20 of them, each issue's description after it, and the last
/// lines whatever they hold, as a cause no mark names is printed last: 10 beside marked ones, 30 when none is marked.
/// What is left out is said first.
public func why(_ output: String, marks: [String] = failureMarks) -> String {
  let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
  let marked = lines.indices.filter { at in
    marks.contains { lines[at].contains($0) } && !isOfNoFailure(lines[at])
  }
  let issues = Array(Set(marked.prefix(60) + marked.suffix(20))).sorted()
  let shown = Set(
    issues + descriptions(of: issues, in: lines) + lines.indices.suffix(marked.isEmpty ? 30 : 10))
  let said = shown.sorted().map { String(lines[$0]) }
  if said.count == lines.count { return output }
  let markedLeft = marked.filter { !shown.contains($0) }.count
  let left =
    "(\(lines.count - said.count) of the \(lines.count) lines printed are left out, \(markedLeft) of them marked as a "
    + "failure's)"
  return ([left] + said).joined(separator: "\n")
}

public func inFolder<Result>(_ work: (String) throws -> Result) throws -> Result {
  let folder = newFolder(for: nil)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let result: Result
  do {
    result = try work(folder.path)
  } catch {
    do {
      try removeTemporary(folder.path)
    } catch let removal {
      tellOfTheEnd(left: "the folder \(folder.path), which cannot be removed: \(removal)")
      throw Refused("\(error); and \(folder.path) cannot be removed: \(removal)")
    }
    throw error
  }
  do {
    try removeTemporary(folder.path)
  } catch {
    throw Refused("\(folder.path) cannot be removed: \(error)")
  }
  return result
}

/// Removes `folder`, a folder of the temporary folder, and the lock files SwiftPM leaves in the temporary folder for
/// each build inside it: named by the build folder's path, each slash an underscore, the one that holds
/// workspace-state.json.
func removeTemporary(_ folder: String) throws {
  var builds: [String] = []
  let walk = FileManager.default.enumerator(
    at: URL(fileURLWithPath: folder), includingPropertiesForKeys: [.isDirectoryKey])
  while let next = walk?.nextObject() as? URL {
    guard (try? next.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
      FileManager.default.fileExists(atPath: next.appending(path: "workspace-state.json").path)
    else { continue }
    builds.append(next.path)
    walk?.skipDescendants()
  }
  try FileManager.default.removeItem(atPath: folder)
  let temporary = FileManager.default.temporaryDirectory.path
  for build in builds {
    // macOS's temporary folder is a link, and SwiftPM names a build by both its paths
    let bare = build.hasPrefix("/private/") ? String(build.dropFirst("/private".count)) : build
    for path in Set([bare, "/private\(bare)"]) {
      let mangled = path.replacingOccurrences(of: "/", with: "_")
      for lock in ["\(mangled).lock", "\(mangled)_workspace-state.json.lock"] {
        try? FileManager.default.removeItem(atPath: "\(temporary)/\(lock)")
      }
    }
  }
}

func newFolder(for part: String?) -> URL {
  let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).lastPathComponent
  let name = ["gate", here, "\(getpid())", part, UUID().uuidString].compactMap { $0 }
  return FileManager.default.temporaryDirectory.appending(path: name.joined(separator: "-"))
}

/// A program's output need be no UTF-8.
func trimmedText(ofFile path: String) throws -> String {
  var text = Substring(
    decoding: try Data(contentsOf: URL(fileURLWithPath: path)), as: UTF8.self)
  while text.last?.isNewline == true {
    text.removeLast()
  }
  return String(text)
}
