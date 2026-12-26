import Foundation

// Each name of the library's that a target importing OneGate uses, and none of those that both declare (run, attempt,
// answer, Running, Waited, programOnPath): of these a call finds this module's alone, which refuse what no gate may
// start, and never the library's, which would start it.
@_exported public import enum ProcessRunner.AtASignal
@_exported public import enum ProcessRunner.End
@_exported public import struct ProcessRunner.EndedProgram
@_exported public import enum ProcessRunner.OutputDestination
@_exported public import enum ProcessRunner.ProgramEnvironment
@_exported public import struct ProcessRunner.Refused
public import struct ProcessRunner.Running
@_exported public import struct ProcessRunner.SignalReport
@_exported public import func ProcessRunner.handleSignals
@_exported public import var ProcessRunner.interruptingSignal
@_exported public import var ProcessRunner.isInterrupted
@_exported public import let ProcessRunner.programBound
// what this file's own stand before, called by the library's name in front of theirs
public import func ProcessRunner.programOnPath
@_exported public import func ProcessRunner.refuseIfInterrupted
@_exported public import func ProcessRunner.setSignalReport

/// What a question to a program answers, and nil where the program refuses it, which is an end of its own with another
/// status than 0. It throws where the program gave no answer: it did not start, ran past its bound or was ended by a
/// signal, the gate's own too. `refused` is told of a refusal first, for a caller to which it is an error.
package func answerWhereItPasses(
  _ words: [String], in folder: String, environment: ProgramEnvironment = .ofThisProcess(),
  refused told: (Refused) throws -> Void = { _ in }
) throws -> String? {
  do {
    return try answer(words, in: folder, environment: environment)
  } catch let refused as Refused {
    try refuseIfInterrupted()
    guard case .exited? = refused.end else { throw refused }
    try told(refused)
    return nil
  }
}

/// Why OneGate starts no such words, or nil.
package func startRefusal(_ words: [String], environment: [String: String]) -> String? {
  gradleRefusal(words) ?? xcodebuildRefusal(words, environment: environment)
    ?? javaRefusal(words, environment: environment) ?? simulatorRefusal(words)
}

extension ProgramEnvironment {
  /// The variables the call itself gives.
  fileprivate var given: [String: String] {
    switch self {
    case .ofThisProcess(let added, _): added
    case .only(let these): these
    }
  }

  fileprivate func adding(_ variables: [String: String]) -> ProgramEnvironment {
    switch self {
    case .ofThisProcess(let added, let leftOut):
      .ofThisProcess(adding: added.merging(variables) { $1 }, leavingOut: leftOut)
    case .only(let these): .only(these.merging(variables) { $1 })
    }
  }

  fileprivate func without(_ names: [String]) -> ProgramEnvironment {
    switch self {
    case .ofThisProcess(let added, let leftOut):
      .ofThisProcess(adding: added, leavingOut: leftOut + names)
    case .only(let these): .only(these.filter { !names.contains($0.key) })
    }
  }
}

/// What a gate is told by the program that started it, of that one run alone: the files it says its place and where it
/// stopped in, which a gate among its programs would write over, that it is a second try, which such a gate is not, and that
/// the checkout is held for it, which it is for no such gate.
let variablesOfOneGate = [
  placeVariable, whereItStoppedVariable, secondTryVariable, holdsTheCheckoutVariable,
]

/// Names the file a gate writes where it stopped in (`WhereAGateStopped`). A gate in a container is given one for the gate
/// outside, and no program of a step has it.
package let whereItStoppedVariable = "ONE_GATE_STOPPED"

/// Tells a gate that it is a second try, in JSON (`SecondTry`). No program of a step has it.
package let secondTryVariable = "ONE_GATE_SECOND_TRY"

/// What a program on macOS is started without, as the system answers with the run's folder by this variable, and with the
/// user's own where it is not there. One that is `given` a TMPDIR, as a step names one, would pass over that. Gradle's
/// daemon outlives the run: Java asks the system once, as the daemon begins, so each later build in it would have the
/// folder of a run that has ended.
private func variablesOfTheRunsFolder(notFor words: [String], given: [String: String]) -> [String] {
  guard given[variableOfTheSystemsFolders] == nil else { return [] }
  return given["TMPDIR"] != nil || startsGradle(words) ? [variableOfTheSystemsFolders] : []
}

