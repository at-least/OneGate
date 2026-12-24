import Foundation

/// `pattern` as a `refuse-lines` reads it: `\b` stands between a letter, a digit or a _ and any other character, where
/// Swift's own is a border of a language's words, of which it finds none after the dot of `app.wait`.
func expression(of pattern: String) throws -> Regex<AnyRegexOutput> {
  try Regex(pattern).wordBoundaryKind(.simple)
}

/// What a `refuse-lines` refuses: each line `pattern` takes a part of, in the files of `among` but those of `except`.
package struct DescribedLines: Equatable, Sendable {
  /// The whole repository, in `among`.
  static let everywhere = "."

  let pattern: String
  let among: [String]
  /// How the names of the files read end, all of them where none is given.
  var endings: [String] = []
  var except: [String] = []

  func reads(_ file: String) -> Bool {
    among.contains { $0 == Self.everywhere || isInside(file, folder: $0) }
      && (endings.isEmpty || endings.contains(where: file.hasSuffix))
  }

  /// `files` is every file of the repository at `root`.
  func refuse(in files: [String], of root: String, fix: String) throws {
    try refuse(in: files, fix: fix) { try textOfATrackedFile("\(root)/\($0)") }
  }

  /// Refuses each such line by its place, and an exception whose files hold none, as one left behind would let the next
  /// such line pass unseen. `files` is every file of the repository, `text` what one holds, nil for one that is gone.
  func refuse(in files: [String], fix: String, text: (String) throws -> String?) throws {
    let expression = try expression(of: pattern)
    var found: [String] = []
    var unused = Set(except)
    var unread: [String] = []
    for file in files.sorted() where reads(file) {
      let exceptions = except.filter { isInside(file, folder: $0) }
      if !exceptions.isEmpty, exceptions.allSatisfy({ !unused.contains($0) }) { continue }
      let held: String
      do {
        guard let text = try text(file) else { continue }
        held = text
      } catch let error as NotRead {
        throw error
      } catch {
        // an exception may stand for a file that is no text
        if exceptions.isEmpty { unread.append("\(error)") }
        unused.subtract(exceptions)
        continue
      }
      // of the whole text, as a line alone does not say that it is of a private key's body
      lazy var told = linesWithoutKeys(held)
      for (index, line) in held.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        .enumerated() where try expression.firstMatch(in: line) != nil
      {
        if exceptions.isEmpty {
          found.append(
            "\(file):\(index + 1): "
              + cutWithoutKeys(
                told[index].trimmingCharacters(in: .whitespaces), to: .firstCharacters(240)
              ).text)
        }
        unused.subtract(exceptions)
      }
    }
    var refusals: [String] = []
    if !found.isEmpty {
      let shown = 60
      let more = found.count > shown ? "\n(and \(found.count - shown) lines more)" : ""
      refusals.append(
        "\(found.prefix(shown).joined(separator: "\n"))\(more)\neach line above holds what \(pattern) takes: \(fix)"
      )
    }
    if !unread.isEmpty {
      refusals.append(
        "\(unread.joined(separator: "\n"))\nwhether the files above hold what \(pattern) takes cannot be told: name the files it is "
          + "of by their \"\(DescriptionKey.endings.rawValue)\", or these in \"\(DescriptionKey.except.rawValue)\""
      )
    }
    if !unused.isEmpty {
      refusals.append(
        "\"\(DescriptionKey.except.rawValue)\" names \(unused.sorted().joined(separator: " ")), and no line there holds what "
          + "\(pattern) takes: delete it from \(descriptionFile)")
    }
    if !refusals.isEmpty { throw Refused(refusals.joined(separator: "\n")) }
  }
}

/// What a file git lists holds, nil where it is deleted and the deletion not yet committed. One whose lines cannot be read
/// is refused, as it would pass unseen.
func textOfATrackedFile(_ path: String) throws -> String? {
  let files = FileManager.default
  guard (try? files.attributesOfItem(atPath: path)) != nil else { return nil }
  if isFolder(path) {
    throw Refused("\(path) is a link to a folder, or a repository within this one")
  }
  guard let text = try textInUTF8(ofFile: path) else {
    throw Refused("\(path) is no text in UTF-8")
  }
  return text
}
