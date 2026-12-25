import Foundation

/// A run of some of the gate, for work under way: `one-gate test <part>...` of the parts named, and
/// `one-gate test --step <part>/<step> [--filter <text>]` of one step, of a `swift-test` the tests alone whose names hold
/// the text. Each step runs whatever passed, on this machine and in no container, and no pass is recorded.
struct RunByHand {
  static let step = "--step"
  static let here = "--here"
  static let ofParts = "<part>..."
  static let ofAStep = "\(step) <part>/<step> [\(filterOfARunByHand) <text>]"

  let described: Description
  private let whole: Description
  let what: String
  private let words: [String]
  /// The entries left out that test the program the step runs.
  private var testers: [String] = []
  /// The other parts that run on this system, whose checks may build what a step here takes.
  private var partsLeftOut: [String] {
    whole.parts.filter { part in
      (part.onlyOn ?? .current) == .current && !described.parts.contains { $0.name == part.name }
    }.map(\.name)
  }
  /// Nil where the run has every part of this system.
  private var saidOfThePartsLeftOut: String? {
    if partsLeftOut.isEmpty { return nil }
    let (parts, its) = partsLeftOut.count == 1 ? ("the part", "its") : ("the parts", "their")
    return "not run: \(parts) \(partsLeftOut.joined(separator: ", ")), with \(its) checks"
  }

  /// Nil where the words ask for the gate's own run.
  init?(asked words: [String], of description: Description) throws(Refused) {
    guard words.first == "test" else { return nil }
    let rest = Array(words.dropFirst())
    guard
      rest.contains(where: { !$0.hasPrefix("--") || [Self.step, filterOfARunByHand].contains($0) })
    else { return nil }
    self.words = words
    let systems = "\(GateSystem.current.described)"
    guard description.systems.contains(.current) else {
      throw Refused(
        "\(descriptionFile) has no \(systems) among its \"\(DescriptionKey.systems.rawValue)\", so nothing of it runs here"
      )
    }
    var described = description
    whole = description
    guard rest.contains(where: { $0.hasPrefix("--") }) else {
      for name in rest {
        guard let part = description.parts.first(where: { $0.name == name }) else {
          throw Refused(
            "\(descriptionFile) has no part \(name): name one of "
              + description.parts.map(\.name).joined(separator: ", "))
        }
        if let only = part.onlyOn, only != .current {
          throw Refused("the part \(name) runs on \(only.described) alone, and this is \(systems)")
        }
      }
      described.parts = description.parts.filter { rest.contains($0.name) }
      (self.described, what) = (described, rest.joined(separator: " "))
      return
    }
    guard rest.count == 2 || rest.count == 4, rest[0] == Self.step,
      rest.count == 2 || rest[2] == filterOfARunByHand, !rest[rest.count - 1].isEmpty
    else {
      throw Refused(
        "one-gate test takes the parts to run, or \(Self.step) <part>/<step> and after it \(filterOfARunByHand) <text>, or --all "
          + "and its own, and was given \(rest.joined(separator: " "))")
    }
    let names = rest[1].split(separator: "/", maxSplits: 1).map(String.init)
    guard names.count == 2, var part = description.parts.first(where: { $0.name == names[0] }),
      var asked = part.steps.first(where: { $0.name == names[1] })
    else {
      let steps = description.parts.flatMap { part in part.steps.map { "\(part.name)/\($0.name)" } }
      throw Refused(
        "\(descriptionFile) has no step \(rest[1]): name one of \(steps.joined(separator: ", "))")
    }
    if let only = asked.onlyOn ?? part.onlyOn, only != .current {
      throw Refused("the step \(rest[1]) runs on \(only.described) alone, and this is \(systems)")
    }
    if rest.count == 4 {
      guard case .swiftTest(var tests) = asked.kind else {
        throw Refused(
          "\(filterOfARunByHand) picks among the tests of a \"\(DescriptionKey.swiftTest.rawValue)\", and \(rest[1]) is none: leave it "
            + "out")
      }
      tests.filter = rest[3]
      asked.kind = .swiftTest(tests)
    }
    var needed: Set<String> = []
    func need(_ step: DescribedEntry) {
      for name in step.needs where needed.insert(name).inserted {
        part.steps.first { $0.name == name }.map(need)
      }
    }
    need(asked)
    testers = asked.testedBy.filter { name in
      !needed.contains(name) && part.steps.contains { $0.name == name }
    }
    // its ships' files are kept by a run of all alone, and their suites do not run here
    asked.ships = nil
    part.steps =
      part.steps.filter { needed.contains($0.name) }.map { step in
        var step = step
        step.ships = nil
        return step
      } + [asked]
    described.parts = [part]
    (self.described, what) = (described, rest.dropFirst().joined(separator: " "))
  }