/// Starts a program of a gate's by `start`: refuses before what would run by the project's own settings, and writes the
/// files of the standard its words name. `isOwn` is of OneGate's own programs, which may be what it refuses of another:
/// its simctl. `start` is given the variables without `gitVariablesThatChangeItsAnswers`, but for one that `environment`
/// gives, and with `variablesOfEachGit` where it is a git of OneGate's; and without those of `variablesOfOneGate`; with `keepsItsFiles` those that `environment` gives are the program's
/// own, and stay. Without `saysWhatToInstall` the refusal of a program that is not found is the library's in the container
/// too, with its `notOnThePath`.
private func started(
  _ words: [String], environment: ProgramEnvironment = .ofThisProcess(), isOwn: Bool = false,
  keepsItsFiles: Bool = false, saysWhatToInstall: Bool = true,
  by start: (_ environment: ProgramEnvironment) throws -> ProcessRunner.Running
) throws -> ProcessRunner.Running {
  let environment = environment.adding(isAGitOfOneGates(words) ? variablesOfEachGit : [:])
  let given = environment.given
  if !isOwn, let why = startRefusal(words, environment: given) { throw Refused(why) }
  try writeStandardFiles(namedIn: words)
  reportSignalsByTheGate()
  do {
    // one that is both added and left out would be left out
    return try start(
      environment.without(
        variablesOfOneGate.filter { !keepsItsFiles || given[$0] == nil }
          + gitVariablesThatChangeItsAnswers.filter { given[$0] == nil }
          + variablesOfTheRunsFolder(notFor: words, given: given)))
  } catch let refused as Refused where saysWhatToInstall {
    throw refusedInTheContainer(refused, beginning: "cannot start \(named(words)): ") ?? refused
  }
}

/// A refusal of a program no folder of the PATH holds, with what to install where the gate is in its container, else nil.
/// Its `notOnThePath` is nil, as the library lets no caller give one: whether a program is found is asked by
/// `attemptWhereItIsFound`, and never of a refusal that comes from here.
private func refusedInTheContainer(_ refused: Refused, beginning: String = "") -> Refused? {
  guard isInTheContainer, let missing = refused.notOnThePath else { return nil }
  return Refused(
    "\(beginning)no folder of the PATH holds \(missing.program) (\(missing.path)): every step of one-gate test --all runs in "
      + "a container, which has what \(containerFile) puts there: \(debianPackageToAdd(for: missing.program))"
  )
}

package enum Waited: ~Copyable, Sendable {
  case ended(End)
  case running(Running)
}

