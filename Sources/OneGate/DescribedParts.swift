import Foundation

extension Description {
  /// The parts the gate runs, as `onegate.json` describes them.
  func gateParts() -> [Part] {
    parts.map { part in
      Part(part.name, on: part.onlyOn) { (steps) throws(PartStopped) in
        try DescribedRun(of: part, by: steps).run()
      }
    }
  }
}

extension DescribedPart {
  /// What a step's pass is kept for beside the files it reads: what its entry says, and those it rests on, so a change of
  /// one of them runs it again. Each check of the part stands before every step.
  func says(of step: DescribedEntry) -> String {
    var names: Set<String> = []
    func add(_ entry: DescribedEntry) {
      for other in steps
      where (entry.needs + entry.testedBy).contains(other.name) && !names.contains(other.name) {
        names.insert(other.name)
        add(other)
      }
    }
    add(step)
    let restsOn = checks + steps.filter { names.contains($0.name) }
    return ([step] + restsOn).map(\.does).joined(separator: " on ")
  }
}

/// One part's run. A step that was skipped left nothing for a later one that needs it, so it is run first for that one.
private final class DescribedRun {
  private enum Ended {
    case passed
    case skipped
    case failed
  }

  private let part: DescribedPart
  private let steps: Steps
  private var ended: [String: Ended] = [:]

  init(of part: DescribedPart, by steps: Steps) {
    self.part = part
    self.steps = steps
  }

  func run() throws(PartStopped) {
    for check in part.checks {
      if let system = check.onlyOn, system != .current {
        steps.leave(check.name, to: system)
        continue
      }
      try steps.check(check.name) { try work(of: check) }
    }
    for step in part.steps { try run(step) }
  }

  private func run(_ step: DescribedEntry) throws(PartStopped) {
    let failed = (step.needs + step.testedBy).filter { ended[$0] == .failed }
    // one left to the other system did not fail here, whatever it rests on
    if !failed.isEmpty, step.onlyOn.map({ $0 == .current }) ?? true {
      steps.fail(
        step.name, "not run, as \(failed.joined(separator: " and ")) failed, which it rests on")
      ended[step.name] = .failed
      return
    }
    var began = false
    let passed: Void? = try steps.step(
      step.name, on: step.onlyOn, reads: step.reads, onlyInAll: step.onlyInAll,
      ships: step.ships.map { Shipped($0.files, testedBy: $0.testedBy) },
      written: .inTheDescription(part.says(of: step))
    ) {
      began = true
      try runSkipped(neededBy: step)
      try work(of: step)
    }
    ended[step.name] = passed != nil ? .passed : began ? .failed : .skipped
  }

  private func runSkipped(neededBy step: DescribedEntry) throws {
    for name in step.needs where ended[name] != .passed {
      guard let needed = part.steps.first(where: { $0.name == name }) else { continue }
      if ended[name] == .failed {
        throw Refused("\(name), which it needs, failed, so it did not run")
      }
      steps.say("\(name), which was skipped, runs first, as \(step.name) needs what it leaves")
      do {
        try runSkipped(neededBy: needed)
        try work(of: needed)
      } catch {
        ended[name] = .failed
        throw Refused("\(error)\n\(name), which it needs, failed, so it did not run")
      }
      ended[name] = .passed
    }
  }

  private func work(of entry: DescribedEntry) throws {
    do {
      guard let device = entry.simulator else { return try work(of: entry, udid: nil) }
      try withSimulator(device, iOS: .newest) { try work(of: entry, udid: $0.udid) }
    } catch let refused as Refused {
      let whys = [(entry.name, entry.why), ("the part \(part.name)", part.why)].compactMap {
        of, why in
        why.map { "\n\(descriptionFile) says why \(of) is there: \($0)" }
      }
      guard !whys.isEmpty else { throw refused }
      throw Refused("\(refused)\(whys.joined())", end: refused.end)
    }
  }

