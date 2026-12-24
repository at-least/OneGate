import Foundation

/// How many entries a check or a step may leave in the run's temporary folder with no word said of it: some builds of
/// SwiftPM's leave less, and a test that leaves its folder more, as it stands beside others that do.
let entriesLeftUnsaid = 100

/// The names in a folder, counted, and how many of them begin alike.
struct NamesInAFolder {
  /// Beginnings past so many are counted with all the names alone, as nothing bounds how many there are.
  static let beginningsKept = 1000
  /// How many beginnings a line names.
  static let beginningsSaid = 3
  static let ofAUUID = "a bare UUID"
  /// How much of a beginning a line tells, as a name may be one word of 255 bytes.
  static let charactersSaid = 40

  private(set) var count = 0
  private(set) var byBeginning: [String: Int] = [:]

  init() {}

  init(in folder: String) throws {
    let descriptor = unsafe open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    guard descriptor >= 0 else {
      throw Refused(unsafe "\(folder) cannot be opened: \(String(cString: strerror(errno)))")
    }
    defer { close(descriptor) }
    try eachName(inFolderOf: descriptor) { name in
      add(text(ofName: name))
      return true
    }
  }

  mutating func add(_ name: String) {
    count += 1
    let beginning = Self.beginning(of: name)
    if byBeginning[beginning] != nil || byBeginning.count < Self.beginningsKept {
      byBeginning[beginning, default: 0] += 1
    }
  }

  /// What a program that makes many gives each: `TemporaryDirectory.` of `TemporaryDirectory.k3J9xQ`, up to what follows
  /// its first word.
  static func beginning(of name: String) -> String {
    if UUID(uuidString: name) != nil { return ofAUUID }
    let word = name.drop { !$0.isLetter }.drop(while: \.isLetter)
    return String(name[..<word.startIndex] + word.prefix(1))
  }

  private static func told(_ beginning: String) -> String {
    beginning == ofAUUID
      ? ofAUUID : "\(cutWithoutKeys(beginning, to: .firstCharacters(charactersSaid)).text)…"
  }

  /// What is said of the entries that came since `before`, where they are more than `entriesLeftUnsaid`.
  func saidOfThoseLeft(since before: NamesInAFolder, in folder: String) -> String? {
    let left = count - before.count
    guard left > entriesLeftUnsaid else { return nil }
    let most = byBeginning.map { (beginning: $0, more: $1 - (before.byBeginning[$0] ?? 0)) }
      .filter { $0.more > 0 }
      .sorted { ($1.more, $0.beginning) < ($0.more, $1.beginning) }
      .prefix(Self.beginningsSaid)
      .map { "\($0.more) of \(Self.told($0.beginning))" }
    return
      "left \(left) entries in the run's temporary folder \(folder): \(most.joined(separator: ", ")): what makes one "
      + "is to delete it"
  }
}