/// `ProcessRunner`'s, for a program `started` lets start.
package struct Running: ~Copyable, Sendable {
  private let program: ProcessRunner.Running

  static var secondsToEnd: Int { ProcessRunner.Running.secondsToEnd }

  private init(_ program: consuming ProcessRunner.Running) { self.program = program }

  package init(
    _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
    input: String = "/dev/null", output: OutputDestination, errors: OutputDestination,
    endingWithin grace: Int = ProcessRunner.Running.secondsToEnd,
    atASignal: AtASignal = .endsAsWork
  ) throws {
    try self.init(
      words, in: folder, environment: environment, input: input, output: output, errors: errors,
      endingWithin: grace, atASignal: atASignal, saysWhatToInstall: true)
  }

  fileprivate init(
    _ words: [String], in folder: String?, environment: ProgramEnvironment,
    input: String = "/dev/null", output: OutputDestination, errors: OutputDestination,
    endingWithin grace: Int = ProcessRunner.Running.secondsToEnd,
    atASignal: AtASignal = .endsAsWork, saysWhatToInstall: Bool
  ) throws {
    program = try started(
      words, environment: environment, saysWhatToInstall: saysWhatToInstall
    ) {
      try ProcessRunner.Running(
        words, in: folder, environment: $0, input: input, output: output, errors: errors,
        endingWithin: grace, atASignal: atASignal)
    }
  }

  /// For a program that is a gate itself, which needs longer than its own programs to end: once asked to end it has `grace`
  /// seconds. It is given those of `variablesOfOneGate` that `environment` names, which are its own.
  package init(
    gate words: [String], in folder: String, environment: ProgramEnvironment,
    output: OutputDestination, errors: OutputDestination, endingWithin grace: Int
  ) throws {
    program = try started(words, environment: environment, isOwn: true, keepsItsFiles: true) {
      try ProcessRunner.Running(
        words, in: folder, environment: $0, output: output, errors: errors, endingWithin: grace)
    }
  }

  /// Starts what `startRefusal` would refuse of a gate too: OneGate's own simctl, and the gate itself under strace.
  package init(
    starting words: [String], in folder: String? = nil, output: OutputDestination,
    errors: OutputDestination, endingWithin grace: Int = ProcessRunner.Running.secondsToEnd,
    atASignal: AtASignal = .endsAsWork
  ) throws {
    program = try started(words, isOwn: true) {
      try ProcessRunner.Running(
        words, in: folder, environment: $0, output: output, errors: errors, endingWithin: grace,
        atASignal: atASignal)
    }
  }

  package consuming func wait(stoppingAfter seconds: Int = programBound) throws -> End {
    try program.wait(stoppingAfter: seconds)
  }

  /// As `wait(stoppingAfter:)`, for a caller that decides by the end: a program past its bound was ended there also where
  /// the processes cannot be read, and what the library refuses then, that what the program had started may still run, is
  /// `mayStillRun`, for the caller to say.
  package consuming func waitTellingWhatMayStillRun(stoppingAfter seconds: Int) throws -> (
    end: End, mayStillRun: Refused?
  ) {
    do { return (try wait(stoppingAfter: seconds), nil) } catch let refused as Refused {
      guard let end = refused.end, case .stopped = end else { throw refused }
      return (end, refused)
    }
  }

  package consuming func wait(upTo seconds: Double) throws -> Waited {
    switch try program.wait(upTo: seconds) {
    case .ended(let end): .ended(end)
    case .running(let still): .running(Running(still))
    }
  }

  borrowing func processes() throws -> [Int32] { try program.processes() }

  /// Whether it has ended, which leaves its end to the wait. It is told after a signal to this process too, for a caller that
  /// reads what the program prints until then: `howItEnded()` of the library throws from the signal on.
  borrowing func hasEnded() -> Bool {
    var its = unsafe siginfo_t()
    let isAsked =
      unsafe waitid(P_PID, id_t(program.pid), &its, WEXITED | WNOHANG | WNOWAIT) == 0
    // where its end was taken by another way, the wait says so
    return unsafe isAsked ? its.si_signo != 0 : errno == ECHILD
  }

  borrowing func askToEnd() { program.askToEnd() }

  consuming func endAfterWhatItStarted(where isEndedFirst: (Int32) -> Bool) throws {
    try program.endAfterWhatItStarted(where: isEndedFirst)
  }

  package consuming func killAlone() throws { try program.killAlone() }
}

/// What a program that is a gate itself, asked to end, is given before it is killed, its cleanup undone: it ends its own
/// program, then what that started in groups of its own, each asked and killed after `secondsToEnd` (some four times
/// those seconds at the most, ProcessRunner's `Running` says), and deletes what it made.
package let secondsAGateHasToEnd = 5 * ProcessRunner.Running.secondsToEnd

/// The Debian package that holds a program whose package has another name, as trixie names them: OneGate's own
/// (node for basedpyright, java for detekt, pgrep for `one-gate running`) (MachineTests'
/// `anImageWithThePackagesTheRefusalsNameHoldsTheirPrograms` installs each and starts the program).
let debianPackages = ["java": "default-jre-headless", "node": "nodejs", "pgrep": "procps"]

/// What one-gate.Dockerfile is told to add for a program its container lacks: the package by its own name where it is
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
package func programOnPath(_ program: String, path: String? = nil) throws -> String {
  do {
    return try ProcessRunner.programOnPath(program, path: path)
  } catch let refused as Refused {
    throw refusedInTheContainer(refused) ?? refused
  }
}

