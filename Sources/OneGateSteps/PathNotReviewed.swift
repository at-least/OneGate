/// An entry of `"not-reviewed"` of `one-gate.json`: a path whose changes no reviewer is asked about, and why.
package struct PathNotReviewed: Equatable, Sendable {
  /// A file by its path from the root, a folder with a / behind it, or `everything`.
  package let path: String
  package let why: String

  package init(path: String, why: String) {
    self.path = path
    self.why = why
  }

  /// The path of the whole repository.
  package static let everything = "./"

  /// Whether the entry leaves `file`, as git lists it, unreviewed. It never does the description itself, so that a reviewer
  /// sees each change of the entries. By bytes, as git compares paths.
  package func holds(_ file: String) -> Bool {
    if file.utf8.elementsEqual(descriptionFile.utf8) { return false }
    return encloses(file)
  }

  /// Whether `other`, a path as an entry gives one, is this one's or inside it.
  package func encloses(_ other: String) -> Bool {
    if path == Self.everything { return true }
    if path.utf8.last == UInt8(ascii: "/") { return other.utf8.starts(with: path.utf8) }
    return other.utf8.elementsEqual(path.utf8)
  }

  /// Whether a line of a note can hold the path, as each is a line's last words.
  package static func fitsALine(_ path: String) -> Bool {
    !path.isEmpty && !path.contains(where: \.isNewline)
      && !path.unicodeScalars.contains { $0.properties.generalCategory == .control }
  }
}

extension DescriptionReader {
  /// The entries of `"not-reviewed"`: each names what git lists as git lists it, a folder with its /, and none is inside
  /// another, as its reason would be the other's too.
  mutating func pathsNotReviewed(of file: Fields) -> [PathNotReviewed] {
    var made: [(entry: PathNotReviewed, line: Int)] = []
    for value in list(.notReviewed, of: file) ?? [] {
      let what = "an entry of \"\(DescriptionKey.notReviewed.rawValue)\""
      guard let fields = fields(of: value, what: what, in: .notReviewed) else { continue }
      for key in [DescriptionKey.path, .why] where fields.members[key] == nil {
        refuse(fields.line, "\(what) has no \"\(key.rawValue)\": add \(key.example)")
      }
      let (path, why) = (text(.path, of: fields), text(.why, of: fields))
      if let why, why.allSatisfy(\.isWhitespace) {
        refuse(
          fields.line(of: .why),
          "\"why\" of \(what) is blank: write why nobody reviews the path, which each reviewer is told"
        )
      }
      guard let path else { continue }
      let line = fields.line(of: .path)
      if let wrong = whatIsWrong(ofThePathNotReviewed: path) {
        refuse(line, "\(what) names \"\(path)\", \(wrong)")
        continue
      }
      made.append((PathNotReviewed(path: path, why: why ?? ""), line))
    }
    for (index, one) in made.enumerated() {
      for (at, other) in made.enumerated()
      where at != index && other.entry.encloses(one.entry.path) {
        if other.entry.path != one.entry.path {
          refuse(
            one.line,
            "\"\(one.entry.path)\" of \"\(DescriptionKey.notReviewed.rawValue)\" is inside \"\(other.entry.path)\", another "
              + "entry, which leaves it out already: delete one of the two")
        } else if at < index {
          refuse(
            one.line,
            "\"\(DescriptionKey.notReviewed.rawValue)\" names \"\(one.entry.path)\" twice: delete one"
          )
        }
      }
    }
    return made.map(\.entry)
  }

  private func whatIsWrong(ofThePathNotReviewed path: String) -> String? {
    if path == descriptionFile {
      return
        "which is always reviewed, as it says what is not: delete the entry"
    }
    guard PathNotReviewed.fitsALine(path) else {
      return
        "which holds a line's end or another control character, and a review's note has a line for each path: "
        + "name the folder that holds it"
    }
    if path == PathNotReviewed.everything { return nil }
    let isAFolder = path.hasSuffix("/")
    let bare = isAFolder ? String(path.dropLast()) : path
    if isAFolder, files.contains(bare) {
      return "which is a file: write \"\(bare)\""
    }
    let entry = PathNotReviewed(path: path, why: "")
    if files.contains(where: { entry.encloses($0) }) { return nil }
    if !isAFolder, files.contains(where: { isInside($0, folder: path) }) {
      return "which is a folder: write it with its /, \"\(path)/\""
    }
    return "which names no file that git lists: "
      + pathToWrite(
        for: path, among: files + folders.map { "\($0)/" }, of: "file, or a folder with its /,")
  }
}
