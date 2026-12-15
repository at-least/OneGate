import Foundation

/// A simulator made for one piece of work, on and with nothing installed.
public struct Simulator: Sendable {
  /// What `xcodebuild -destination id=…` and `simctl` take.
  public let udid: String
  public let device: String
  /// The version of its iOS, as `27.2`.
  public let iOS: String
}

/// The iOS a simulator runs, of those this Mac has that run its device.
public enum SimulatorIOS: Sendable, Equatable {
  case newest
  /// `18`, the newest of 18's, or `18.4`, that one.
  case version(String)
}

/// Gives the work a simulator of its own, made and booted for it, and deletes it once the work has returned, however it
/// ended: no other run, checkout or project ever has it, and nothing is left on it from a run before. `device` is a name
/// `xcrun simctl list devicetypes` prints. One a killed gate left is deleted by the next work of any gate's.
public func withSimulator<Result>(
  _ device: String, iOS: SimulatorIOS, say: (Line) -> Void = say,
  _ work: (Simulator) throws -> Result
) throws -> Result {
  if let why = systemRefusal(of: device) { throw Refused(why) }
  return try withSimulator(device, iOS: iOS, heldIn: simulatorHolds, say: say, work)
}

private func systemRefusal(of device: String) -> String? {
  #if os(macOS)
    nil
  #else
    "a simulator of \(device) is made on macOS alone, where Xcode is: run this there, and leave the part that needs it "
      + "out on Linux (#if os(macOS))"
  #endif
}

/// `holds` is the folder of the files each held by the process whose simulator has its name.
func withSimulator<Result>(
  _ device: String, iOS: SimulatorIOS, heldIn holds: String, say: (Line) -> Void,
  _ work: (Simulator) throws -> Result
) throws -> Result {
  guard try attempt(["xcrun", "--find", "simctl"]).end == .exited(0) else {
    try refuseIfInterrupted()
    throw Refused(
      "this Mac's developer folder has no simctl, as the command line tools alone have none: install Xcode, then run "
        + "sudo xcode-select -s /Applications/Xcode.app")
  }
  try FileManager.default.createDirectory(atPath: holds, withIntermediateDirectories: true)
  deleteAbandoned(heldIn: holds, say: say)
  try refuseIfInterrupted()
  let began = ContinuousClock.now
  let runtimes = try deviceTool(["list", "runtimes", "-j"])
  let chosen = try simulatorChosen(device, iOS: iOS, runtimes: Data(runtimes.utf8))
  let name = simulatorName(
    of: FileManager.default.currentDirectoryPath, project: try projectName())
  guard let hold = try SimulatorHold("\(holds)/\(name)") else {
    throw Refused("\(holds)/\(name), made for this run alone, is held by another: run it again")
  }
  defer { hold.release() }
  let result: Result
  do {
    let udid = try deviceTool(["create", name, chosen.device, chosen.runtime])
    // it answers once the system is up, so the work's first launch meets no boot
    try deviceTool(["bootstatus", udid, "-b"])
    say(
      .passed(
        "simulator: made \(name), \(device) on iOS \(chosen.version) (\(udid)), on after \(seconds(since: began))s"
      ))
    try refuseIfInterrupted()
    result = try work(Simulator(udid: udid, device: device, iOS: chosen.version))
  } catch {
    // said as it happens, as what a signal ended says no error
    if let left = delete(name, hold: hold, say: say) { throw Refused("\(error)\n\(left)") }
    throw error
  }
  if let left = delete(name, hold: hold, say: say) { throw Refused(left) }
  try refuseIfInterrupted()
  return result
}

let simulatorHolds = "\(NSHomeDirectory())/.cache/onegate/simulators"

/// Longer than a first boot on a busy Mac, 24 s, and shorter than the hour a program is given.
private let deviceToolBound = 600