package func named(_ words: [String]) -> String { ProcessRunner.Running.firstWords(of: words) }

package func run(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  output: OutputDestination, errors: OutputDestination,
  stoppingAfter seconds: Int = programBound
) throws {
  let end = try Running(
    words, in: folder, environment: environment, output: output, errors: errors
  ).wait(stoppingAfter: seconds)
  guard end == .exited(0) else {
    throw Refused("\(named(words)) ended with \(end)", end: end)
  }
}

/// `files`, words of a command that stand after `words`, in portions that one command each takes. The system starts none
/// whose words and environment, each with the pointer to it, are longer than its bound (2 MB on Linux, which a smaller
/// stack makes less, and 1 MB on macOS), and says so with no fix. Half of it is given to the words, and the other left to
/// the environment and to what a program such as a toolchain's manager puts before them as it starts another.
package func portions(of files: [String], after words: [String]) -> [[String]] {
  // of a stack with no bound the C library makes a number that the system does not hold to
  let bound = min(sysconf(Int32(_SC_ARG_MAX)), 2 << 20) / 2
  func length(_ word: String) -> Int { word.utf8.count + 1 + MemoryLayout<Int>.size }
  let before = words.reduce(0) { $0 + length($1) }
  var portions: [[String]] = []
  var room = 0
  for file in files {
    room -= length(file)
    if room < 0 {
      portions.append([])
      room = bound - before - length(file)
    }
    portions[portions.count - 1].append(file)
  }
  return portions
}

/// What the program printed, its errors apart: refused, they come before how it ended (its output when it wrote no
/// error); passed, they are dropped.
package func answer(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  stoppingAfter seconds: Int = programBound
) throws -> String {
  try answer(
    words, in: folder, environment: environment, stoppingAfter: seconds, atASignal: .endsAsWork)
}

/// The same of a program that may be the cleanup's, which no first signal ends: so its bound is given with the mark.
func answer(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  stoppingAfter seconds: Int, atASignal: AtASignal
) throws -> String {
  let (end, output, errors) = try attemptWithErrorsApart(
    words, in: folder, environment: environment, stoppingAfter: seconds, atASignal: atASignal)
  guard end == .exited(0) else { throw refusal(of: words, end, saying: errors, output) }
  return output
}

/// Why a program gave no answer. One that writes its errors to its output is read there.
func refusal(
  of words: [String], _ end: End, saying errors: String, _ output: @autoclosure () -> String
) -> Refused {
  let lines = why(errors.isEmpty ? output() : errors)
  let said = "\(named(words)) ended with \(end)"
  return Refused(lines.isEmpty ? said : "\(lines)\n\(said)", end: end)
}

/// Has the program write what it prints into the file at `path` by itself, to the byte and with nothing of it in memory;
/// refused as `answer` is. A file that takes no more bytes, as on a full disk, ends the program with an error only where it
/// is the program's own standard output: git diff --output=<file> ends with 0 and says nothing.
package func write(
  whatIsPrintedBy words: [String], to path: String, in folder: String,
  environment: ProgramEnvironment = .ofThisProcess(), reading input: String = "/dev/null"
) throws {
  try inFolder { scratch in
    let errors = "\(scratch)/errors"
    let end = try Running(
      words, in: folder, environment: environment, input: input, output: .file(path),
      errors: .file(errors)
    ).wait()
    guard end == .exited(0) else {
      throw refusal(
        of: words, end, saying: try printed(by: words, to: errors, whichEndedWith: end), "")
    }
  }
}

/// Gives `look` the lines the program prints, for a list that nothing bounds, until it answers true: the rest is then not
/// read. The program runs to its end first, its output in a file, of which little is in memory at once (`BytesRead`). It
/// is for git's lists alone, whose errors are never on its output, so of a refusal
/// the errors are read and not the output, which nothing bounds.
package func eachLine(
  printedBy words: [String], in folder: String, until look: (_ line: String) throws -> Bool
) throws {
  try inFolder { scratch in
    let (output, errors) = ("\(scratch)/output", "\(scratch)/errors")
    let end = try Running(words, in: folder, output: .file(output), errors: .file(errors)).wait()
    guard end == .exited(0) else {
      throw refusal(
        of: words, end, saying: try printed(by: words, to: errors, whichEndedWith: end), "")
    }
    var bytes = try BytesRead(file: output, printedBy: words)
    while let line = try bytes.part(endedBy: UInt8(ascii: "\n")) {
      if try look(String(decoding: line, as: UTF8.self)) { return }
    }
  }
}

