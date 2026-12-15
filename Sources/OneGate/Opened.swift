import Foundation

/// One test step of a run whose programs' opened files are written down, by the machine's clock.
struct StepRan: Codable, Equatable {
  let part: String
  let step: String
  /// Nil for a step that declares none and always runs.
  let reads: [String]?
  let began: Double
  let ended: Double
}

/// Where a run under strace notes when each of its steps ran. It reads and writes no record: a program may end
/// otherwise when it is traced, so the run is no pass and no failure.
final class StepsNoted: Sendable {
  private let file: String

  init(file: String) {
    self.file = file
  }

  func note(_ ran: StepRan) throws {
    let handle = try FileHandle(forWritingTo: try createIfMissing(file))
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf: try JSONEncoder().encode(ran) + Data("\n".utf8))
  }

  static func read(_ file: String) throws -> [StepRan] {
    try Data(contentsOf: URL(fileURLWithPath: file)).split(separator: UInt8(ascii: "\n")).map {
      try JSONDecoder().decode(StepRan.self, from: $0)
    }
  }
}

/// What a traced run's log says was done at a time: a file opened to be read, or a program of Swift's tests started.
struct Opened: Equatable {
  enum What: Equatable {
    case file(String)
    /// The test target whose tests it ran, and the folder of its package.
    case tests(of: String, package: String)
  }
  let at: Double
  let what: What
}

/// A line of `strace -f -ttt -y`: `<pid> <time> openat(…) = 3</path>`, its end alone where another process came
/// between (`<... openat resumed>) = 3</path>`), or `execve("<program>", ["<word>", …], …) = 0`.
func opened(inLine line: Substring) -> Opened? {
  let fields = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
  guard fields.count == 3, let at = Double(fields[1]) else { return nil }
  let call = fields[2]
  if call.hasPrefix("execve(") {
    let words = quoted(in: call)
    guard let program = words.first, let tests = testsRun(by: program, with: words.dropFirst(2))
    else { return nil }
    return Opened(at: at, what: tests)
  }
  guard !call.contains("O_WRONLY"),
    let result = call.range(of: #"\) += [0-9]+<.*>$"#, options: .regularExpression),
    let from = call[result].firstIndex(of: "<")
  else { return nil }
  return Opened(
    at: at,
    what: .file(unescaped(call[call.index(after: from)..<call.index(before: call.endIndex)])))
}

/// swift test starts the runner of every test target, to list its tests and to run them, with the words it was given
/// itself: the target's tests ran where no `--filter` chose others. A filter that names no target chooses tests this
/// cannot tell the target of, and is left.
private func testsRun(by program: String, with words: ArraySlice<String>) -> Opened.What? {
  let mark = "-test-runner"
  guard let build = program.range(of: "/.build/"), program.hasSuffix(mark),
    !words.contains("--dump-tests-json"), !words.contains("--list-tests")
  else { return nil }
  let target = String((program as NSString).lastPathComponent.dropLast(mark.count))
  func names(_ flag: String) -> [Bool] {
    zip(words, words.dropFirst()).filter { $0.0 == flag }.map { pair in
      guard let pattern = try? Regex(pair.1) else { return false }
      // a pattern without the dot too, `^AppTests`, but not one an empty text matches
      return (try? pattern.firstMatch(in: "\(target).")) != nil
        && (try? pattern.firstMatch(in: "")) == nil
    }
  }
  let chosen = names("--filter")
  if !chosen.isEmpty, !chosen.contains(true) { return nil }
  if names("--skip").contains(true) { return nil }
  return .tests(of: target, package: String(program[..<build.lowerBound]))
}

/// The texts between quotes, as strace writes them.
private func quoted(in call: Substring) -> [String] {
  call.matches(of: /"((?:[^"\\]|\\.)*)"/).map { unescaped($0.output.1) }
}

