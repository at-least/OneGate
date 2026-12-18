import Foundation
import Yams

/// Where a YAML file stops parsing, as its parser says: the line and column, and the parser's own words.
struct YAMLNotParsed: Error {
  let line: Int?
  let column: Int?
  let problem: String

  /// `line 2, column 17: …`, or the parser's words alone where it gave no place.
  var said: String {
    guard let line else { return problem }
    return "line \(line)\(column.map { ", column \($0)" } ?? ""): \(problem)"
  }
}

/// The resolver xcodegen reads a project.yml by (its `loadYamlDictionary`): Yams' own, of YAML 1.1, but for null, so
/// `~` and an empty value are strings. A plain number is YAML 1.1's: `016` is the octal 14, `0x12` 18, `1_6` 16 and
/// `18:30` 1110 (base 60), and `018`, which no octal spells, the float 18.0. A quoted value is a string as written.
let xcodegenResolver = Resolver.default.removing(.null)

/// A YAML file's one document as libyaml reads it, the parser xcodegen reads a project.yml by (through Yams): its
/// comments, quotes, tags and anchors left to the parser, an alias given its anchor's node, and a key written twice in
/// one mapping refused, as the reader would take one of the two. Each plain scalar's tag (a string, a whole number, a
/// float) is the one `resolver` gives it: a project.yml's `xcodegenResolver`. Nil for a file of no document.
func parsedYAML(_ text: String, by resolver: Resolver) throws(YAMLNotParsed) -> Node? {
  do {
    return try Yams.compose(yaml: text, resolver)
  } catch let error as YamlError {
    throw notParsed(error, in: text)
  } catch {
    throw YAMLNotParsed(line: nil, column: nil, problem: "\(error)")
  }
}

private func notParsed(_ error: YamlError, in text: String) -> YAMLNotParsed {
  switch error {
  case .scanner(let context, let problem, let mark, _),
    .parser(let context, let problem, let mark, _),
    .composer(let context, let problem, let mark, _):
    let stoppedWhile =
      context.map { "\($0.text) (line \($0.mark.line), column \($0.mark.column)): " } ?? ""
    return YAMLNotParsed(line: mark.line, column: mark.column, problem: stoppedWhile + problem)
  case .duplicatedKeysInMapping(let duplicates, let context):
    return YAMLNotParsed(
      line: context.mark.line, column: context.mark.column,
      problem:
        "\(duplicates.joined(separator: ", ")) is written twice in one mapping, where a reader takes one of "
        + "the two (xcodegen the later): keep one")
  case .reader(let problem, let offset, _, _):
    // the offset counts characters of the text
    let line = offset.map { text.prefix($0).filter { $0 == "\n" }.count + 1 }
    return YAMLNotParsed(line: line, column: nil, problem: problem)
  default:
    return YAMLNotParsed(line: nil, column: nil, problem: "\(error)")
  }
}

/// A key of a mapping, its name as a string, with its value.
struct YAMLEntry {
  let name: String
  let key: Node
  let value: Node

  /// The line the key is written on, which a refusal names.
  var line: Int { key.mark?.line ?? 0 }
}

/// The keys of a mapping as the reader of a spec takes them (Yams' `load`, which xcodegen reads a project.yml by): a
/// merge key (`<<: *base`, or a list of such) gives the keys of the mappings it names, and a key the mapping writes
/// itself, or an earlier mapping of the list, is taken over a later one. A key is named as `load` names it
/// (`String.construct`): a scalar by its string, a mapping by its value key's (`=`) value, so `? {=: NAME}` is the key
/// NAME; a key that gives no name (a list) is left out, as `load` stops on it and xcodegen reads no spec at all.
func entries(of mapping: Node.Mapping) -> [YAMLEntry] {
  var merged: [(key: Node, value: Node)] = []
  var own: [(key: Node, value: Node)] = []
  for pair in mapping {
    guard isMergeKey(pair.key) else {
      own.append(pair)
      continue
    }
    switch pair.value {
    case .mapping(let base):
      merged += entries(of: base).map { ($0.key, $0.value) }
    case .sequence(let bases):
      // the earliest of the list is taken over the later, so it comes last
      for base in bases.reversed() {
        if case .mapping(let base) = base { merged += entries(of: base).map { ($0.key, $0.value) } }
      }
    default:
      continue
    }
  }
  var taken: [String: Int] = [:]
  var result: [YAMLEntry] = []
  for (key, value) in merged + own {
    guard let name = String.construct(from: key) else { continue }
    let entry = YAMLEntry(name: name, key: key, value: value)
    if let at = taken[name] {
      result[at] = entry
    } else {
      taken[name] = result.count
      result.append(entry)
    }
  }
  return result
}

/// A key `<<` written plain, which the parser resolves to YAML's merge.
private func isMergeKey(_ key: Node) -> Bool { hasTag(key, .merge) }

/// Whether the tag a node's resolver gave it, or the one it is written with (`!!int`), is `name`: a tag's name is
/// Yams' own, its raw value public.
func hasTag(_ node: Node, _ name: Tag.Name) -> Bool { node.tag.rawValue == name.rawValue }

/// The value of the key `name` in a node that is a mapping, as `entries(of:)` takes it.
func yamlValue(of name: String, in node: Node?) -> Node? {
  guard case .mapping(let mapping) = node else { return nil }
  return entries(of: mapping).first { $0.name == name }?.value
}

/// The string of a node that is a scalar.
func yamlString(_ node: Node?) -> String? { node?.scalar?.string }

/// Every scalar a node holds, itself or in its lists and mappings, keys too.
func scalars(in node: Node) -> [Node.Scalar] {
  switch node {
  case .scalar(let scalar): [scalar]
  case .sequence(let sequence): sequence.flatMap(scalars(in:))
  case .mapping(let mapping): mapping.flatMap { scalars(in: $0.key) + scalars(in: $0.value) }
  case .alias: []
  }
}

/// A node as a refusal shows it, on one line: a list as `[a, b]`, a mapping as `{k: v}`.
func yamlWritten(_ node: Node) -> String {
  switch node {
  // a line break of a value over lines shown as \n, so the refusal stays on one line
  case .scalar(let scalar): scalar.string.replacingOccurrences(of: "\n", with: "\\n")
  case .sequence(let sequence): "[\(sequence.map(yamlWritten).joined(separator: ", "))]"
  case .mapping(let mapping):
    "{\(mapping.map { "\(yamlWritten($0.key)): \(yamlWritten($0.value))" }.joined(separator: ", "))}"
  case .alias(let alias): "*\(alias.anchor)"
  }
}

/// The line of each merge key (`<<`) a node holds, at any depth.
func linesOfMergeKeys(in node: Node) -> [Int] {
  switch node {
  case .scalar, .alias: []
  case .sequence(let sequence): sequence.flatMap(linesOfMergeKeys(in:))
  case .mapping(let mapping):
    mapping.flatMap { pair in
      (isMergeKey(pair.key) ? [pair.key.mark?.line ?? 0] : []) + linesOfMergeKeys(in: pair.value)
    }
  }
}