/// As `attempt`, with what the program wrote on standard error apart from its output, each in a file of a folder of this
/// call's own. Neither is read further than the piece that passes `most` bytes, whatever its size, and where one gives more
/// neither is given, and that is thrown (`WroteTooMuch`): for a program whose length nothing else bounds. `ended` is given
/// its end before anything of the two is looked at, for a caller that has to end what may still write there, and nothing is
/// where it throws: what fails after that, as a stream that cannot be read back or the folder that cannot be removed, is
/// thrown with no end, for a caller to which the end says something all the same. `input` is the file that the program has as
/// its standard input.
package func attemptWithErrorsApart(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  reading input: String = "/dev/null", stoppingAfter seconds: Int = programBound,
  readingAtMost most: Int = .max,
  ended: (End) throws -> Void = { _ in }
) throws -> (end: End, output: String, errors: String) {
  try attemptWithErrorsApart(
    words, in: folder, environment: environment, reading: input, stoppingAfter: seconds,
    atASignal: .endsAsWork, readingAtMost: most, ended: ended)
}

/// A program wrote more on one of its two streams than its caller reads of it.
package struct WroteTooMuch: Error, CustomStringConvertible {
  package let end: End
  package let stream: String
  package let most: Int

  package var description: String {
    "it ended with \(end) and wrote more on standard \(stream) than the \(most) bytes that are read"
  }
}

/// The same of a program that may be the cleanup's, as `answer`'s.
func attemptWithErrorsApart(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  reading input: String = "/dev/null", stoppingAfter seconds: Int, atASignal: AtASignal,
  readingAtMost most: Int = .max,
  ended: (End) throws -> Void = { _ in }
) throws -> (end: End, output: String, errors: String) {
  try inFolder { scratch in
    let output = "\(scratch)/output"
    let errors = "\(scratch)/errors"
    let end = try Running(
      words, in: folder, environment: environment, input: input, output: .file(output),
      errors: .file(errors), atASignal: atASignal
    ).wait(stoppingAfter: seconds)
    try ended(end)
    func read(_ stream: String, _ path: String) throws -> String {
      guard let text = try printed(by: words, to: path, whichEndedWith: end, atMost: most) else {
        throw WroteTooMuch(end: end, stream: stream, most: most)
      }
      return text
    }
    return (end, try read("output", output), try read("error", errors))
  }
}

/// What a program wrote on its output and its errors, as the two came: for a reader, and for a look through a log. It is a
/// type of its own so that the compiler refuses it where a program's answer is wanted (an id, a path, a list, JSON), as a
/// program that answers may warn of something beside it, on its errors: that is `answer`'s, `answerWhereItPasses`'s and
/// `attemptWithErrorsApart`'s to give. It is read by `asOneLog` alone, so that each place that reads it says so.
package struct OutputAndErrors: Sendable {
  /// Both, for what reads the two as one log on purpose, or tells them to a reader.
  package let asOneLog: String

  package init(asOneLog: String) { self.asOneLog = asOneLog }
}

extension DefaultStringInterpolation {
  /// Refused by the compiler, as each warning is an error here: "\(text)" would read the two unsaid. It is deprecated and not
  /// unavailable, as for a name that is unavailable the compiler takes the one of any type, without a word.
  @available(
    *, deprecated,
    message: "write .asOneLog, which says that a program's output and its errors are read as one"
  )
  package mutating func appendInterpolation(_ text: OutputAndErrors) {
    appendInterpolation(text.asOneLog)
  }
}

package func attempt(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  stoppingAfter seconds: Int = programBound
) throws -> (end: End, text: OutputAndErrors) {
  try attempt(
    words, in: folder, environment: environment, stoppingAfter: seconds, saysWhatToInstall: true)
}