@discardableResult
private func deviceTool(_ words: [String]) throws -> String {
  try inFolder { scratch in
    let output = "\(scratch)/output"
    let errors = "\(scratch)/errors"
    let all = ["xcrun", "simctl"] + words
    let end = try Running(starting: all, output: output, errors: errors)
      .wait(stoppingAfter: deviceToolBound)
    guard end == .exited(0) else {
      throw Refused(
        "\(try trimmedText(ofFile: errors))\n\(all.joined(separator: " ")) ended with \(end)")
    }
    return try trimmedText(ofFile: output)
  }
}

private func udids(named name: String) throws -> [String] {
  struct Listed: Decodable {
    struct Device: Decodable {
      let name: String
      let udid: String
    }
    let devices: [String: [Device]]
  }
  let listed = try deviceTool(["list", "devices", "-j"])
  return try JSONDecoder().decode(Listed.self, from: Data(listed.utf8)).devices.values.joined()
    .filter { $0.name == name }.map(\.udid)
}

/// Deletes the simulator by its name, as a signal may have ended what made it before it printed an id, and looks again
/// until it is gone: a signal ends one try, and a program started after the signal runs to its end. What stays is said,
/// and answered, its hold kept for the next gate to find.
private func delete(
  _ name: String, hold: SimulatorHold, why abandoned: String = "", say: (Line) -> Void
) -> String? {
  var last = "it is still listed"
  var wasThere = false
  for _ in 0..<4 {
    do {
      let there = try udids(named: name)
      if there.isEmpty {
        hold.forget()
        if wasThere { say(.passed("simulator: deleted \(name)\(abandoned)")) }
        return nil
      }
      wasThere = true
      for udid in there {
        // refused of one that is off already, as one whose boot failed is
        _ = try? deviceTool(["shutdown", udid])
        try deviceTool(["delete", udid])
      }
    } catch {
      last = "\(error)"
    }
  }
  let left = "the simulator \(name) is left, for the next run on one to delete: \(last)"
  say(.failed("simulator: \(left)"))
  return left
}

private func deleteAbandoned(heldIn holds: String, say: (Line) -> Void) {
  let names = (try? FileManager.default.contentsOfDirectory(atPath: holds)) ?? []
  for name in names.sorted() where !isInterrupted {
    // one held is a running gate's
    guard let hold = try? SimulatorHold("\(holds)/\(name)") else { continue }
    _ = delete(name, hold: hold, why: ", which a gate that was killed left", say: say)
    hold.release()
  }
}

/// A file this process alone holds, until it releases it or ends, however it ends: the kernel's lock tells a running
/// gate's simulator from one left, where a process's number is given to another after it.
private final class SimulatorHold: ~Sendable {
  private let path: String
  private let descriptor: Int32

  /// Nil when another process holds it.
  init?(_ path: String) throws {
    self.path = path
    descriptor = unsafe open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
    guard descriptor >= 0 else {
      throw Refused(unsafe "cannot open \(path): \(String(cString: strerror(errno)))")
    }
    var held = stat()
    var named = stat()
    // one deleted between the open and the lock holds nothing another process would find
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0, unsafe fstat(descriptor, &held) == 0,
      unsafe lstat(path, &named) == 0, held.st_ino == named.st_ino
    else {
      close(descriptor)
      return nil
    }
  }

  func forget() { unsafe unlink(path) }

  func release() { close(descriptor) }
}

/// The name of the repository's main checkout, whose worktrees share its git folder.
private func projectName() throws -> String {
  let common = try answer(git(["rev-parse", "--path-format=absolute", "--git-common-dir"]))
  let folder = URL(fileURLWithPath: common)
  return (folder.lastPathComponent == ".git" ? folder.deletingLastPathComponent() : folder)
    .lastPathComponent
}

/// `onegate-<project>-<checkout folder>-<eight digits of its own>`: whose it is, for who reads a list of them.
func simulatorName(of checkout: String, project: String) -> String {
  "onegate-\(project)-\((checkout as NSString).lastPathComponent)-\(UUID().uuidString.prefix(8))"
}

