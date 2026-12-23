import Foundation

/// A simulator made for one piece of work, on and with nothing installed.
package struct Simulator: Sendable {
  /// What `xcodebuild -destination id=…` and `simctl` take.
  package let udid: String
  package let device: String
  /// The version of its iOS, as `27.2`.
  package let iOS: String
}

/// The iOS a simulator runs, of those this Mac has that run its device.
package enum SimulatorIOS: Sendable, Equatable {
  case newest
  /// `18`, the newest of 18's, or `18.4`, that one.
  case version(String)
}

extension Simulator {
  /// What each program of the work is given, by which one that asks for a simulator again is refused.
  var environment: [String: String] { [simulatorVariable: udid] }
}

/// Holds the id of the simulator that the work a program is of was given.
let simulatorVariable = "ONE_GATE_SIMULATOR"

/// Where simulators are told apart and take turns: this machine's, or a test's own.
struct SimulatorPlaces: Sendable {
  /// The folder of the files each held by the process whose simulator has its name.
  let holds: String
  /// The folder of the files of the settled simulators, each held while one is copied or made.
  let settledHolds: String
  /// The file held by the one run whose simulator is at work.
  let turn: String
  /// The seconds between two looks at whether a new one is quiet.
  let pause: Int
  /// The system alone that makes one there, nil where a test's stand-in does on any.
  let onlyOn: GateSystem?

  static let ofThisMachine = SimulatorPlaces(
    holds: "\(NSHomeDirectory())/\(simulatorsFolderInHome)",
    settledHolds: "\(NSHomeDirectory())/\(settledSimulatorsFolderInHome)",
    turn: "\(NSHomeDirectory())/\(locksFolderInHome)/\(simulatorTurn).lock", pause: 10,
    onlyOn: .macOS)
}

/// The name of the lock that simulators take turns by, among the gates' own: it holds a space, which `nameRefusal`
/// refuses in a gate's, so no gate's `<name>.lock` or `<name>.waiting` is ever this file.
let simulatorTurn = "one simulator"

/// Gives the work a simulator of its own, made and booted for it, and deletes it once the work has returned, however it
/// ended: no other run, checkout or project ever has it, and nothing is left on it from a run before. `device` is a name
/// `xcrun simctl list devicetypes` prints. One a killed gate left is deleted by the next work of any gate's. One is at
/// work at a time on a machine, and the others wait for it to be deleted.
package func withSimulator<Result>(
  _ device: String, iOS: SimulatorIOS, say: (Line) -> Void = say,
  _ work: (Simulator) throws -> Result
) throws -> Result {
  try withSimulator(device, iOS: iOS, in: .ofThisMachine, say: say, work)
}