  /// `first` is called before all else, and is where the run holds its checkout.
  func run(
    in root: String, lock: String?, say: @escaping (Line) -> Void = say,
    first: () throws -> Void = {}
  ) -> Int32 {
    say(
      .passed(
        "gate: \(what) alone, on this machine and in no container: each step runs whatever passed, no pass is recorded, and "
          + "the standard is not looked at: \(whatLooksAtTheStandard)"))
    let began = ContinuousClock.now
    do {
      try first()
      try during("the wait for memory") { try waitForMemory(say: say) }
      if let lock { try holdTheGateLock(named: lock, givingWay: false) }
      guard try descriptionOfTheGate(in: root, asked: words) == whole else {
        throw Refused(
          "\(descriptionFile) was changed while this run waited for its turn: run it again, one-gate "
            + words.joined(separator: " "))
      }
      try linkReadsTheWorktreeLacks(repository: root, say: say)
      if let saidOfThePartsLeftOut {
        say(
          .passed(
            "gate: \(saidOfThePartsLeftOut), so what a step here takes from one of them is what an earlier run left"
          ))
      }
      if !testers.isEmpty {
        say(
          .passed(
            "gate: not run, though it tests the program this step runs: \(testers.joined(separator: ", "))"
          ))
      }
      let files = try Repository(holding: root).files()
      let ran = try runParts(
        described.gateParts(of: whole), running: .byHand, files: files, root: root, say: say)
      if ran.ends.isEmpty {
        // the standard and the parts left out once more, as the last line alone may be read
        say(
          .passed(
            "gate: \(what) passed, by hand, in \(seconds(since: began))s: no pass is recorded, and the standard was not "
              + "looked at: \(whatLooksAtTheStandard)"
              + (saidOfThePartsLeftOut.map { "; \($0)" } ?? "")))
        return 0
      }
      say(.failed("gate: \(ran.ends.joined(separator: "; "))"))
      return 1
    } catch {
      if let status = interruptedStatus { return status }
      say(.failed("gate: \(error)"))
      return 1
    }
  }
}

private let whatLooksAtTheStandard = "one-gate standard looks at it"

/// `one-gate passed --here`: 0 where this machine recorded a pass of every part for the files as they are.
func refuseUnlessPassedHere(
  _ parts: [String], in root: String, say: (Line) -> Void = say
) throws -> Int32 {
  guard let pass = try recordedPass(of: parts, repository: root) else {
    throw Refused(
      "this machine recorded no pass of every step for the files as they are (\(ofAWholeRunHere(try toolchain()))): "
        + "one-gate test --all runs them")
  }
  let left = pass.leftToTheOtherSystem
  let open = try whatLeavesTheSwiftOpenHere(repository: root)
  say(
    .passed(
      "gate: this machine recorded a pass of every step for the files as they are (\(pass.on))"
        + (left.isEmpty
          ? "" : ", but for what it left to the other system: \(left.joined(separator: " "))")
        + (open.map {
          "; \($0) fixes no Swift, so the image may have another by now: one-gate test --all builds it "
            + "to ask its Swift, and runs every step where no pass of that one is recorded"
        } ?? "")))
  return 0
}