/// strace writes what is not printable ASCII as `\345`, and a quote and a backslash after a backslash.
func unescaped(_ text: Substring) -> String {
  var bytes: [UInt8] = []
  var rest = text.utf8[...]
  while let byte = rest.popFirst() {
    guard byte == UInt8(ascii: "\\"), let next = rest.first else {
      bytes.append(byte)
      continue
    }
    let digits = rest.prefix(3).prefix { (UInt8(ascii: "0")...UInt8(ascii: "7")).contains($0) }
    if let octal = UInt8(String(decoding: digits, as: UTF8.self), radix: 8) {
      bytes.append(octal)
      rest = rest.dropFirst(digits.count)
    } else {
      bytes.append(next)
      rest = rest.dropFirst()
    }
  }
  return String(decoding: bytes, as: UTF8.self)
}

/// The files each step opened, or ran the tests built of, that its reads do not name: by step, each with the test
/// target it is built into, nil for one opened.
func filesNotInReads(
  _ steps: [StepRan], opened: [Opened], files: Set<String>, root: String,
  built: (_ target: String, _ package: String) throws -> [String]
) rethrows -> [(step: StepRan, files: [String: String?])] {
  var found: [(step: StepRan, files: [String: String?])] = []
  for step in steps {
    guard let reads = step.reads else { continue }
    var missed: [String: String?] = [:]
    func see(_ file: String, in target: String?) {
      // git opens .gitignore and its like for itself
      if files.contains(file), !(file as NSString).lastPathComponent.hasPrefix(".git"),
        !reads.contains(where: { isInside(file, folder: $0) }), missed[file] == nil
      {
        missed[file] = .some(target)
      }
    }
    for one in opened where one.at >= step.began && one.at <= step.ended {
      switch one.what {
      case .file(let path):
        if path.hasPrefix("\(root)/") { see(String(path.dropFirst(root.count + 1)), in: nil) }
      case .tests(let target, let package):
        for file in try built(target, package) { see(file, in: target) }
      }
    }
    if !missed.isEmpty { found.append((step, missed)) }
  }
  return found
}

/// `swift package describe`'s answer, as far as it says what a target is built of.
private struct Described: Decodable {
  struct Target: Decodable {
    let name: String
    let path: String
    let targetDependencies: [String]?
    let productDependencies: [String]?
  }
  struct Product: Decodable {
    let name: String
    let targets: [String]
  }
  struct Dependency: Decodable {
    let type: String
    let path: String?
  }
  let path: String
  let targets: [Target]
  let products: [Product]
  let dependencies: [Dependency]
}

/// The repository's files that a Swift test target is built of: its own, those of each target it links, through the
/// packages it takes by a path too, and their manifests.
final class BuiltOf: ~Sendable {
  private let root: String
  private let files: [String]
  private var packages: [String: Described] = [:]
  private var answers: [String: [String]] = [:]

  init(root: String, files: [String]) {
    self.root = root
    self.files = files
  }

  func files(ofTests target: String, inPackage folder: String) throws -> [String] {
    let key = "\(folder)\n\(target)"
    if let known = answers[key] { return known }
    var paths: Set<String> = []
    var seen: Set<String> = []
    try follow(target, in: folder, paths: &paths, seen: &seen)
    let inside = paths.compactMap { path in
      path.hasPrefix("\(root)/") ? String(path.dropFirst(root.count + 1)) : nil
    }
    let found = files.filter { file in inside.contains { isInside(file, folder: $0) } }
    answers[key] = found
    return found
  }

  private func follow(
    _ target: String, in folder: String, paths: inout Set<String>, seen: inout Set<String>
  ) throws {
    guard seen.insert("\(folder)\n\(target)").inserted else { return }
    let package = try described(folder)
    // a runner is named by the target as C writes it
    guard
      let target = package.targets.first(where: {
        $0.name == target || $0.name.replacing(/[^A-Za-z0-9_]/, with: "_") == target
      })
    else { return }
    paths.insert("\(package.path)/Package.swift")
    paths.insert("\(package.path)/\(target.path)")
    for name in target.targetDependencies ?? [] {
      try follow(name, in: folder, paths: &paths, seen: &seen)
    }
    for name in target.productDependencies ?? [] {
      for local in package.dependencies.compactMap({ $0.type == "fileSystem" ? $0.path : nil }) {
        for product in try described(local).products where product.name == name {
          for linked in product.targets {
            try follow(linked, in: local, paths: &paths, seen: &seen)
          }
        }
      }
    }
  }