func withSimulator<Result>(
  _ device: String, iOS: SimulatorIOS, in places: SimulatorPlaces, say: (Line) -> Void,
  _ work: (Simulator) throws -> Result
) throws -> Result {
  if let only = places.onlyOn, only != .current {
    throw Refused(
      "a simulator of \(device) is made on macOS alone, where Xcode is: run this there, and give the part or the step "
        + "that needs it \"only-on\": \"macOS\" in \(descriptionFile)")
  }
  if let given = environmentOfTheGate[simulatorVariable] {
    throw Refused(
      "this runs in work that has the simulator \(given) already, as \(simulatorVariable) says, and one is at work at a "
        + "time on a Mac, so a second would wait for ever for the work that asks for it: use the one the work was given, "
        + "whose id \(udidWord) stands for in the step's words and in those after -- of one-gate simulator, and start "
        + "no one-gate simulator inside. Work that needs another simulator is a step of its own")
  }
  guard try attempt(["xcrun", "--find", "simctl"]).end == .exited(0) else {
    try refuseIfInterrupted()
    throw Refused(
      "this Mac's developer folder has no simctl, as the command line tools alone have none: install Xcode, then run "
        + "sudo xcode-select -s /Applications/Xcode.app")
  }
  // before the wait, as a device or an iOS this Mac has not is refused at once
  let runtimes = try deviceTool(["list", "runtimes", "-j"], say: say)
  let chosen = try simulatorChosen(device, iOS: iOS, runtimes: Data(runtimes.utf8))
  try FileManager.default.createDirectory(
    atPath: (places.turn as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
  // before what a killed gate left on is deleted, and until this one's own is, or could not be
  return try whileHolding(places.turn, what: "this Mac's turn for an iOS simulator", say: say) {
    try withSimulatorInItsTurn(device, chosen, in: places, say: say, work)
  }
}

private func withSimulatorInItsTurn<Result>(
  _ device: String, _ chosen: (device: String, runtime: String, version: String),
  in places: SimulatorPlaces, say: (Line) -> Void, _ work: (Simulator) throws -> Result
) throws -> Result {
  let holds = places.holds
  try FileManager.default.createDirectory(atPath: holds, withIntermediateDirectories: true)
  deleteAbandoned(heldIn: holds, say: say)
  let began = ContinuousClock.now
  let name = simulatorName(
    of: FileManager.default.currentDirectoryPath, project: try projectName())
  guard let hold = try SimulatorHold("\(holds)/\(name)") else {
    throw Refused("\(holds)/\(name), made for this run alone, is held by another: run it again")
  }
  defer { hold.release() }
  let result: Result
  do {
    let udid = try during("the making of a simulator of \(device)") {
      try booted(
        copyOfASettled(
          device, chosen, named: name, hold: hold, settledHeldIn: places.settledHolds,
          pause: places.pause, say: say),
        say: say)
    }
    say(
      .passed(
        "simulator: made \(name), \(device) on iOS \(chosen.version) (\(udid)), on after \(seconds(since: began))s"
      ))
    try refuseIfInterrupted()
    do {
      result = try work(Simulator(udid: udid, device: device, iOS: chosen.version))
    } catch {
      try sayWhetherItIsOff(udid, named: name, say: say)
      throw error
    }
    try sayWhetherItIsOff(udid, named: name, say: say)
  } catch {
    // said as it happens, as what a signal ended says no error
    if let left = delete(name, .held(hold), say: say) { throw Refused("\(error)\n\(left)") }
    throw error
  }
  if let left = delete(name, .held(hold), say: say) {
    throw Refused("the work on the simulator had ended, and no error of it is this: \(left)")
  }
  try refuseIfInterrupted()
  return result
}

/// Boots it and answers its id once the system is up, so that the work's first launch meets no boot, and simctl lists it
/// as booted: `bootstatus -b` once answered after 10 s for a new one on a Mac where 111 s was usual, and simctl held it
/// as off when the work came to install on it.
private func booted(_ udid: String, say: (Line) -> Void) throws -> String {
  try deviceTool(["bootstatus", udid, "-b"], say: say)
  let state = try stateOf(udid, say: say)
  guard state == simulatorOn else {
    throw Refused(
      "simctl bootstatus -b answered that \(udid) is up, and simctl lists it as \(state)")
  }
  return udid
}

private let simulatorOn = "Booted"

private func stateOf(_ udid: String, say: (Line) -> Void) throws -> String {
  try listedSimulators(say: say).first { $0.udid == udid }?.state ?? "not there"
}

/// One the work ended with off is said, as what failed in the work may be that it was off. It throws for a signal alone,
/// after which it is not looked for.
private func sayWhetherItIsOff(_ udid: String, named name: String, say: (Line) -> Void) throws {
  do {
    let state = try stateOf(udid, say: say)
    if state != simulatorOn {
      say(
        .failed(
          "simulator: \(name) was \(state) when the work ended, so the work may have met it off"))
    }
  } catch {
    try refuseIfInterrupted()
    say(.failed("simulator: whether \(name) was on when the work ended is not known: \(error)"))
  }
}

/// Copies the one simulator of its device and iOS that is kept, off: a new one does some 400 CPU seconds of work of its
/// own in the two minutes after its first boot, its touches seconds late meanwhile, and a copy of one that has done it a
/// quarter of that. The first run to need it makes it, the others waiting for their turn.
private func copyOfASettled(
  _ device: String, _ chosen: (device: String, runtime: String, version: String),
  named name: String, hold: SimulatorHold, settledHeldIn holds: String, pause: Int,
  say: (Line) -> Void
) throws -> String {
  let settled = "\(settledSimulatorPrefix)\(device) \(chosen.version)"
  try FileManager.default.createDirectory(atPath: holds, withIntermediateDirectories: true)
  try deleteHalfMade(heldIn: holds, say: say)
  let settledHold = try holdOfTheSettled("\(holds)/\(settled)")
  defer { settledHold.release() }
  let kept =
    try keptAsItWasLeft(settled, chosen, hold: settledHold, say: say)
    ?? makeASettled(device, chosen, named: settled, hold: settledHold, pause: pause, say: say)
  do {
    return try made(name, by: ["clone", kept, name], under: hold, say: say)
  } catch {
    try refuseIfInterrupted()
    // seen once on a Mac at a load of 700: "device remained in Creating state"
    say(.failed("simulator: \(settled) is not copied, so it is tried once more: \(error)"))
    try deleteOrRefuse(name, say: say)
  }
  do {
    return try made(name, by: ["clone", kept, name], under: hold, say: say)
  } catch {
    try refuseIfInterrupted()
    say(
      .failed(
        "simulator: \(settled) is not copied the second time: this run has a new one, slow for its first minutes, and "
          + "the next run makes \(settled) again: \(error)"))
    try deleteOrRefuse(name, say: say)
    try deleteOrRefuse(settled, say: say)
    return try made(
      name, by: ["create", name, chosen.device, chosen.runtime], under: hold, say: say)
  }
}

private let halfMadeSuffix = " being made"

/// The kept one's udid, or nil when there is none or it is not as OneGate left it: one that a person booted holds what
/// they did on it, and is deleted.
private func keptAsItWasLeft(
  _ settled: String, _ chosen: (device: String, runtime: String, version: String),
  hold: SimulatorHold, say: (Line) -> Void
) throws -> String? {
  let there = try listedSimulators(say: say).filter { $0.name == settled }
  guard let kept = there.first else { return nil }
  if there.count == 1, kept.runtime == chosen.runtime, kept.deviceTypeIdentifier == chosen.device,
    kept.isAvailable, kept.state == simulatorOff, let used = kept.lastUsedAt, used == hold.text
  {
    return kept.udid
  }
  say(
    .passed(
      "simulator: \(settled) is deleted and made again, as it is not as it was left: \(there.count) of that name, the "
        + "first \(kept.state), \(kept.isAvailable ? "" : "not ")available, last booted \(kept.lastUsedAt ?? "never"), "
        + "and by OneGate \(hold.text.isEmpty ? "at no time it noted" : hold.text)"))
  try deleteOrRefuse(settled, say: say)
  return nil
}

/// Those that killed gates left while they made one, of any device and iOS.
private func deleteHalfMade(heldIn holds: String, say: (Line) -> Void) throws {
  let half = Set(try listedSimulators(say: say).map(\.name)).filter {
    $0.hasPrefix(settledSimulatorPrefix) && $0.hasSuffix(halfMadeSuffix)
  }
  for name in half.sorted() where !isInterrupted {
    // one held is being made by a running gate
    guard let hold = try SimulatorHold("\(holds)/\(name.dropLast(halfMadeSuffix.count))") else {
      continue
    }
    _ = delete(name, .unheld(mayCome: false), why: ", which is of a gate that has ended", say: say)
    hold.release()
  }
}

/// One try: each run that holds this file has the Mac's turn, lets the file go before the turn, and the kernel lets both
/// go of one that was killed. Where another holds it, two runs have a turn at once, as once the turn's file was deleted
/// while a run held it, and to wait would let them go on so.
private func holdOfTheSettled(_ path: String) throws -> SimulatorHold {
  guard let hold = try SimulatorHold(path) else {
    throw Refused(
      "\(path) is held by another process, though this run has this Mac's turn for an iOS simulator, as where the turn's "
        + "file was deleted while that process held it: \(typedInAShell(["lsof", path])) names the process; run this again once it has ended"
    )
  }
  return hold
}

/// It has its name once it is settled, so one that a killed gate left half made is never copied.
private func makeASettled(
  _ device: String, _ chosen: (device: String, runtime: String, version: String),
  named settled: String, hold: SimulatorHold, pause: Int, say: (Line) -> Void
) throws -> String {
  let making = settled + halfMadeSuffix
  try deleteOrRefuse(making, say: say)
  let began = ContinuousClock.now
  say(
    .passed(
      "simulator: makes \(settled), which this Mac keeps and each run copies: once, for some minutes"
    ))
  do {
    let udid = try booted(
      made(making, by: ["create", making, chosen.device, chosen.runtime], under: hold, say: say),
      say: say)
    let quiet = try waitUntilQuiet(udid, pause: pause)
    try deviceTool(["shutdown", udid], say: say)
    let off = try waitUntilOff(udid, say: say)
    // Xcode 27.2's known issue 188407822: these files' permissions fail a copy, and Apple's way round is to delete them
    try run(
      ["find", off.dataPath, "-name", "*.sb-????????-??????", "-delete"], output: .ofThisProcess,
      errors: .ofThisProcess)
    try hold.write(off.lastUsedAt ?? "")
    try deviceTool(["rename", udid, settled], say: say)
    say(
      .passed(
        "simulator: made \(settled) (\(udid)) in \(seconds(since: began))s, "
          + (quiet ? "quiet by then" : "still at work when no longer waited for")))
    return udid
  } catch {
    if let left = delete(making, .unheld(mayCome: hold.unanswered > 0), say: say) {
      throw Refused("\(error)\n\(left)")
    }
    throw error
  }
}

/// It is off a while after `shutdown` has answered, and only one that is off is copied.
private func waitUntilOff(_ udid: String, say: (Line) -> Void) throws -> ListedSimulator {
  for _ in 0..<60 {
    if let it = try listedSimulators(say: say).first(where: { $0.udid == udid }),
      it.state == simulatorOff
    {
      return it
    }
    sleep(1)
  }
  throw Refused("the simulator \(udid) is not off a minute after simctl shutdown")
}

/// Whether its processes came to use under half a CPU second a second, twice in a row, within 60 looks: one first
/// booted uses four to seven, one long on a tenth.
private func waitUntilQuiet(_ udid: String, pause: Int) throws -> Bool {
  var last = try cpuSecondsUsed(by: udid)
  var quietLooks = 0
  for _ in 0..<60 {
    for _ in 0..<pause {
      try refuseIfInterrupted()
      sleep(1)
    }
    let now = try cpuSecondsUsed(by: udid)
    quietLooks = now - last <= Double(pause) / 2 ? quietLooks + 1 : 0
    if quietLooks == 2 { return true }
    last = now
  }
  return false
}

private func cpuSecondsUsed(by udid: String) throws -> Double {
  let listed = try answer(["ps", "-axww", "-o", "pid=,ppid=,time=,command="])
  guard let used = cpuSecondsUsed(by: udid, listed: listed) else {
    throw Refused(
      "the simulator \(udid) went off while it was waited for: no launchd_sim of it runs")
  }
  return used
}

/// The CPU seconds of the simulator's launchd_sim and all it started that still runs, by a list of every process's id,
/// parent's id, CPU time and words; nil when it has none.
func cpuSecondsUsed(by udid: String, listed: String) -> Double? {
  var children: [Substring: [Substring]] = [:]
  var used: [Substring: Double] = [:]
  var root: Substring?
  for line in listed.split(separator: "\n") {
    let words = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
    guard words.count == 4 else { continue }
    children[words[1], default: []].append(words[0])
    used[words[0]] = words[2].split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) }
    if words[3].contains("launchd_sim"), words[3].contains(udid) { root = words[0] }
  }
  guard let root else { return nil }
  var sum = 0.0
  var left = [root]
  while let next = left.popLast() {
    sum += used[next] ?? 0
    left += children[next] ?? []
  }
  return sum
}

