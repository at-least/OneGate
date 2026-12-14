/// One pass of a formatter can leave a file the next pass changes again.
public func rewriteUntilUnchanged(by tool: String, _ pass: () throws -> String?) throws {
  var said = ""
  for _ in 1...4 {
    guard let changed = try pass() else { return }
    said = changed
  }
  let fix =
    "\(tool) still changed a file on its fourth pass: git diff shows what that pass changed; write it in a shape "
    + "\(tool) leaves as it is"
  throw Refused(said.isEmpty ? fix : "\(said)\n\(fix)")
}

public func refuseFilesSwiftFormatWouldChange(_ files: [String], fix: String) throws {
  let (end, output) = try attempt(
    ["swift", "format", "lint", "--strict", "--parallel"] + (try given(files, to: "swift-format")))
  guard end == .exited(0), output.isEmpty else {
    throw Refused("\(output)\nthe layout of the files above is not swift-format's: \(fix)")
  }
}

public func rewriteBySwiftFormat(_ files: [String]) throws {
  try passing(
    ["swift", "format", "format", "--in-place", "--parallel"]
      + (try given(files, to: "swift-format")),
    fix: "mend what swift-format says above")
}

public func refuseFilesKtfmtWouldChange(
  _ files: [String], jarFolder: String, options: [String] = [], fix: String
) throws {
  let words = try ktfmt(
    files, jarFolder: jarFolder, options: ["--dry-run", "--set-exit-if-changed"] + options)
  if let changed = try ktfmtChanged(attempt(words), files: files) {
    throw Refused("\(changed)\nktfmt would change the files above: \(fix)")
  }
}

public func rewriteByKtfmt(_ files: [String], jarFolder: String, options: [String] = []) throws {
  let words = try ktfmt(files, jarFolder: jarFolder, options: ["--set-exit-if-changed"] + options)
  try rewriteUntilUnchanged(by: "ktfmt") { try ktfmtChanged(attempt(words), files: files) }
}

private func ktfmt(_ files: [String], jarFolder: String, options: [String]) throws -> [String] {
  let files = try given(files, to: "ktfmt")
  return ["java", "-jar", try Jar.ktfmt.fetched(into: jarFolder), "--kotlinlang-style"] + options
    + files
}

/// ktfmt ends with 1 as well when it cannot read a file or java fails, so an end of 1 is a change only when each
/// line names one of `files`, `Done formatting <file>` or, dry, the file alone, and one names one.
func ktfmtChanged(_ run: (end: End, text: String), files: [String]) throws -> String? {
  if run.end == .exited(0) { return nil }
  let named = Set(files + files.map { "Done formatting \($0)" })
  let lines = run.text.split(separator: "\n")
  let changed = !lines.isEmpty && lines.allSatisfy { named.contains(String($0)) }
  guard run.end == .exited(1), changed else {
    let said = "ktfmt ended with \(run.end): mend what it says above"
    let why = why(run.text)
    throw Refused(why.isEmpty ? said : "\(why)\n\(said)")
  }
  return run.text
}

/// A check of no file holds nothing.
private func given(_ files: [String], to tool: String) throws -> [String] {
  guard !files.isEmpty else {
    throw Refused("\(tool) was given no file: the list of the files to lay out came out empty")
  }
  return files
}
