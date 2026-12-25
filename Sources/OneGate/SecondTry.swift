import Foundation

/// The second try of a whole gate that failed (`wholeRun`), as the gate that is one is told of it: what failed in the
/// first. Each step named runs, whatever its `reads`, `only-in-all` and the record say of it. It runs where the first did:
/// on Linux in a container of its own, made as the first one's was, as what the machine alone has would else make a step pass
/// that fails for each who has the commit alone. No pass is recorded, of a step or of the whole: one that comes after a
/// failure is left to chance, and another run's, recorded meanwhile, is none of this one's.
struct SecondTry: Codable, Equatable {
  /// Those that failed, each as `<part>/<step>`, which `one-gate test` runs. Nil for `one-gate test --all`, where the
  /// first try named no step, or not each step that is to run.
  let steps: [String]?
  /// The checks that ended the first try, each as `<part>/<check>`, after which every step runs. In the checkout, as on
  /// macOS, one that failed to build is to build from nothing (`deleteWhatFailedToBuild`).
  let checks: [String]
  /// The passes that the first try began beside, which it ran all the same, as for files that ship from another commit or
  /// for another Swift: with nothing run again they would hide what failed. Nil where the first try ran nothing for them.
  let notCounted: RecordBefore?
  /// Of the gate in the container of a second try that names steps, told by the one that made the container: what the
  /// first try recorded of the others is gone with its container, so they are left out as those that did not fail there.
  let isInANewContainer: Bool

  /// The words after `one-gate`.
  var words: [String] { steps == nil ? ["test", "--all"] : ["test"] }

  func value() throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(self), as: UTF8.self)
  }

  /// What this gate was told, nil where it is no second try.
  static func ofThisRun(_ asked: Asked) throws -> SecondTry? {
    guard let value = environmentOfTheGate[secondTryVariable] else { return nil }
    let told = try? JSONDecoder().decode(SecondTry.self, from: Data(value.utf8))
    switch (told?.steps, asked.run) {
    // none is asked to note a pass, as it records none
    case (nil, .all) where told != nil && !asked.notes: return told
    case (let steps?, .changed) where !steps.isEmpty: return told
    default:
      throw Refused(
        "\(secondTryVariable) is \"\(value)\", which one-gate test-main and one-gate test --all --note \(Run.unattended) alone give the "
          + "second try of a gate, with its words, and these are others: run it with none, env -u \(secondTryVariable) one-gate test"
      )
    }
  }

  /// How many lines of the record of `tree` no pass is looked for in.
  func linesNotCounted(of tree: String) -> Int {
    guard let notCounted else { return 0 }
    // of other files than the first try's nothing says when a pass was recorded
    return notCounted.tree == tree ? notCounted.lines : .max
  }

  static let whyNoPassIsRecorded =
    "this run is the second try of a gate that failed, and a pass that comes after a failure is left to chance"

  func sayWhatItIs(_ say: (Line) -> Void) {
    let runs =
      steps.map {
        "these steps failed in the first try and run in this one, whatever their reads say: "
          + "\($0.joined(separator: " ")); "
          + (isInANewContainer
            ? "the others are skipped, as they did not fail there, but those with no "
              + "\"\(DescriptionKey.reads.rawValue)\", as what they build may be taken by these"
            : "the others run as one-gate test runs them")
      } ?? "every step runs"
    say(.passed("gate: no pass is recorded, as \(Self.whyNoPassIsRecorded); \(runs)"))
  }
}

/// How much a tree's record held as a run began: lines are added at its end alone, so a pass after them came later.
package struct RecordBefore: Codable, Equatable, Sendable {
  let tree: String
  let lines: Int

  init(tree: String, lines: Int) {
    self.tree = tree
    self.lines = lines
  }

  /// Of the commit checked out in `folder`, whose files a gate that is tried twice has as they were committed. Git is not
  /// asked for the files, as filters of the clone may need variables that the gate alone is given.
  package init(in folder: String) throws {
    let repository = try Repository(holding: folder)
    let tree = try answer(git(["rev-parse", "HEAD^{tree}"]), in: folder)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    self.init(tree: tree, lines: try linesOfARecord(try repository.recordFile(of: tree)).count)
  }
}