/// Longer than a first boot on a busy Mac, 24 s, and shorter than the hour a program is given.
private let deviceToolBound = 600

/// A copy of one that is off takes seconds; one that Apple's service is deadlocked over never ends.
private let cloneBound = 180

/// Seconds a deletion is given, as a service that is stuck over one simulator answers neither its shutdown nor its
/// deletion, and the gates of every repository that takes turns on this Mac wait meanwhile.
struct DeletionBounds {
  /// For each list of the simulators, which takes a second or two on a Mac at rest: where each try's fails, the run is
  /// refused though all its tests passed, so a busy one is given as long as for an act.
  var list = 120
  /// For each shutdown and each delete, which take seconds.
  var act = 120
  /// After which none is begun.
  var whole = 240
}

/// After which a wait for simctl is said, as a service that answers no more was waited for without a word.
private let secondsUnsaid = 30

/// simctl given the words; a wait past `secondsUnsaid` is said by `say`, the caller's, as `one-gate simulator` keeps its
/// standard output for the program it runs. `started` is called once simctl was started, and not where it was not.
@discardableResult
private func deviceTool(
  _ words: [String], stoppingAfter given: Int? = nil, atASignal: AtASignal = .endsAsWork,
  started: () -> Void = {}, say: (Line) -> Void
) throws -> String {
  try inFolder { scratch in
    let output = "\(scratch)/output"
    let errors = "\(scratch)/errors"
    let all = ["xcrun", "simctl"] + words
    let bound = given ?? (words.first == "clone" ? cloneBound : deviceToolBound)
    let unsaid = min(secondsUnsaid, bound)
    let running = try Running(
      starting: all, output: .file(output), errors: .file(errors), atASignal: atASignal)
    started()
    let end: End
    var mayStillRun = ""
    switch try running.wait(upTo: Double(unsaid)) {
    case .ended(let ended): end = ended
    case .running(let still):
      say(
        .passed(
          "simulator: \(all.joined(separator: " ")) has run for \(unsaid)s and is waited for, at most \(bound)s"
        ))
      // stopped at the bound said above, counted from the start, not from this second wait
      let (rest, refused) = try still.waitTellingWhatMayStillRun(stoppingAfter: bound - unsaid)
      end = if case .stopped = rest { .stopped(after: bound) } else { rest }
      if let refused {
        mayStillRun = "\nof its second wait, after the first of \(unsaid)s: \(refused)"
      }
    }
    guard end == .exited(0) else {
      let hung =
        if case .stopped = end {
          ": \(whySimctlHangs(atASignal: atASignal, say: say))"
        } else { "" }
      // how it ended is told also where no file is left to open its words with
      let wrote: String
      do { wrote = try trimmedText(ofFile: errors) } catch {
        wrote = "what simctl wrote as its errors cannot be read: \(error)"
      }
      throw Refused(
        "\(wrote)\n\(all.joined(separator: " ")) ended with \(end)\(hung)\(mayStillRun)", end: end)
    }
    return try printed(by: all, to: output, whichEndedWith: end)
  }
}