  private func work(of entry: DescribedEntry, udid: String?) throws {
    let root = steps.repository
    let holdsFolder = (entry.under + entry.run + entry.environment.values).contains {
      $0.contains("{folder}")
    }
    let folder = holdsFolder ? try steps.folder : ""
    func filled(_ text: String) -> String {
      text.replacing("{folder}", with: folder).replacing("{udid}", with: udid ?? "")
    }
    let words = (entry.under + entry.run).map(filled)
    let before = try entry.leavesUnchanged.map {
      (path: $0, held: try contents(of: "\(root)/\($0)"))
    }
    let (end, output) = try attempt(
      words, in: entry.folder.map { "\(root)/\($0)" } ?? root,
      environment: entry.environment.mapValues(filled),
      stoppingAfter: entry.stopsAfter ?? programBound, orSilentFor: entry.stopsWhenSilent,
      fix: entry.fix)
    try refuse(words, endedWith: end, output: output, of: entry)
    let gone = entry.leavesUnchanged.filter {
      !FileManager.default.fileExists(atPath: "\(root)/\($0)")
    }
    guard gone.isEmpty else {
      throw Refused(
        "\(named(words)) left no \(gone.joined(separator: " ")), which \"\(DescriptionKey.leavesUnchanged.rawValue)\" says it "
          + "writes: \(entry.fix)")
    }
    let changed = try before.filter { try contents(of: "\(root)/\($0.path)") != $0.held }.map(
      \.path)
    guard changed.isEmpty else {
      let shown =
        !isInTheContainer
        ? "git diff -- \(changed.joined(separator: " ")) shows it"
        : "run it in the checkout to have what it writes, as the copy this run is of is deleted"
      throw Refused(
        "\(named(words)) wrote \(changed.joined(separator: " ")) anew, so \(changed.count == 1 ? "it was" : "they were") not as it "
          + "writes \(changed.count == 1 ? "it" : "them") (\(shown)): \(entry.fix)"
      )
    }
    guard let says = entry.says else { return }
    let news = output.split(separator: "\n").filter { $0.hasPrefix(says) }
    for line in news { steps.say("\(entry.name): \(line)") }
    if news.isEmpty { steps.say("\(entry.name): printed no line that starts with \"\(says)\"") }
  }

  private func refuse(
    _ words: [String], endedWith end: End, output: String, of entry: DescribedEntry
  ) throws {
    let wrong: String?
    switch end {
    case .exited(0): wrong = entry.mustFail ? "passed, where it has to fail" : nil
    case .exited: wrong = entry.mustFail ? nil : "ended with \(end)"
    case .signaled: wrong = "ended with \(end)"
    case .stopped: wrong = "ended with \(end) (\"\(DescriptionKey.stopsAfter.rawValue)\")"
    }
    let missing = entry.prints.filter { !output.contains($0) }
    guard wrong != nil || !missing.isEmpty else { return }
    let said = wrong ?? "printed no \(missing.map { "\"\($0)\"" }.joined(separator: " and no "))"
    throw Refused(
      failure(output, why: why(output), said: "\(named(words)) \(said): \(entry.fix)"),
      end: end == .exited(0) ? nil : end)
  }
}

/// What the file holds, or each file of the folder by its path; nothing where none is there, so that one made is a
/// change.
private func contents(of path: String) throws -> [String: Data] {
  guard FileManager.default.fileExists(atPath: path) else { return [:] }
  guard isFolder(path) else { return ["": try Data(contentsOf: URL(fileURLWithPath: path))] }
  var held: [String: Data] = [:]
  for inside in try FileManager.default.subpathsOfDirectory(atPath: path)
  where !isFolder("\(path)/\(inside)") {
    held[inside] = try Data(contentsOf: URL(fileURLWithPath: "\(path)/\(inside)"))
  }
  return held
}

/// As `attempt`, and with `silence` ended too once it printed nothing for that many seconds, its first line waited for as
/// any other.
private func attempt(
  _ words: [String], in folder: String, environment: [String: String], stoppingAfter seconds: Int,
  orSilentFor silence: Int?, fix: String
) throws -> (end: End, text: String) {
  guard let silence else {
    return try attempt(words, in: folder, environment: environment, stoppingAfter: seconds)
  }
  return try inFolder { scratch in
    let output = "\(scratch)/output"
    var program = try Running(
      words, in: folder, environment: environment, output: output, errors: output)
    let began = ContinuousClock.now
    var (size, grew) = (0, began)
    while true {
      switch try program.wait(upTo: min(1, Double(silence) / 4)) {
      case .ended(let end):
        let text = try trimmedText(ofFile: output)
        RunTimer.current?.tests(in: text)
        return (end, text)
      case .running(let still): program = still
      }
      let now = ContinuousClock.now
      let printed = try FileManager.default.attributesOfItem(atPath: output)[.size] as? Int ?? 0
      if printed != size { (size, grew) = (printed, now) }
      if now - began > .seconds(seconds) {
        _ = consume program
        return (.stopped(after: seconds), try trimmedText(ofFile: output))
      }
      if now - grew > .seconds(silence) {
        _ = consume program
        let text = try trimmedText(ofFile: output)
        throw Refused(
          failure(
            text, why: why(text),
            said:
              "\(named(words)) printed nothing for \(silence) s after these lines, so it was ended as hung (where what its "
              + "last line began takes longer, raise \"\(DescriptionKey.stopsWhenSilent.rawValue)\"): \(fix)"
          ))
      }
    }
  }
}
