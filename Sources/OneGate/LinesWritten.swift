import Foundation

/// Writes a list that a program of git's is to read into a new `file`: `line` of each of `items`, and a line's end behind it.
/// `bytesReadAtOnce` are gathered at a time, as the whole of a list's lines would be held beside the list, twice or more,
/// and a push may have some ten thousand commits.
func write<Items: Sequence>(
  eachLineOf items: Items, to file: String, _ line: (Items.Element) -> String
) throws {
  try Data().write(to: URL(fileURLWithPath: file))
  let written = try FileHandle(forWritingTo: URL(fileURLWithPath: file))
  var some: [UInt8] = []
  for item in items {
    some += line(item).utf8
    some.append(UInt8(ascii: "\n"))
    if some.count >= bytesReadAtOnce {
      try written.write(contentsOf: some)
      some.removeAll(keepingCapacity: true)
    }
  }
  try written.write(contentsOf: some)
  try written.close()
}