/// The id of the simulator of the name that simctl, given the words, has Apple's service make: one that may still come
/// where simctl gave no answer.
private func made(
  _ name: String, by words: [String], under hold: SimulatorHold, say: (Line) -> Void
) throws -> String {
  try hold.asking(for: name, say: say) { asked in
    try deviceTool(words, started: asked, say: say)
  }
}

/// Whether simctl, once asked to have a simulator made, answered by the way it ended: an exit status is an answer. Of one
/// that is not 0 it is believed that Apple's service makes no simulator after it, so that try is none of those with no
/// answer; but it may have left one half made by then ("device remained in Creating state"), of the same name, so the
/// try counts among those that asked: a simulator seen later may be that one, and not the one still to come. One ended by
/// a signal or at its bound gave no answer, nor did one whose end is not known, as where a signal to the gate ended it:
/// Apple's service may go on with what it was asked.
func isAnAnswer(_ end: End?) -> Bool {
  switch end {
  case .exited: true
  case .signaled, .stopped, nil: false
  }
}

private struct ListedSimulator {
  let name: String
  let udid: String
  let runtime: String
  let deviceTypeIdentifier: String
  let state: String
  let isAvailable: Bool
  /// When it was last booted.
  let lastUsedAt: String?
  let dataPath: String
}