/// As `attempt`, for a caller to which it is an answer that the program is not found: nil where no folder of the PATH holds
/// it, in the container as outside.
package func attemptWhereItIsFound(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  stoppingAfter seconds: Int = programBound
) throws -> (end: End, text: OutputAndErrors)? {
  do {
    return try attempt(
      words, in: folder, environment: environment, stoppingAfter: seconds, saysWhatToInstall: false)
  } catch let refused as Refused where refused.notOnThePath?.program == words.first {
    try refuseIfInterrupted()
    return nil
  }
}

private func attempt(
  _ words: [String], in folder: String?, environment: ProgramEnvironment,
  stoppingAfter seconds: Int, saysWhatToInstall: Bool
) throws -> (end: End, text: OutputAndErrors) {
  try inFolder { scratch in
    let output = "\(scratch)/output"
    let end = try Running(
      words, in: folder, environment: environment, output: .file(output), errors: .file(output),
      saysWhatToInstall: saysWhatToInstall
    ).wait(stoppingAfter: seconds)
    let text = try printed(by: words, to: output, whichEndedWith: end)
    // an XCTest's alone has no reader of its own, as Swift Testing's counts have
    RunTimer.current?.tests(in: text)
    return (end, OutputAndErrors(asOneLog: text))
  }
}

/// A cleanup's program, by `attemptWithErrorsApart`: the first signal neither keeps it from its start nor ends it, so
/// one that hangs runs until its bound, which each caller gives by what the program does. Nil where it gave no end, as
/// one that did not start. It throws for no signal: work that goes on after it and starts no program calls
/// `refuseIfInterrupted()` first.
package func attemptOfACleanup(
  _ words: [String], in folder: String? = nil, stoppingAfter seconds: Int
) -> (end: End, output: String, errors: String)? {
  try? attemptWithErrorsApart(
    words, in: folder, environment: .ofThisProcess(), stoppingAfter: seconds,
    atASignal: .runsAsCleanup)
}

package func passing(
  _ words: [String], in folder: String? = nil, environment: ProgramEnvironment = .ofThisProcess(),
  stoppingAfter seconds: Int = programBound, marks: [String] = failureMarks, fix: String,
  passed: (String) -> Bool = { _ in true }
) throws {
  let (end, log) = try attempt(
    words, in: folder, environment: environment, stoppingAfter: seconds)
  let output = log.asOneLog
  guard end == .exited(0), passed(output) else {
    let said = end == .exited(0) ? fix : "\(named(words)) ended with \(end): \(fix)"
    throw Refused(
      failure(output, why: why(output, marks: marks), said: said),
      end: end == .exited(0) ? nil : end)
  }
}

/// What a line that says why a build or a test run failed holds, Swift's, with the marks of SF Symbols too, and Go's.
package let failureMarks =
  [
    "✘", "\u{100884}", "error:", "Test run with", "--- FAIL", "FAIL\t", "panic:",
    asItHung,
  ] + marksOfMoreOfAnIssue.map(String.init)

/// Whether a line holds a mark and tells no failure: Swift Testing's of its version and the platform, and an app's in
/// the system's log, `2026-12-16 02:11:05.123 App[812:9931] …`, where an error is often a service the simulator lacks.
private func isOfNoFailure(_ line: Substring) -> Bool {
  line.prefixMatch(
    of: /\u{200B}*[↳\u{100135}]\ +(?:Testing\ Library\ Version|Target\ Platform):\ /) != nil
    || line.prefixMatch(of: /\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+\S* \S+\[\d+:\w+\]\s/) != nil
}

/// How many lines of an issue's description past its own line are kept with it: the first, as a program's own words
/// come first, and the whole output stays in the file `kept` names.
package let issueLinesKept = 100

/// The lines after each Swift Testing issue shown, up to its next line or `issueLinesKept` of them: a caught error's
/// description runs on past a newline, as a program's own words do in it.
private func descriptions(of issues: [Int], in lines: [Substring]) -> [Int] {
  issues.filter {
    lines[$0].contains(" recorded an issue") && lines[$0].contains(/[✘\u{100884}]\ +Test\ /)
  }
  .flatMap { issue in
    lines.indices[(issue + 1)...].prefix { at in !beginsWithAMark(lines[at].drop { $0 == " " }) }
      .prefix(issueLinesKept)
  }
}