/// The identifiers a simulator is made by: the newest runtime of those asked for that runs the device, as the newest of
/// all may run few (iOS 27.1 ran the iPhone Duo alone).
func simulatorChosen(_ device: String, iOS: SimulatorIOS, runtimes listed: Data) throws -> (
  device: String, runtime: String, version: String
) {
  struct Listed: Decodable {
    struct Runtime: Decodable {
      struct DeviceType: Decodable {
        let name: String
        let identifier: String
      }
      let identifier: String
      let version: String
      let platform: String
      let isAvailable: Bool
      let supportedDeviceTypes: [DeviceType]
    }
    let runtimes: [Runtime]
  }
  let all = try JSONDecoder().decode(Listed.self, from: listed).runtimes.filter {
    $0.platform == "iOS" && $0.isAvailable
  }
  let has = "this Mac has iOS \(all.map(\.version).joined(separator: ", "))"
  let asked = all.filter { runtime in
    switch iOS {
    case .newest: true
    case .version(let version):
      runtime.version == version || runtime.version.hasPrefix("\(version).")
    }
  }
  if asked.isEmpty {
    switch iOS {
    case .newest:
      throw Refused(
        "no iOS simulator is on this Mac: install the newest, xcodebuild -downloadPlatform iOS")
    case .version(let version):
      throw Refused(
        "no iOS \(version) simulator is on this Mac (\(has)): install it, xcodebuild -downloadPlatform iOS "
          + "-buildVersion \(version), or ask for one it has")
    }
  }
  let running = asked.compactMap { runtime in
    runtime.supportedDeviceTypes.first { $0.name == device }.map { (runtime, $0) }
  }
  guard
    let (runtime, type) = running.max(by: {
      $0.0.version.compare($1.0.version, options: .numeric) == .orderedAscending
    })
  else {
    let names = Set(asked.flatMap(\.supportedDeviceTypes).map(\.name)).sorted()
    let others = all.filter { $0.supportedDeviceTypes.contains { $0.name == device } }
    let elsewhere =
      others.isEmpty ? "" : "ask for iOS \(others.map(\.version).joined(separator: " or ")), or "
    throw Refused(
      "no simulator \(device) runs on iOS \(asked.map(\.version).joined(separator: ", ")) (\(has)): \(elsewhere)name "
        + "one of \(names.joined(separator: ", "))")
  }
  return (type.identifier, runtime.identifier, runtime.version)
}

/// The place in a program's words the simulator's udid takes.
let udidWord = "{udid}"

let simulatorUsage =
  "simulator <device> <newest|version> -- <program> <words, one holding \(udidWord)>"

/// `gate simulator "iPhone 17 Pro" newest -- make -C ios test SIM={udid}`: what is no Swift of the gate's (npm, make, a
/// script, a run by hand) is given a simulator as a part's work is. Answers the program's status, or 128 and the number
/// of the signal that ended it, as a shell does.
func runOnASimulator(_ words: [String], say: (Line) -> Void) throws -> Int32 {
  let (device, iOS, program) = try simulatorAsked(by: words)
  if let why = systemRefusal(of: device) { throw Refused(why) }
  return try runOnASimulator(device, iOS: iOS, program, heldIn: simulatorHolds, say: say)
}

func runOnASimulator(
  _ device: String, iOS: SimulatorIOS, _ program: [String], heldIn holds: String,
  say: (Line) -> Void
) throws -> Int32 {
  let end = try withSimulator(device, iOS: iOS, heldIn: holds, say: say) { simulator in
    try Running(program.map { $0.replacingOccurrences(of: udidWord, with: simulator.udid) }).wait()
  }
  switch end {
  case .exited(let status): return status
  case .signaled(let signal): return 128 + signal
  case .stopped(let seconds):
    throw Refused(
      "\(program.joined(separator: " ")) ran for \(seconds) s and was ended, with all it started: gate simulator gives "
        + "a program no longer, so split it, or end what it waited for")
  }
}

