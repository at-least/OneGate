/// The languages that `withoutComments` reads, which differ in what holds no comment and in where one ends.
enum LanguageOfComments {
  /// A raw string (`"""…"""`), a name between backticks (`` `it's away` ``), and a block comment that may hold another.
  case kotlin
  /// JavaScript and TypeScript: a template (`` `…` ``) over several lines, a regular expression (`/'/`), and a block comment
  /// that ends at the first `*/`.
  case javaScript
}

/// The text with `//` and `/* */` comments blanked, lines kept: a suppression written in a comment suppresses nothing.
/// Read as `language` reads it: what a string holds (`"…"` and `'…'`, a `\"` in it escaped), and what the language has
/// beside it, is no comment. `mark` stands in the place of each byte that one of these holds but a space and a line's
/// end, where one is given, so that no word of a string is taken for code and an empty one is told from another. What
/// stands in the `${…}` of a template is code, and is left as such, between `x(` and `)` where the mark is `x`.
func withoutComments(
  _ text: String, of language: LanguageOfComments, writingStringsAs mark: Unicode.Scalar? = nil
) -> String {
  var reader = CommentsLeftOut(
    text: Array(text.utf8), language: language, mark: mark.map { UInt8(ascii: $0) })
  reader.read()
  return String(decoding: reader.kept, as: UTF8.self)
}

/// By bytes, as a line's end of two is one Character, which is no `\n`, and a quote with a combining mark behind it is
/// another than the quote.
private struct CommentsLeftOut {
  let text: [UInt8]
  let language: LanguageOfComments
  let mark: UInt8?
  private(set) var kept: [UInt8] = []
  private var at = 0
  /// How many braces are open in each `${…}` that is, the outermost first.
  private var substitutions: [Int] = []

  init(text: [UInt8], language: LanguageOfComments, mark: UInt8?) {
    (self.text, self.language, self.mark) = (text, language, mark)
  }

  mutating func read() {
    while at < text.count {
      switch (text[at], language) {
      case (UInt8(ascii: "/"), _) where isNext("//"):
        at = text[at...].firstIndex(where: isALinesEnd) ?? text.count
      case (UInt8(ascii: "/"), _) where isNext("/*"): leaveOutABlock()
      case (UInt8(ascii: "\""), .kotlin) where isNext("\"\"\""):
        var end = at + 3
        while end < text.count, !isNext("\"\"\"", at: end) { end += 1 }
        keepAString(to: min(end + 3, text.count), quotedBy: 3, isClosed: end < text.count)
      case (UInt8(ascii: "\""), _), (UInt8(ascii: "'"), _), (UInt8(ascii: "`"), .kotlin):
        keepAStringOfOneLine()
      case (UInt8(ascii: "`"), .javaScript):
        keep(1)
        keepTheTemplate()
      case (UInt8(ascii: "/"), .javaScript):
        if let end = endOfARegularExpression() {
          keepAString(to: end, quotedBy: 1, isClosed: true)
        } else {
          keep(1)
        }
      case (UInt8(ascii: "{"), _):
        if let open = substitutions.popLast() { substitutions.append(open + 1) }
        keep(1)
      case (UInt8(ascii: "}"), _):
        let open = substitutions.popLast()
        if open == 0 {
          keep(1, as: ")")
          keepTheTemplate()
        } else {
          if let open { substitutions.append(open - 1) }
          keep(1)
        }
      default: keep(1)
      }
    }
  }

  private func isNext(_ word: String, at place: Int? = nil) -> Bool {
    text[(place ?? at)...].starts(with: word.utf8)
  }

  private func isALinesEnd(_ byte: UInt8) -> Bool {
    byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r")
  }

  /// Keeps `count` bytes as they are, or `written` in their place where strings are written by a mark.
  private mutating func keep(_ count: Int, as written: String? = nil) {
    if let written, mark != nil {
      kept += written.utf8
    } else {
      kept += text[at..<(at + count)]
    }
    at += count
  }

  /// Keeps what a string holds up to `end`.
  private mutating func keepWhatIsHeld(to end: Int) {
    let blanks = " \t\r\n".utf8
    kept += text[at..<end].map { byte in mark.map { blanks.contains(byte) ? byte : $0 } ?? byte }
    at = end
  }