private let simulatorOff = "Shutdown"

private func listedSimulators(
  stoppingAfter bound: Int? = nil, atASignal: AtASignal = .endsAsWork, say: (Line) -> Void
) throws -> [ListedSimulator] {
  struct Listed: Decodable {
    struct Device: Decodable {
      let name: String
      let udid: String
      let deviceTypeIdentifier: String?
      let state: String
      let isAvailable: Bool
      let lastUsedAt: String?
      let dataPath: String
    }
    let devices: [String: [Device]]
  }
  let listed = try deviceTool(
    ["list", "devices", "-j"], stoppingAfter: bound, atASignal: atASignal, say: say)
  return try JSONDecoder().decode(Listed.self, from: Data(listed.utf8)).devices.flatMap {
    runtime, devices in
    devices.map {
      ListedSimulator(
        name: $0.name, udid: $0.udid, runtime: runtime,
        deviceTypeIdentifier: $0.deviceTypeIdentifier ?? "", state: $0.state,
        isAvailable: $0.isAvailable,
        lastUsedAt: $0.lastUsedAt, dataPath: $0.dataPath)
    }
  }
}

/// Deletes the simulators of the name, as a signal may have ended what made one before it printed an id, and looks again
/// until they are gone, as one just made or ended is for some seconds in a state that refuses. Each try that failed is
/// said. A deletion begun before a signal is done to its end after it, whoever asked for it, so each start here is the
/// cleanup's, and ended by its bound alone where it hangs.
func deleteAll(
  named name: String, bounds: DeletionBounds = DeletionBounds(), say: (Line) -> Void
) -> (wereThere: Bool, left: String?) {
  let began = ContinuousClock.now
  let tries = 6
  var last = "it is still listed"
  var wereThere = false
  for attempt in 0..<tries {
    if attempt > 0, began.duration(to: .now) >= .seconds(bounds.whole) {
      last += "\nno further try is made, as \(attempt) took \(seconds(since: began))s"
      break
    }
    if attempt > 1 { sleep(1) }
    do {
      let there = try listedSimulators(
        stoppingAfter: bounds.list, atASignal: .runsAsCleanup, say: say
      )
      .filter { $0.name == name }
      if there.isEmpty { return (wereThere, nil) }
      wereThere = true
      for one in there {
        // refused of one that is off already, as one whose boot failed is
        _ = try? deviceTool(
          ["shutdown", one.udid], stoppingAfter: bounds.act, atASignal: .runsAsCleanup,
          say: say)
        try deviceTool(
          ["delete", one.udid], stoppingAfter: bounds.act, atASignal: .runsAsCleanup, say: say)
      }
    } catch {
      last = "\(error)"
      say(.failed("simulator: try \(attempt + 1) of \(tries) to delete \(name) failed: \(last)"))
    }
  }
  return (wereThere, "the simulator \(name) is left, for the next run on one to delete: \(last)")
}

