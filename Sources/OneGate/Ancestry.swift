import Foundation

/// Which of some commits a branch reaches and which of those reach which others, by two starts of git however many they are:
/// the lines of the notes stand for good, and each look at a clone asks this of the commits of every one.
struct Ancestry {
  /// Each commit asked about that the clone holds, whole, by the name it was asked by.
  private var named: [String: String] = [:]
  /// Of those that the branch reaches, by their place in it.
  private var places: [String: Int] = [:]
  /// By that place, for each of them a bit at its own place where it reaches this one, as each reaches itself.
  private var reachedBy: [[UInt64]] = []

  /// Of the commits `names`, by the history of `tip`, which a refusal calls `branch`. A name that is none of a commit is
  /// refused as `commitNamed` refuses it, with the first of its digits.
  init(
    of names: some Sequence<String>, reachedBy tip: String, called branch: String, in clone: String
  )
    throws
  {
    let names = Set(names).sorted()
    guard !names.isEmpty else { return }
    named = try commitsNamed(names, in: clone)
    let wanted = Set(named.values)
    guard !wanted.isEmpty else { return }
    // what the commits seen so far say of their parents, dropped as each is seen: git gives a commit before its parents
    var ahead: [String: [UInt64]] = [:]
    let words = (wanted.count + 63) / 64
    do {
      try eachLine(
        printedBy: git(["rev-list", "--topo-order", "--parents", tip]), in: clone
      ) { line in
        let ids = line.split(separator: " ").map(String.init)
        guard let commit = ids.first else { return false }
        var its = ahead.removeValue(forKey: commit)
        if wanted.contains(commit) {
          let place = places.count
          places[commit] = place
          var bits = its ?? [UInt64](repeating: 0, count: words)
          bits[place / 64] |= 1 << UInt64(place % 64)
          reachedBy.append(bits)
          its = bits
        }
        guard places.count < wanted.count else { return true }
        guard let its else { return false }
        for parent in ids.dropFirst() {
          guard var bits = ahead.removeValue(forKey: parent) else {
            ahead[parent] = its
            continue
          }
          for word in bits.indices { bits[word] |= its[word] }
          ahead[parent] = bits
        }
        return false
      }
    } catch let refused as Refused {
      try refuseIfInterrupted()
      throw Refused(
        "which commits \(branch) reaches is not known in \(clone), as \(refused)\n\(try mendOfWhatIsLacking(in: clone))"
      )
    }
  }

  /// The commit that `name` names, whole, where the clone holds it, on the branch or not.
  func commit(_ name: String) -> String? { named[name] }

  /// The same, where the branch reaches it.
  func commitOnTheBranch(_ name: String) -> String? {
    named[name].flatMap { places[$0] == nil ? nil : $0 }
  }

  /// Whether `one` reaches `other`, both whole, of those asked about and on the branch: false of any other, and true of one
  /// and itself.
  func reaches(_ one: String, _ other: String) -> Bool {
    guard let one = places[one], let other = places[other] else { return false }
    return reachedBy[other][one / 64] & 1 << UInt64(one % 64) != 0
  }
}

/// Each of `names` that names a commit that `clone` holds, with that commit, whole. One start of git tells it of all; where that
/// told of a fault, each name of which it found no commit is asked for by itself, so that it is not taken for a name of nothing
/// (`commitNamed`).
private func commitsNamed(_ names: [String], in clone: String) throws -> [String: String] {
  try inFolder { scratch in
    let given = "\(scratch)/names"
    try write(eachLineOf: names, to: given) { "\($0)^{commit}" }
    let (end, answers, errors) = try attemptWithErrorsApart(
      git(["cat-file", "--batch-check=%(objectname)"]), in: clone, reading: given)
    try refuseIfInterrupted()
    let lines = answers.split(separator: "\n", omittingEmptySubsequences: false)
    var commits: [String: String] = [:]
    for (place, name) in names.enumerated() {
      let answer = place < lines.count ? String(lines[place]) : ""
      if isAWholeHash(answer) {
        commits[name] = answer
      } else if end != .exited(0) || !errors.isEmpty {
        let asked = "whether \(name.prefix(12)) of a reviewer's line is a commit"
        commits[name] = try commitNamed(name, whichTells: asked, in: clone)
      }
    }
    return commits
  }
}