/// What the words ask for, every mistake in them refused before a simulator is made.
func simulatorAsked(by words: [String]) throws -> (
  device: String, iOS: SimulatorIOS, program: [String]
) {
  guard words.count > 3, words[2] == "--" else {
    let found = words.firstIndex(of: "--").map { at in
      at == 2
        ? "no program after --"
        : "-- after \(at) words (\(words[..<at].joined(separator: ", "))), not after two: quote a device's name that "
          + "has spaces"
    }
    throw Refused("\(found ?? "no -- among its words"): want gate \(simulatorUsage)")
  }
  let iOS: SimulatorIOS
  if words[1] == "newest" {
    iOS = .newest
  } else if words[1].contains(/^\d+(?:\.\d+)*$/) {
    iOS = .version(words[1])
  } else {
    throw Refused(
      "gate simulator takes newest or a version (18, 27.2) after the device, not \(words[1]): want gate "
        + simulatorUsage)
  }
  let program = Array(words.dropFirst(3))
  guard program.contains(where: { $0.contains(udidWord) }) else {
    throw Refused(
      "no word of \(program.joined(separator: " ")) holds \(udidWord), so it would run on another simulator than the "
        + "one made for it: write \(udidWord) where it takes the simulator's id")
  }
  if let why = startRefusal(program, environment: [:]) { throw Refused(why) }
  _ = try programOnPath(program[0])
  return (words[0], iOS, program)
}

// MARK: A simulator of a project's own

/// The verbs OneGate alone gives simctl, and what is written in place of each.
private let verbsOfItsOwn = [
  "create": "delete it, as OneGate makes the simulator",
  "clone": "delete it, as OneGate makes the simulator",
  "boot": "delete it, as OneGate's simulator is on",
  "erase": "delete it, as OneGate's simulator is new",
  "shutdown": "delete it, as OneGate deletes the simulator",
  "delete": "delete it, as OneGate deletes the simulator",
]

/// Why a program's words, its variables resolved, are refused: they make, boot or end a simulator, or have xcodebuild
/// pick one.
func simulatorRefusal(_ words: [String]) -> String? {
  let shown = words.joined(separator: " ")
  for case .program(let name, let rest, _) in started(words) {
    if name == "simctl" {
      let verb = rest.first == "--set" ? rest.dropFirst(2).first : rest.first
      if let verb, let fix = verbsOfItsOwn[verb] { return "\(shown): \(fix)\n\(simulatorFix)" }
      if verb == "bootstatus", rest.contains("-b") {
        return "\(shown): write it without -b, which boots one that is off\n\(simulatorFix)"
      }
    }
    if name == "xcodebuild" {
      let destinations = zip(rest, rest.dropFirst()).filter { $0.0 == "-destination" }.map(\.1)
      let picked = destinations.first {
        $0.contains("iOS Simulator") && !$0.contains("id=") && !$0.hasPrefix("generic/")
      }
      if let picked {
        return "\(shown): write id=<the simulator's id> in place of \(picked)\n\(simulatorFix)"
      }
      if destinations.isEmpty, rest.contains("iphonesimulator"),
        rest.contains("test") || rest.contains("test-without-building")
      {
        return "\(shown): add -destination id=<the simulator's id>\n\(simulatorFix)"
      }
    }
  }
  return nil
}

private let simulatorFix =
  "OneGate gives each run a simulator of its own, and deletes it after. In the gate's Swift: "
  + "withSimulator(\"iPhone 17 Pro\", iOS: .newest) { simulator in … simulator.udid … }, the id handed on as a word or, "
  + "to swift test, by environment:. Anywhere else: take the id as a word, and start the program by gate simulator "
  + "\"iPhone 17 Pro\" newest -- <program> … \(udidWord)"