private func deleteOrRefuse(_ name: String, say: (Line) -> Void) throws {
  // before the deletion, which goes on after a signal once it is begun, and after it, as it throws for none
  try refuseIfInterrupted()
  if let left = deleteAll(named: name, say: say).left { throw Refused(left) }
  try refuseIfInterrupted()
}

/// How a later run finds the simulators of a name that `delete` is given, and whether one may come yet.
private enum NameToDelete {
  /// By the hold of that name, which knows what was asked for.
  case held(SimulatorHold)
  /// By the name itself, asked for once at the most: `mayCome` where that had no answer.
  case unheld(mayCome: Bool)
}

/// What stays is said, and answered, its hold kept for the next gate to find. One that may come yet is said too.
private func delete(
  _ name: String, _ kind: NameToDelete, why abandoned: String = "", say: (Line) -> Void
) -> String? {
  let hold: SimulatorHold?
  let mayCome: Bool
  switch kind {
  case .held(let its): (hold, mayCome) = (its, its.unanswered > 0)
  case .unheld(let itMay): (hold, mayCome) = (nil, itMay)
  }
  var (wasThere, left) = deleteAll(named: name, say: say)
  // the service may end the making that a signal took simctl from
  for _ in 0..<5 where isInterrupted && !wasThere && left == nil && mayCome {
    sleep(1)
    (wasThere, left) = deleteAll(named: name, say: say)
  }
  if let left {
    say(.failed("simulator: \(left)"))
    tellOfTheEnd(left: left)
    return left
  }
  // simctl asks a service to make one, which may end it after a signal ended simctl: a hold whose simulator was not seen
  // stays for the next gates to look again, until no run looks any more. One that was seen is the one asked for, but
  // where more than one try asked it may be another's than the one with no answer
  let oneMayCome = mayCome && (!wasThere || (hold?.asks ?? 1) > 1)
  let isOver = hold.map { $0.age > Double(deviceToolBound) } ?? false
  if let hold, isOver || (wasThere && !oneMayCome) { hold.forget() }
  if wasThere {
    say(.passed("simulator: deleted \(name)\(abandoned)"))
    tellOfTheEnd(deleted: "the simulator \(name)")
  }
  if oneMayCome {
    let one =
      "\(wasThere ? "another" : "the") simulator \(name), if Apple's service still makes it: simctl gave no answer "
      + "when asked for it, "
      + (wasThere
        ? "the one deleted may be another try's, and "
        : "it was not there when last looked for, and ")
      + (isOver
        ? "no run looks for it any more, as that was more than \(deviceToolBound) s ago: where xcrun simctl list devices "
          + "shows it, delete it by its id"
        : "the first run on a simulator on this Mac that finds it deletes it")
    say(.failed("simulator: may be left: \(one)"))
    tellOfTheEnd(left: one)
  }
  return nil
}

private func deleteAbandoned(heldIn holds: String, say: (Line) -> Void) {
  let names = (try? FileManager.default.contentsOfDirectory(atPath: holds)) ?? []
  for name in names.sorted() where !isInterrupted {
    // one held is a running gate's
    guard let hold = try? SimulatorHold("\(holds)/\(name)") else { continue }
    _ = delete(name, .held(hold), why: ", which is of a gate that has ended", say: say)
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

  /// What the holder wrote in it, to be read by the next.
  var text: String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }

  /// In its place and not by a new file, as the lock is the file's.
  func write(_ text: String) throws {
    let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
    try file.truncate(atOffset: 0)
    try file.write(contentsOf: Data(text.utf8))
  }

  /// The tries that asked simctl for its simulator, each by the one name.
  private(set) var asks = 0
  /// Those of them that had no answer: Apple's service may make the simulator of each yet.
  private(set) var unanswered = 0

  /// Has its simulator made by `make`, which asks simctl for it and calls `asked` once simctl was started: a start that a
  /// signal or a missing simctl refused asked for nothing. Its age counts from the ask, as what came before (the making
  /// of the settled one) may have taken longer than one whose simulator is not seen is kept, and where simctl ended with
  /// no answer from then, as simctl's own bound is as long.
  func asking(
    for name: String, say: (Line) -> Void, _ make: (_ asked: () -> Void) throws -> String
  ) throws -> String {
    renew(for: name, say: say)
    let asksBefore = asks
    do {
      return try make { asks += 1 }
    } catch {
      if asks > asksBefore, !isAnAnswer((error as? Refused)?.end) {
        unanswered += 1
        renew(for: name, say: say)
      }
      throw error
    }
  }

  /// By the open file and not its path, as the folder may be cleared meanwhile. One that fails is said and no more: it is
  /// no failure of the making.
  private func renew(for name: String, say: (Line) -> Void) {
    guard futimens(descriptor, nil) != 0 else { return }
    let why = unsafe String(cString: strerror(errno))
    say(
      .failed(
        "simulator: the time of the hold \(path) is not set (\(why)), so a simulator \(name) that comes late may be "
          + "looked for no longer: where xcrun simctl list devices shows it after this run, delete it by its id"
      ))
  }

  /// The seconds since it was made, renewed or written.
  var age: Double {
    let attributes = try? FileManager.default.attributesOfItem(atPath: path)
    return (attributes?[.modificationDate] as? Date).map { Date().timeIntervalSince($0) } ?? 0
  }

  func release() { close(descriptor) }
}

