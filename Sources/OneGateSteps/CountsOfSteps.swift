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
/// `changed(since:for:)` begins, and the first 8 digits of the SHA-256 of those words, which the table's test holds. A count
/// may come back to a number it had, where a version was faulty and all of it was reverted: the words tell its passes then
/// from those of the next raise to that number.
package struct StepCount: Equatable, Sendable {
  let written: CountWritten
  let stricter: String

  package init(_ count: Int, _ stricter: String, sha256: String) {
    written = CountWritten(count: count, sha256: sha256)
    self.stricter = stricter
  }
}

/// A count as a record's line holds it, `2 0a1b2c3d`: a pass by it serves where both are the same.
package struct CountWritten: Hashable, Sendable, CustomStringConvertible {
  let count: Int
  let sha256: String

  package init(count: Int, sha256: String) {
    self.count = count
    self.sha256 = sha256
  }

  /// Nil where the words are no such count, as those of a line that held the number alone.
  init?(_ words: some Collection<Substring>) {
    guard words.count == 2, let first = words.first, let count = Int(first) else { return nil }
    self.init(count: count, sha256: String(words.dropFirst().joined()))
  }

  package var description: String { "\(count) \(sha256)" }

  /// Whether what a pass by `before` was judged by is made stricter by this: by a raise, or by another one to the number
  /// that `before` has of a raise that was reverted.
  func isStricter(than before: CountWritten) -> Bool {
    before.count < count || (before.count == count && before.sha256 != sha256)
  }
}

/// The counts a step's pass is of, in place of OneGate's version: a pass that another version gave stands where the
/// counts of the step, that of every step, that of its kind and those of the kinds it rests on, are what they were, with the
/// words of their last raise. They stand in TableOfCounts.swift.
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

  /// Those of a step's `kinds`, its own and those of what it rests on, as its record writes them.
  func written(of kinds: Set<KindOfAStep>) -> CountsWritten {
    CountsWritten(
      everyStep: everyStep.written,
      kinds: Dictionary(uniqueKeysWithValues: kinds.map { ($0.rawValue, of($0).written) }))
  }

  /// Every one, as the line of a whole run's pass writes them.
  package var written: CountsWritten { written(of: Set(KindOfAStep.allCases)) }

  /// What a step of `kinds`, its own and those of what it rests on, goes through that is stricter than `before`, each as
  /// its count's words have it, and each count that went back since, as after a revert or where `before` is of a later
  /// OneGate; none where every count is the same, and where `before` names one of the kinds not at all.
  func changed(since before: CountsWritten, for kinds: Set<KindOfAStep>) -> [String] {
    var changed: [String] = []
    func add(_ now: StepCount, since before: CountWritten, of what: String) {
      if now.written.isStricter(than: before) {
        changed.append("what \(what) goes through is stricter now: \(now.stricter)")
      } else if now.written != before {
        changed.append(
          "the count of what \(what) goes through went back from \(before.count) to \(now.written.count)"
        )
      }
    }
    add(everyStep, since: before.everyStep, of: "every step")
    for kind in kinds.sorted(by: { $0.rawValue < $1.rawValue }) {
      guard let kindsBefore = before.kinds[kind.rawValue] else { return [] }
      add(of(kind), since: kindsBefore, of: "a step of \"\(kind.rawValue)\"")
    }
    return changed
  }
}

/// The counts a pass was given by, as a record's line holds them: `every step 1 0a1b2c3d, run 2 4e5f6a7b`.
package struct CountsWritten: Hashable, Sendable, CustomStringConvertible {
  /// How they begin in a line, by which one that has them is told from one of a OneGate that had none.
  package static let beginning = "every step "

  let everyStep: CountWritten
  /// By the kind's key. One of another OneGate may name kinds that this one does not know, and lack some it does.
  let kinds: [String: CountWritten]

  package init(everyStep: CountWritten, kinds: [String: CountWritten]) {
    self.everyStep = everyStep
    self.kinds = kinds
  }

  /// Nil where the text is no such counts.
  package init?(_ text: some StringProtocol) {
    guard text.hasPrefix(Self.beginning) else { return nil }
    let parts = text.dropFirst(Self.beginning.count).components(separatedBy: ", ")
      .map { $0.split(separator: " ") }
    guard let everyStep = CountWritten(parts[0]) else { return nil }
    var kinds: [String: CountWritten] = [:]
    for part in parts.dropFirst() {
      guard let kind = part.first, let count = CountWritten(part.dropFirst()) else { return nil }
      kinds[String(kind)] = count
    }
    self.init(everyStep: everyStep, kinds: kinds)
  }

  package var description: String {
    ([Self.beginning + "\(everyStep)"] + kinds.sorted { $0.key < $1.key }.map { "\($0) \($1)" })
      .joined(separator: ", ")
  }

  /// Whether a pass of these counts serves a step of `kinds`, its own and those of what it rests on, that `counts` hold now:
  /// that of every step and each kind's are the same, and what they were raised for.
  package func serve(_ kinds: Set<KindOfAStep>, by counts: CountsOfSteps) -> Bool {
    everyStep == counts.everyStep.written
      && kinds.allSatisfy { self.kinds[$0.rawValue] == counts.of($0).written }
  }
}

/// A commit every step passed for, as a step that has no end of its own kept is skipped by it.
package struct LastPass: Sendable {
  let commit: String
  /// The OneGate that gave the pass.
  let version: String
  let counts: CountsWritten
  /// Those its steps ran with, `node-test's node v22.1.0`.
  let tools: Set<String>
  /// The files that differ from the commit's now.
  let changed: [String]

  package init(
    commit: String, version: String, counts: CountsWritten, tools: Set<String>, changed: [String]
  ) {
    self.commit = commit
    self.version = version
    self.counts = counts
    self.tools = tools
    self.changed = changed
  }
}
