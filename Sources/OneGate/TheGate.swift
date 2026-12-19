import Synchronization

private let runsADescription = Atomic(false)

/// Which of the two ways this process runs a gate: from `onegate.json`, as the program `onegate` does, or by the parts a
/// program of the repository's `Gate/` gives `gateMain`. It is one of them for the whole process, said once before
/// anything else, and goes with `gateMain` once no repository has a `Gate/`.
enum TheGate {
  static func runFromTheDescription() {
    runsADescription.store(true, ordering: .sequentiallyConsistent)
  }

  static var fromTheDescription: Bool { runsADescription.load(ordering: .sequentiallyConsistent) }

  /// The program's name, as it is called and as a container finds it.
  static var program: String { fromTheDescription ? "onegate" : "gate" }

  /// Where the repository says what its gate runs, from the root.
  static var place: String { fromTheDescription ? descriptionFile : gateFolder }

  /// Systems named in a sentence, as the repository writes them there.
  static func named(_ systems: [GateSystem]) -> String {
    systems.map { fromTheDescription ? $0.described : $0.rawValue }.joined(separator: " and ")
  }

  /// The system as the repository writes it there.
  static func written(_ system: GateSystem) -> String {
    fromTheDescription ? "\"\(system.described)\"" : ".\(system)"
  }

  /// What the repository says of its gate, by where it is written.
  static func said(_ key: DescriptionKey) -> String {
    if fromTheDescription { return "\"\(key.rawValue)\" of \(descriptionFile)" }
    return switch key {
    case .systems: "gateMain(on:)"
    case .frozen: "gateMain(frozen:)"
    case .simulatorKeepers: "gateMain(simulatorKeepers:)"
    default: gateFolder
    }
  }
}
