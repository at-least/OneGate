import Foundation

/// The second try of a whole gate that failed (`wholeRun`), as the gate that is one is told of it: what failed in the
/// first. Each step named runs, whatever its `reads`, `only-in-all` and the record say of it. The first may have run in a
/// container, whose record of the steps is gone with it and is of its own Swift. No pass is recorded, of a step or of the
/// whole: one that comes after a failure is left to chance, and another run's, recorded meanwhile, is none of this one's.
struct SecondTry: Codable, Equatable {
  /// Those that failed, each as `<part>/<step>`, which `one-gate test` runs. Nil for `one-gate test --all`, where the
  /// first try named no step, or not each step that is to run.
  let steps: [String]?
  /// The passes that the first try began beside, which it ran all the same, as for files that ship from another commit or
  /// for another Swift: with nothing run again they would hide what failed. Nil where the first try ran nothing for them.
  let notCounted: RecordBefore?

  /// The variable that tells a gate that it is one, in JSON. No program of a step has it.
  static let variable = "ONE_GATE_SECOND_TRY"

  /// The words after `one-gate`.
  var words: [String] { steps == nil ? ["test", "--all"] : ["test"] }

  func value() throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(self), as: UTF8.self)
  }

  /// What this gate was told, nil where it is no second try.
  static func ofThisRun(_ run: Run) throws -> SecondTry? {
    guard let value = environmentOfTheGate[variable] else { return nil }
    let told = try? JSONDecoder().decode(SecondTry.self, from: Data(value.utf8))
    switch (told?.steps, run) {
    case (nil, .all) where told != nil: return told
    case (let steps?, .changed) where !steps.isEmpty: return told
    default:
      throw Refused(
        "\(variable) is \"\(value)\", which one-gate test-main and one-gate test --all --note \(Run.unattended) alone give the "
          + "second try of a gate, with its words, and these are others: run it with none, env -u \(variable) one-gate test"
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
          + "\($0.joined(separator: " ")); the others run as one-gate test runs them"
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