/// The lines that hold a mark, the first 60 and the last 20 of them, each issue's description after it, and the last
/// lines whatever they hold, as a cause no mark names is printed last: 10 beside marked ones, 30 when none is marked.
/// What is left out is said first. A key in it is told by its kind, read before lines are left out, as a private key's
/// body without its first line is known for none. `theLines` is what they are, as that says it.
package func why(
  _ output: String, marks: [String] = failureMarks, of theLines: String = "lines printed"
) -> String {
  let output = withoutKeys(output)
  let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
  let marked = lines.indices.filter { at in
    marks.contains { lines[at].contains($0) } && !isOfNoFailure(lines[at])
  }
  let issues = marked.indices.filter { $0 < 60 || $0 >= marked.count - 20 }.map { marked[$0] }
  let shown = Set(
    issues + descriptions(of: issues, in: lines) + lines.indices.suffix(marked.isEmpty ? 30 : 10))
  let said = shown.sorted().map { String(lines[$0]) }
  if said.count == lines.count { return output }
  let markedLeft = marked.filter { !shown.contains($0) }.count
  let left =
    "(\(lines.count - said.count) of the \(lines.count) \(theLines) are left out, \(markedLeft) of them marked as a "
    + "failure's)"
  return ([left] + said).joined(separator: "\n")
}

/// What a program printed stands in its file, or did, and this process cannot read it: `inFolder` leaves the folder of
/// that file then.
private struct NotReadBack: Error {
  /// With the file and why it is not read, and nothing of the folder.
  package let description: String
}

/// What the program `words` printed to `path`, a file of a folder `inFolder` gave, which leaves that folder where it cannot
/// be read, and says how the program ended.
package func printed(by words: [String], to path: String, whichEndedWith end: End) throws -> String
{
  try readBack(from: path, printedBy: words, whichEndedWith: end) { try trimmedText(ofFile: path) }
}

/// The same, nil where the file gives more than `most` bytes: it is read no further than the piece that passes them.
private func printed(
  by words: [String], to path: String, whichEndedWith end: End, atMost most: Int
) throws -> String? {
  try readBack(from: path, printedBy: words, whichEndedWith: end) {
    var bytes = Data()
    try eachPiece(ofFile: path) { piece in
      bytes += piece
      return bytes.count <= most
    }
    return bytes.count <= most ? trimmedText(of: bytes) : nil
  }
}

private func readBack<Text>(
  from path: String, printedBy words: [String], whichEndedWith end: End, _ read: () throws -> Text
) throws -> Text {
  do { return try read() } catch {
    let why = (error as? NotRead)?.why ?? "\(error)"
    throw NotReadBack(
      description:
        "\(named(words)) ended with \(end), but what it printed cannot be read from \(path): \(why): where that says that too "
        + "many files are open, \(howToAllowMoreOpenFiles)")
  }
}

/// A folder of this call's own, which no other user can open, as what a program prints stands in it; deleted after, unless
/// what was `printed` there cannot be read. A refusal that tells of a folder left holds no end, as some callers take one
/// for the program's answer and say nothing of the refusal.
package func inFolder<Result>(_ work: (String) throws -> Result) throws -> Result {
  let folder = try newFolderOfACall()
  let result: Result
  do {
    result = try work(folder)
  } catch let notRead as NotReadBack {
    let amiss = keep(folder)
    // said here too, as a caller may drop the refusal
    tellOfWhatIsLeft(
      "the folder \(folder), which holds what a program printed and could not be read", say: say)
    throw Refused(
      "\(notRead.description). The folder \(folder) is not removed, so that it can be read there: rm -rf \(quotedForTheShell(folder)) removes "
        + "it after that\(amiss)")
  } catch {
    do {
      try removeFolder(folder)
    } catch let removal {
      let amiss = keep(folder)
      tellOfTheEnd(left: "the folder \(folder), which cannot be removed: \(removal)")
      throw Refused("\(error); and \(folder) cannot be removed: \(removal)\(amiss)")
    }
    throw error
  }
  do {
    try removeFolder(folder)
  } catch {
    let amiss = keep(folder)
    throw Refused("\(folder) cannot be removed: \(error)\(amiss)")
  }
  return result
}

