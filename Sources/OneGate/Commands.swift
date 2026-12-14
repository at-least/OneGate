import Foundation

/// The folder of a repository's gate, from its root, where `gate`, the command, finds the package.
let gateFolder = "Gate"

/// The gate's `test`. `words` is the usage of the words it takes after `--all` (`["<mac host>"]`,
/// `["[server|android]…"]`), none when it takes none. `parts` makes the parts from them, refusing what it does not
/// take; it runs before the gate's own tests and the run, so what holds the machine for the run (a lock, a probe of
/// another machine) goes there too.
public struct TestCommand {
  let words: [String]
  let parts: ([String]) throws -> [Part]

  public init(words: [String] = [], parts: @escaping ([String]) throws -> [Part]) {
    self.words = words
    self.parts = parts
  }
}

/// The flags given to a command, read by name: a name the command does not declare stops the gate there, as a
/// misspelled one would read as never given.
public struct Flags {
  let given: Set<String>
  let declared: [String]

  public subscript(_ flag: String) -> Bool {
    precondition(
      declared.contains(flag),
      "the command reads the flag \(flag), which it does not declare: add it to the command's flags, or read one of "
        + "\(declared)")
    return given.contains(flag)
  }
}

/// A command of the gate beside `test`: its words, each given once, in order, none empty and none starting with `--`
/// (`["<filter>"]`), and the flags it may take after them (`["--in-debian"]`).
public struct Command {
  let name: String
  let words: [String]
  let flags: [String]
  let work: (_ words: [String], _ flags: Flags) throws -> Void

  public init(
    _ name: String, words: [String] = [], flags: [String] = [],
    _ work: @escaping (_ words: [String], _ flags: Flags) throws -> Void
  ) {
    self.name = name
    self.words = words
    self.flags = flags
    self.work = work
  }
}

/// The gate's program, run by `gate <command> <words>` from the repository's root: `test [--all]`, after the gate's
/// own tests, or one of `commands`. Any other word is refused with every command's usage.
public func gateMain(test: TestCommand, commands: [Command] = []) -> Never {
  exit(gateRun(Array(CommandLine.arguments.dropFirst()), test: test, commands: commands))
}

/// `repository` is the root, `.` as `gate` starts the program there.
func gateRun(
  _ arguments: [String], test: TestCommand, commands: [Command], repository: String = ".",
  say: @escaping (Line) -> Void = say
) -> Int32 {
  do {
    if let refusal = commandRefusal(commands) { throw Refused(refusal) }
    let usage = usage(test, commands)
    guard let name = arguments.first else { throw Refused(usage) }
    let rest = Array(arguments.dropFirst())
    if rest.contains("") { throw Refused("gate \(name) takes no empty word: \(usage)") }
    if name == "test" {
      let (run, words) = try Run.askedWithWords(by: rest, gate: gateFolder)
      if test.words.isEmpty, let word = words.first {
        throw Refused("gate test takes no \(word): \(usage)")
      }
      let parts: [Part]
      do {
        parts = try test.parts(words)
      } catch let refused as Refused {
        throw Refused("\(refused): \(usage)")
      }
      try refuseGateTestsThatFail("\(repository)/\(gateFolder)", say: say)
      return runGate(parts, repository: repository, run: run, say: say)
    }
    guard let command = commands.first(where: { $0.name == name }) else {
      throw Refused("the gate has no command \(name): \(usage)")
    }
    let words = rest.prefix { !$0.hasPrefix("--") }
    let flags = rest.dropFirst(words.count)
    guard words.count == command.words.count, flags.allSatisfy(command.flags.contains),
      Set(flags).count == flags.count
    else {
      throw Refused("gate \(name) takes \(shape(command)): \(usage)")
    }
    try command.work(Array(words), Flags(given: Set(flags), declared: command.flags))
    return 0
  } catch {
    if let status = interruptedStatus { return status }
    say(.failed("gate: \(error)"))
    return 1
  }
}

/// What runs the steps is tested before it is trusted with them, in every run, before the record is read: its parts
/// are the record's, the gate's tests are not. Built here, as `gate` builds the program alone.
private func refuseGateTestsThatFail(_ gate: String, say: (Line) -> Void) throws {
  let began = ContinuousClock.now
  try passing(
    ["swift", "build", "--build-tests", "--quiet"], in: gate,
    fix: "the gate's own tests do not build, so no part ran: mend the gate first")
  let counts = try swiftTests(package: gate)
  let (end, output) = try attempt(["swift", "test", "--skip-build"], in: gate)
  do {
    try refuseSwiftTestsOtherThan(counts, end: end, output: output)
  } catch let refused as Refused {
    throw Refused("\(refused)\nthe gate's own tests failed, so no part ran: mend the gate first")
  }
  say(.passed("gate: its own tests passed (\(seconds(since: began))s)"))
}

private func commandRefusal(_ commands: [Command]) -> String? {
  let names = commands.map(\.name)
  if let taken = names.first(where: { $0 == "test" || $0.hasPrefix("-") || $0.isEmpty }) {
    return
      "a command of the gate is named \"\(taken)\", which is test's, a flag's or none: name it another way"
  }
  if let twice = names.first(where: { name in names.filter { $0 == name }.count > 1 }) {
    return "two commands of the gate are named \(twice): name each once"
  }
  if let flag = commands.flatMap(\.flags).first(where: { !$0.hasPrefix("--") }) {
    return "the flag \(flag) of a command of the gate does not start with --: write it --\(flag)"
  }
  return nil
}

private func shape(_ command: Command) -> String {
  let all = command.words + command.flags.map { "[\($0)]" }
  return all.isEmpty ? "no word" : all.joined(separator: " ")
}

private func usage(_ test: TestCommand, _ commands: [Command]) -> String {
  let testUsage = (["test", "[--all]"] + test.words).joined(separator: " ")
  let others = commands.map { command in
    ([command.name] + command.words + command.flags.map { "[\($0)]" }).joined(separator: " ")
  }
  return "the gate's commands are gate " + ([testUsage] + others).joined(separator: ", gate ")
}
