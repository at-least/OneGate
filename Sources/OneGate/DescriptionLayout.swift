import Foundation

private let widestLine = 120

/// `one-gate.json` as `one-gate format` writes it: each part, check and step, and each of their keys, on a line of its own,
/// and what a key takes on that line where it fits in 120 characters. The keys stay in the order written.
func laidOut(_ whole: JSONWithLines) -> String { laidOut(whole, indent: 0, after: 0) + "\n" }

/// `after` is how many characters stand on the value's line before it, the comma after it counted.
private func laidOut(_ value: JSONWithLines, indent: Int, after: Int) -> String {
  let short = inOneLine(value)
  let fits = indent + after + short.count <= widestLine
  let inner = String(repeating: " ", count: indent + 2)
  let outer = String(repeating: " ", count: indent)
  switch value.value {
  case .array(let values) where !values.isEmpty && !(fits && !values.contains(where: \.isAnObject)):
    let lines = values.map { inner + laidOut($0, indent: indent + 2, after: 1) }
    return "[\n\(lines.joined(separator: ",\n"))\n\(outer)]"
  case .object(let members) where !members.isEmpty && !(fits && after > 1):
    let lines = members.map { member in
      let key = "\(quotedInJSON(member.key)): "
      return inner + key + laidOut(member.value, indent: indent + 2, after: key.count + 1)
    }
    return "{\n\(lines.joined(separator: ",\n"))\n\(outer)}"
  default: return short
  }
}

extension JSONWithLines {
  fileprivate var isAnObject: Bool { if case .object = value { true } else { false } }
}

private func inOneLine(_ value: JSONWithLines) -> String {
  switch value.value {
  case .string(let text): quotedInJSON(text)
  case .number(let digits): digits
  case .bool(let value): "\(value)"
  case .null: "null"
  case .array(let values): "[\(values.map(inOneLine).joined(separator: ", "))]"
  case .object(let members):
    members.isEmpty
      ? "{}"
      : "{ \(members.map { "\(quotedInJSON($0.key)): \(inOneLine($0.value))" }.joined(separator: ", ")) }"
  }
}

package func quotedInJSON(_ text: String) -> String {
  var quoted = "\""
  for scalar in text.unicodeScalars {
    switch scalar {
    case "\"": quoted += "\\\""
    case "\\": quoted += "\\\\"
    case "\n": quoted += "\\n"
    case "\t": quoted += "\\t"
    case "\r": quoted += "\\r"
    case "\u{0}"..<" ":
      let digits = String(scalar.value, radix: 16)
      quoted += "\\u" + String(repeating: "0", count: 4 - digits.count) + digits
    default: quoted.unicodeScalars.append(scalar)
    }
  }
  return quoted + "\""
}

/// Writes the repository's `one-gate.json` as it is laid out, where it stands another way, and answers whether it did; a
/// repository that has none is left as it is.
func layOutTheDescription(repository: String) throws -> Bool {
  guard let (text, wanted) = try descriptionsLayout(repository: repository), text != wanted else {
    return false
  }
  try refuseOneSavedMeanwhile(descriptionFile, in: repository, while: "one-gate format") {
    $0 == text
  }
  try wanted.write(to: URL(fileURLWithPath: "\(repository)/\(descriptionFile)"))
  return true
}

func refuseADescriptionNotLaidOut(repository: String) throws {
  guard let (text, wanted) = try descriptionsLayout(repository: repository), text != wanted else {
    return
  }
  let lines = text.split(
    separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
  let others = wanted.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
  let first =
    zip(lines, others).enumerated().first { $0.element.0 != $0.element.1 }?.offset
    ?? min(lines.count, others.count)
  throw Refused(
    "\(descriptionFile):\(first + 1): the file is not laid out as the standard has it, from this line on: run "
      + "one-gate format")
}

private func descriptionsLayout(repository: String) throws -> (text: Data, wanted: Data)? {
  guard let text = FileManager.default.contents(atPath: "\(repository)/\(descriptionFile)") else {
    return nil
  }
  do {
    return (text, Data(laidOut(try jsonWithLines(text)).utf8))
  } catch {
    throw Refused("\(descriptionFile):\(error.line): \(error.why)")
  }
}