  private func described(_ folder: String) throws -> Described {
    if let known = packages[folder] { return known }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let answered = try decoder.decode(
      Described.self,
      from: Data(try answer(["swift", "package", "describe", "--type", "json"], in: folder).utf8))
    packages[folder] = answered
    return answered
  }
}

/// `gate reads`: runs every step once more under strace and refuses a step that opened a file, or ran tests built of
/// one, that its reads do not name, as `gate test` would skip it when that file alone changed. `words` are the test's
/// own and `--give-way`; `program` is the gate's.
func refuseReadsThatMissAFile(
  words: [String], program: String, repository folder: String, say: (Line) -> Void
) throws -> Int32 {
  #if os(macOS)
    throw Refused(
      "gate reads runs the steps under strace, which macOS has not: run it on Linux; a step that runs on macOS alone is "
        + "held by gate test --all")
  #else
    guard (try? answer(["strace", "--version"])) != nil else {
      throw Refused("gate reads needs strace on the PATH: sudo apt-get install strace")
    }
    let repository = try Repository(holding: folder)
    let root = try answer(["realpath", repository.root])
    return try inFolder { scratch in
      let log = "\(scratch)/opened"
      let noted = "\(scratch)/steps"
      _ = try createIfMissing(noted)
      // of the log, the lines that name a file of the repository, as each library a program loads has one too
      try Data("#!/bin/sh\ngrep -aF -- \"$1\" >\"$2\" || [ $? = 1 ]\n".utf8).write(
        to: URL(fileURLWithPath: "\(scratch)/keep.sh"))
      let end = try Running(
        [
          "strace", "-f", "--seccomp-bpf", "--kill-on-exit", "-qq", "-ttt", "-y", "-s", "4096",
          "-e", "trace=open,openat,openat2,execve", "-e", "signal=none", "-o",
          "|sh '\(scratch)/keep.sh' '\(root)/' '\(log)'", program, "test", "--all",
          "\(Run.stepsTo)\(noted)",
        ] + words, in: repository.root
      ).wait(stoppingAfter: 3 * programBound)
      if end == .exited(128 + SIGTERM) { return 128 + SIGTERM }
      let steps = try StepsNoted.read(noted)
      guard !steps.isEmpty else {
        throw Refused(
          "the run ended with \(end) before any test step ran, so no reads are judged: the lines above say why, and gate "
            + "test --all says whether it ends so untraced")
      }
      let files = try repository.files()
      let text = String(decoding: try Data(contentsOf: URL(fileURLWithPath: log)), as: UTF8.self)
      let opened = text.split(separator: "\n").compactMap { OneGate.opened(inLine: $0) }
      let built = BuiltOf(root: root, files: files)
      let found = try filesNotInReads(steps, opened: opened, files: Set(files), root: root) {
        try built.files(ofTests: $0, inPackage: $1)
      }
      let judged = steps.filter { $0.reads != nil }.count
      if end != .exited(0) {
        say(
          .passed(
            "gate: the traced run ended with \(end), which is no failure of the gate, as some programs end otherwise when "
              + "they are traced: a step that failed or never ran may open more than is told here"))
      }
      for (step, missed) in found {
        let shown = missed.sorted { $0.key < $1.key }.prefix(20).map { file, target in
          target.map { "  \(file), which the tests of \($0) are built of" }
            ?? "  \(file), which it opened"
        }
        let more = missed.count > shown.count ? "\n  and \(missed.count - shown.count) more" : ""
        say(
          .failed(
            "\(step.part)/\(step.step) reads files its reads do not name:\n\(shown.joined(separator: "\n"))\(more)"
          ))
      }
      guard found.isEmpty else {
        throw Refused(
          "gate test skips each step above when only such a file changed: add the file, or the folder it is in, to the "
            + "step's reads; its reads now are in its steps.step(_:reads:) in \(gateFolder)/")
      }
      say(.passed("gate: \(judged) test steps opened no file that their reads do not name"))
      return 0
    }
  #endif
}