/// Made by mkdtemp, whose names differ with no file left to open too, where each `UUID()` is the same one.
///
/// Its path goes through no link, no `..` and no `//`, however the temporary folder is written: swift-format never ends on
/// a file whose path goes through `..`, and ktfmt names one whose path holds `//` by another path than it was given.
private func newFolderOfACall() throws -> String {
  let temporary = try temporaryFolderThatIsThere()
  let wanted = "\(try realPath(temporary))/\(beginningOfAFoldersName())-XXXXXX"
  var template = Array(wanted.utf8CString)
  guard let made = unsafe mkdtemp(&template) else {
    let why = systemsWords()
    throw Refused(
      "cannot make the folder \(wanted), whose XXXXXX mkdtemp fills in: \(why): where that name is in order, look at the "
        + "temporary folder \(temporary) with ls -ld, and at the room left there with df -h")
  }
  return unsafe String(cString: made)
}

/// `path`, which names what is there, with every link followed: macOS's `/private` stays in it, which URL's
/// `resolvingSymlinksInPath` takes off.
package func realPath(_ path: String) throws -> String {
  guard let resolved = unsafe realpath(path, nil) else {
    throw Refused("cannot resolve the path \(path): \(systemsWords())")
  }
  defer { unsafe free(resolved) }
  return unsafe String(cString: resolved)
}

/// Removes the folder of a run in a container or of a review that has ended, in which a program may have taken its own right
/// to a folder away. One that is left is named in a signal's last line.
package func removeFolderWithRightsTaken(_ folder: String) throws {
  do {
    try removeFolder(folder, givingRightsBack: true)
  } catch {
    tellOfTheEnd(left: "the folder \(folder), which cannot be deleted: \(error)")
    throw error
  }
}

/// The two paths by which a program may name `path`, of a folder of the temporary folder, whichever of them it is: macOS's
/// temporary folder is a link, `/var/…` to `/private/var/…`. The longer is first, as the other stands in it.
private func bothPaths(of path: String) -> [String] {
  let bare = path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : path
  return ["/private\(bare)", bare]
}

/// `said`, what a program that was given copies says, with `folder`, that of the copies, taken off each path in it, by
/// whichever of its two paths the program names it: the folder is gone once this is read.
package func withoutTheFolder(_ folder: String, in said: String) -> String {
  bothPaths(of: folder).reduce(said) { $0.replacingOccurrences(of: $1, with: "") }
}

func newFolder(for part: String) -> URL {
  let name = [beginningOfAFoldersName(), part, UUID().uuidString]
  return URL(fileURLWithPath: temporaryFolder()).appending(path: name.joined(separator: "-"))
}

/// The name of `path`, the folder this process is in, and this process's number, by which one that is left is told. It is
/// one folder's name, with no slash: `/`, in which launchd starts a job that names no folder, is `root` there, and a folder
/// that is gone, which has no path, is `gone`.
func beginningOfAFoldersName(
  in path: String = folderOfTheGate
) -> String {
  let last = URL(fileURLWithPath: path).lastPathComponent
  let here = path.isEmpty ? "gone" : last == "/" ? "root" : last
  return "gate-\(here)-\(getpid())"
}

/// A program's output need be no UTF-8.
func trimmedText(ofFile path: String) throws -> String {
  trimmedText(of: try Data(contentsOf: URL(fileURLWithPath: path)))
}

/// All the file holds, wherever it was read to before.
func trimmedText(of file: FileHandle) throws -> String {
  try file.seek(toOffset: 0)
  return trimmedText(of: try file.readToEnd() ?? Data())
}

func trimmedText(of output: Data) -> String {
  var text = Substring(decoding: output, as: UTF8.self)
  while text.last?.isNewline == true {
    text.removeLast()
  }
  return String(text)
}