/// The name of the repository's main checkout, whose worktrees share its git folder.
private func projectName() throws -> String {
  let common = try answer(git(["rev-parse", "--path-format=absolute", "--git-common-dir"]))
  let folder = URL(fileURLWithPath: common)
  return (folder.lastPathComponent == ".git" ? folder.deletingLastPathComponent() : folder)
    .lastPathComponent
}

/// `one-gate-<project>-<checkout folder>-<eight digits of its own>`: whose it is, for who reads a list of them.
func simulatorName(of checkout: String, project: String) -> String {
  "one-gate-\(project)-\((checkout as NSString).lastPathComponent)-\(UUID().uuidString.prefix(8))"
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

let simulatorWords =
  "<device> <newest|version> -- <program> <words, one holding \(udidWord)>"

/// `one-gate simulator "iPhone 17 Pro" newest -- make -C ios test SIM={udid}`: a program (npm, make, a script, a
/// run by hand) is given a simulator as a part's work is. Answers the program's status, or 128 and the number
/// of the signal that ended it, as a shell does.
func runOnASimulator(_ words: [String], say: (Line) -> Void) throws -> Int32 {
  let (device, iOS, program) = try simulatorAsked(by: words)
  return try runOnASimulator(device, iOS: iOS, program, in: .ofThisMachine, say: say)
}

func runOnASimulator(
  _ device: String, iOS: SimulatorIOS, _ program: [String], in places: SimulatorPlaces,
  say: (Line) -> Void
) throws -> Int32 {
  // kept beside what is returned, as the deletion that follows may fail
  var ended: End?
  let end: End
  do {
    end = try withSimulator(device, iOS: iOS, in: places, say: say) { simulator in
      let words = program.map { $0.replacingOccurrences(of: udidWord, with: simulator.udid) }
      let end = try during("the program \(named(words))") {
        try Running(
          words, environment: .ofThisProcess(adding: simulator.environment),
          output: .ofThisProcess, errors: .ofThisProcess
        ).wait()
      }
      ended = end
      return end
    }
  } catch {
    try refuseIfInterrupted()
    guard let ended else { throw error }
    throw Refused("\(named(program)) had ended with \(ended) before this: \(error)")
  }
  switch end {
  case .exited(let status): return status
  case .signaled(let signal): return 128 + signal
  case .stopped(let seconds):
    throw Refused(
      "\(program.joined(separator: " ")) ran for \(seconds) s and was ended, with all it started: one-gate simulator gives "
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
    throw Refused("\(found ?? "no -- among its words"): want \(usage(of: "simulator"))")
  }
  let iOS: SimulatorIOS
  if words[1] == "newest" {
    iOS = .newest
  } else if words[1].contains(/^\d+(?:\.\d+)*$/) {
    iOS = .version(words[1])
  } else {
    throw Refused(
      "one-gate simulator takes newest or a version (18, 27.2) after the device, not \(words[1]): want "
        + usage(of: "simulator"))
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

/// The verbs OneGate alone gives simctl, and what is written in place of each: the one list both a program's words and a
/// file's lines are read by.
let verbsOfItsOwn = [
  "create": "delete it, as OneGate makes the simulator",
  "clone": "delete it, as OneGate makes the simulator",
  "boot": "delete it, as OneGate's simulator is on",
  "erase": "delete it, as OneGate's simulator is new",
  "shutdown": "delete it, as OneGate deletes the simulator",
  "delete": "delete it, as OneGate deletes the simulator",
]

/// What is written in place of simctl given these words (past its name), nil when they make, boot and end no simulator.
private func simctlFix(_ rest: ArraySlice<String>) -> String? {
  let verb = rest.first == "--set" ? rest.dropFirst(2).first : rest.first
  if let verb, let fix = verbsOfItsOwn[verb] { return fix }
  if verb == "bootstatus", rest.contains("-b") {
    return "write it without -b, which boots one that is off"
  }
  return nil
}

/// Why a program's words, its variables resolved, are refused: they make, boot or end a simulator, or have xcodebuild
/// pick one. A shell's line is read by its words, as the line's other refusals read it.
func simulatorRefusal(_ words: [String]) -> String? {
  let shown = words.joined(separator: " ")
  for each in started(words) {
    guard case .program(let name, let rest, _) = each else {
      guard case .command(let line) = each else { continue }
      let named = programsNamed(in: line)
      for (at, word) in named.enumerated() where word == "simctl" {
        if let fix = simctlFix(named[(at + 1)...]) { return "\(shown): \(fix)\n\(simulatorFix)" }
      }
      continue
    }
    if name == "simctl", let fix = simctlFix(rest[...]) {
      return "\(shown): \(fix)\n\(simulatorFix)"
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

private var simulatorFix: String {
  let own = "OneGate gives each run a simulator of its own, and deletes it after. "
  return own
    + "In \(descriptionFile): \(DescriptionKey.simulator.example) beside the entry's words, which hold its id as "
    + "\(udidWord). Anywhere else: take the id as a word, and start the program by one-gate simulator "
    + "\"iPhone 17 Pro\" newest -- <program> … \(udidWord)"
}

/// Where a file's code makes, boots or ends a simulator, or has xcodebuild pick one by its name, as `line: what: fix`. A
/// program's words may be a list, each in quotes, on one line or more.
func simulatorsOfItsOwn(in text: String, isDocument: Bool = false) -> [String] {
  // a search for a word is done at once, where the expressions below take seconds on a file of some megabytes
  guard ["simctl", "Simulator"].contains(where: text.contains) else { return [] }
  // the words of a program: past xcrun, in quotes, or given to a function of that name
  let verb =
    /(?:\bxcrun[ \t]+(?:-\S+[ \t]+)*simctl|["']simctl["']|\bsimctl(?=\())(?:[,\[(\\]\s*\n|["',\[\]()+ \t]|--set["', \t]+\S+)+(?<verb>\w+)\b/
  let variable = /\bxcrun[ \t]+(?:-\S+[ \t]+)*simctl[ \t]+["']?(?<name>\$[\w${(]+)/
  let boots =
    /(?:\bxcrun[ \t]+(?:-\S+[ \t]+)*simctl|["']simctl["']|\bsimctl\()["', \t\[]+bootstatus\b[^\n;|&]*?[ \t"',]-b\b/
  let named =
    /iOS[\\ ]+Simulator["']?,[^\n]*?\bname=|-destination\b[^\n]*?\bname=[^\n"',]*,[ \t]*platform=iOS[\\ ]+Simulator/
  var found: [(at: String.Index, says: String)] = []
  // the verb is any word, and verbsOfItsOwn alone says which are refused
  for match in text.matches(of: verb) {
    let verb = String(match.output.verb)
    guard let fix = verbsOfItsOwn[verb] else { continue }
    found.append((match.range.lowerBound, "simctl \(verb): \(fix)"))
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
/// agent is to follow them. `keepers` are the files that keep the machine's own simulators; one that holds nothing this
/// refuses is refused, as the list would hide what is written into it later.
func refuseSimulatorsOfItsOwn(
  repository: String, frozen: Set<String>, keepers: [String] = []
) throws {
  func simulators(in file: String) throws -> [String] {
    let name = (file as NSString).lastPathComponent
    let isDocument = ["md", "markdown", "rst", "txt", "adoc"].contains(
      (name as NSString).pathExtension.lowercased())
    if isDocument, name != "AGENTS.md" { return [] }
    let bytes = try OneGate.bytes(ofFile: "\(repository)/\(file)")
    // a picture, a database
    if bytes.contains(0) { return [] }
    return simulatorsOfItsOwn(in: String(decoding: bytes, as: UTF8.self), isDocument: isDocument)
      .map { "\(file):\($0)" }
  }
  let files = try filesWrittenByHand(
    endingIn: [""], repository: repository, frozen: frozen, inHiddenFoldersToo: true)
  let idle = try keepers.filter { try !files.contains($0) || simulators(in: $0).isEmpty }
  if !idle.isEmpty {
    throw Refused(
      "\(said(.simulatorKeepers)) names \(idle.joined(separator: ", ")), which is no file of the repository or makes, "
        + "boots, ends or picks no simulator: delete it from the list, or write its path from the root"
    )
  }
  let found = try files.filter { !keepers.contains($0) }.flatMap(simulators)
  if !found.isEmpty {
    throw Refused(
      "\(found.joined(separator: "\n"))\neach place above makes, boots, ends or picks a simulator itself. \(simulatorFix)"
    )
  }
}
