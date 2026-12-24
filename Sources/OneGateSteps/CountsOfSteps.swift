import Foundation

/// What a step runs, by the key of its entry that says so: a step's pass is of what its own kind goes through, and of what
/// every step does.
package enum KindOfAStep: String, CaseIterable, Sendable {
  case run
  case swiftTest = "swift-test"
  case xcodebuildTest = "xcodebuild-test"
  case gradleTest = "gradle-test"
  case nodeTest = "node-test"
  case detekt
  case gradleDetekt = "gradle-detekt"
  case refuseLines = "refuse-lines"
}

extension DescribedKind {
  var kindOfAStep: KindOfAStep {
    switch self {
    case .run: .run
    case .swiftTest: .swiftTest
    case .xcodebuildTest: .xcodebuildTest
    case .gradleTest: .gradleTest
    case .nodeTest: .nodeTest
    case .detekt: .detekt
    case .gradleDetekt: .gradleDetekt
    case .refuseLines: .refuseLines
    }
  }
}

/// How often what steps go through was made stricter, with what its last change made so, as the end of the sentence
/// `raised(since:for:)` begins.
package struct StepCount: Equatable, Sendable {
  let count: Int
  let stricter: String

  package init(_ count: Int, _ stricter: String) {
    self.count = count
    self.stricter = stricter
  }
}

/// The counts a step's pass is of, in place of OneGate's version: a pass that another version gave stands where both
/// counts of the step, that of every step and that of its kind, are what they were. They stand in TableOfCounts.swift.
package struct CountsOfSteps: Sendable {
  let everyStep: StepCount
  private let ofItsKind: @Sendable (KindOfAStep) -> StepCount

  package init(
    everyStep: StepCount, ofItsKind: @escaping @Sendable (KindOfAStep) -> StepCount
  ) {
    self.everyStep = everyStep
    self.ofItsKind = ofItsKind
  }

  func of(_ kind: KindOfAStep) -> StepCount { ofItsKind(kind) }

  /// Those of a step of `kind`, as its record writes them.
  func written(of kind: KindOfAStep) -> CountsWritten {
    CountsWritten(everyStep: everyStep.count, kinds: [kind.rawValue: of(kind).count])
  }

  /// Every one, as the line of a whole run's pass writes them.
  package var written: CountsWritten {
    CountsWritten(
      everyStep: everyStep.count,
      kinds: Dictionary(
        uniqueKeysWithValues: KindOfAStep.allCases.map { ($0.rawValue, of($0).count) }))
  }

  /// What a step of `kind` goes through that is stricter than `before`, each as its count's words have it; none where no
  /// count was raised since, as where `before` is of a later OneGate, or names no such kind.
  func raised(since before: CountsWritten, for kind: KindOfAStep) -> [String] {
    guard let kindsBefore = before.kinds[kind.rawValue] else { return [] }
    var raised: [String] = []
    if before.everyStep < everyStep.count {
      raised.append("what every step goes through is stricter now: \(everyStep.stricter)")
    }
    if kindsBefore < of(kind).count {
      raised.append(
        "what a step of \"\(kind.rawValue)\" goes through is stricter now: \(of(kind).stricter)")
    }
    return raised
  }
}

/// The counts a pass was given by, as a record's line holds them: `every step 1, run 1, swift-test 2`.
package struct CountsWritten: Hashable, Sendable, CustomStringConvertible {
  /// How they begin in a line, by which one that has them is told from one of a OneGate that had none.
  package static let beginning = "every step "

  let everyStep: Int
  /// By the kind's key. One of another OneGate may name kinds that this one does not know, and lack some it does.
  let kinds: [String: Int]

  package init(everyStep: Int, kinds: [String: Int]) {
    self.everyStep = everyStep
    self.kinds = kinds
  }

  /// Nil where the text is no such counts.
  package init?(_ text: some StringProtocol) {
    guard text.hasPrefix(Self.beginning) else { return nil }
    let parts = text.dropFirst(Self.beginning.count).components(separatedBy: ", ")
    guard let everyStep = Int(parts[0]) else { return nil }
    var kinds: [String: Int] = [:]
    for part in parts.dropFirst() {
      let words = part.split(separator: " ")
      guard words.count == 2, let count = Int(words[1]) else { return nil }
      kinds[String(words[0])] = count
    }
    self.init(everyStep: everyStep, kinds: kinds)
  }

  package var description: String {
    ([Self.beginning + "\(everyStep)"] + kinds.sorted { $0.key < $1.key }.map { "\($0) \($1)" })
      .joined(separator: ", ")
  }

  /// Whether a pass of these counts serves a step of `kind` that `counts` hold now: both of its counts are the same.
  package func serve(_ kind: KindOfAStep, by counts: CountsOfSteps) -> Bool {
    everyStep == counts.everyStep.count && kinds[kind.rawValue] == counts.of(kind).count
  }
}

/// A commit every step passed for, as a step that has no end of its own kept is skipped by it.
package struct LastPass: Sendable {
  let commit: String
  /// The OneGate that gave the pass.
  let version: String
  let counts: CountsWritten
  /// The files that differ from the commit's now.
  let changed: [String]

  package init(commit: String, version: String, counts: CountsWritten, changed: [String]) {
    self.commit = commit
    self.version = version
    self.counts = counts
    self.changed = changed
  }
}