/// Where a file's code makes, boots or ends a simulator, or has xcodebuild pick one by its name, as `line: what: fix`. A
/// program's words may be a list, each in quotes, on one line or more.
func simulatorsOfItsOwn(in text: String, isDocument: Bool = false) -> [String] {
  // a search for a word is done at once, where the expressions below take seconds on a file of some megabytes
  guard ["simctl", "Simulator"].contains(where: text.contains) else { return [] }
  // the words of a program: past xcrun, in quotes, or given to a function of that name
  let verb =
    /(?:\bxcrun[ \t]+(?:-\S+[ \t]+)*simctl|["']simctl["']|\bsimctl(?=\())(?:[,\[(\\]\s*\n|["',\[\]()+ \t]|--set["', \t]+\S+)+(?<verb>create|clone|boot|erase|delete|shutdown)\b/
  let variable = /\bxcrun[ \t]+(?:-\S+[ \t]+)*simctl[ \t]+["']?(?<name>\$[\w${(]+)/
  let boots =
    /(?:\bxcrun[ \t]+(?:-\S+[ \t]+)*simctl|["']simctl["']|\bsimctl\()["', \t\[]+bootstatus\b[^\n;|&]*?[ \t"',]-b\b/
  let named =
    /iOS[\\ ]+Simulator["']?,[^\n]*?\bname=|-destination\b[^\n]*?\bname=[^\n"',]*,[ \t]*platform=iOS[\\ ]+Simulator/
  var found: [(at: String.Index, says: String)] = []
  for match in text.matches(of: verb) {
    let verb = String(match.output.verb)
    found.append((match.range.lowerBound, "simctl \(verb): \(verbsOfItsOwn[verb] ?? "delete it")"))
  }
  for match in text.matches(of: variable) {
    found.append(
      (
        match.range.lowerBound,
        "simctl \(match.output.name): write the verb itself, so that what is done is read here"
      ))
  }
  for match in text.matches(of: boots) {
    found.append(
      (
        match.range.lowerBound,
        "simctl bootstatus -b: write it without -b, which boots one that is off"
      ))
  }
  for match in text.matches(of: named) {
    found.append(
      (match.range.lowerBound, "-destination … name=: write id=<the simulator's id> in its place"))
  }
  return found.filter { isDocument || !isInAComment($0.at, of: text) }
    .sorted { $0.at < $1.at }.map { "\(line(of: $0.at, in: text)): \($0.says)" }
}

/// Whether the place's line is a comment's alone, in any of the languages a repository holds.
private func isInAComment(_ place: String.Index, of text: String) -> Bool {
  let start =
    text[..<place].lastIndex(where: \.isNewline).map(text.index(after:)) ?? text.startIndex
  let before = text[start..<place].drop(while: \.isWhitespace)
  return ["#", "//", "*", "/*"].contains(where: before.hasPrefix)
}

/// A simulator a project makes itself is left on, left behind or shared with another checkout, whose run then erases it
/// or ends its tests: every one is OneGate's. Read in all git lists but documents, whose words run nothing, unless an
/// agent is to follow them.
func refuseSimulatorsOfItsOwn(repository: String) throws {
  let found = try filesWrittenByHand(
    endingIn: [""], repository: repository, inHiddenFoldersToo: true
  )
  .flatMap { file -> [String] in
    let name = (file as NSString).lastPathComponent
    let isDocument = ["md", "markdown", "rst", "txt", "adoc"].contains(
      (name as NSString).pathExtension.lowercased())
    if isDocument, name != "AGENTS.md" { return [] }
    let bytes = try Data(contentsOf: URL(fileURLWithPath: "\(repository)/\(file)"))
    // a picture, a database
    if bytes.contains(0) { return [] }
    return simulatorsOfItsOwn(in: String(decoding: bytes, as: UTF8.self), isDocument: isDocument)
      .map { "\(file):\($0)" }
  }
  if !found.isEmpty {
    throw Refused(
      "\(found.joined(separator: "\n"))\neach place above makes, boots, ends or picks a simulator itself. \(simulatorFix)"
    )
  }
}