  private mutating func keepAString(to end: Int, quotedBy quotes: Int, isClosed: Bool) {
    keep(quotes)
    keepWhatIsHeld(to: isClosed ? end - quotes : end)
    if isClosed { keep(quotes) }
  }

  /// The place after the byte at `place`, and after the one it escapes, a line's end of two bytes being one.
  private func after(_ place: Int) -> Int {
    guard text[place] == UInt8(ascii: "\\") else { return place + 1 }
    return min(place + (isNext("\r\n", at: place + 1) ? 3 : 2), text.count)
  }

  /// A string, a character or a name ends at its line's end where its quote is missing.
  private mutating func keepAStringOfOneLine() {
    let quote = text[at]
    let mayEscape = quote != UInt8(ascii: "`")
    var end = at + 1
    while end < text.count, text[end] != quote, !isALinesEnd(text[end]) {
      end = mayEscape ? after(end) : end + 1
    }
    let isClosed = end < text.count && text[end] == quote
    keepAString(to: isClosed ? end + 1 : end, quotedBy: 1, isClosed: isClosed)
  }

  /// Keeps a template from within it to its end, or to the code of its next `${`.
  private mutating func keepTheTemplate() {
    var end = at
    while end < text.count, text[end] != UInt8(ascii: "`"), !isNext("${", at: end) {
      end = after(end)
    }
    keepWhatIsHeld(to: end)
    if end == text.count { return }
    if text[end] == UInt8(ascii: "`") { return keep(1) }
    keep(2, as: mark.map { "\(Unicode.Scalar($0))(" })
    substitutions.append(0)
  }

  private mutating func leaveOutABlock() {
    var depth = 0
    repeat {
      if isNext("/*"), depth == 0 || language == .kotlin {
        depth += 1
        at += 2
      } else if isNext("*/") {
        depth -= 1
        at += 2
      } else {
        if text[at] == UInt8(ascii: "\n") { kept.append(text[at]) }
        at += 1
      }
    } while depth > 0 && at < text.count
  }

  /// The place after the regular expression that begins here, nil where the `/` divides or closes a tag.
  private func endOfARegularExpression() -> Int? {
    guard mayBeginAValue else { return nil }
    var isInAClass = false
    var end = at + 1
    while end < text.count, !isALinesEnd(text[end]) {
      switch text[end] {
      case UInt8(ascii: "/") where !isInAClass: return end + 1
      case UInt8(ascii: "["): isInAClass = true
      case UInt8(ascii: "]"): isInAClass = false
      default: break
      }
      end = after(end)
    }
    return nil
  }

  /// Whether what is kept leaves a value to come: it ends in an operator or an opening bracket, or in a word that a value
  /// follows. After a `)` and a `}` it is taken for none, though one of an `if` or a block may have a value after it.
  private var mayBeginAValue: Bool {
    guard let last = kept.lastIndex(where: { !" \t\r\n".utf8.contains($0) }) else { return true }
    func isBefore(_ byte: Unicode.Scalar) -> Bool {
      last > 0 && kept[last - 1] == UInt8(ascii: byte)
    }
    switch kept[last] {
    // the end of a value; and a tag's, as `</a>` and `<a>/`
    case UInt8(ascii: ")"), UInt8(ascii: "]"), UInt8(ascii: "}"), UInt8(ascii: "\""),
      UInt8(ascii: "'"), UInt8(ascii: "`"), UInt8(ascii: "/"), UInt8(ascii: "."), UInt8(ascii: "<"):
      return false
    case UInt8(ascii: ">"): return isBefore("=")
    case UInt8(ascii: "+"): return !isBefore("+")
    case UInt8(ascii: "-"): return !isBefore("-")
    case let byte where isOfAName(byte):
      let word = kept[...last].reversed().prefix(while: isOfAName)
      let isAMember = kept.dropLast(kept.count - 1 - last + word.count).last == UInt8(ascii: ".")
      return !isAMember
        && Self.wordsBeforeAValue.contains(String(decoding: word.reversed(), as: UTF8.self))
    default: return true
    }
  }

  private func isOfAName(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
      UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "_"), UInt8(ascii: "$"), 0x80...:
      true
    default: false
    }
  }

  private static let wordsBeforeAValue: Set = [
    "await", "case", "delete", "do", "else", "extends", "in", "instanceof", "new", "of", "return",
    "throw", "typeof", "void", "yield",
  ]
}
