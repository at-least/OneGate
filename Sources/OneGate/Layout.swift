// The layout of the files written by hand: swift-format's, by the .swift-format a file's folder or one above it
// holds, and ktfmt's, in the Kotlin coding conventions' style. A gate gives the files: what a writer generates is in
// its writer's layout, held by its tests.

/// Runs `pass` again until it changes no file: one pass of a formatter can leave a file the next pass changes again.
/// `pass` rewrites the files and answers nil when it changed none, or what the formatter said of the files it
/// changed, which the refusal of a fourth pass that still changed one holds.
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

/// Refuses `files` when swift-format's lint, every finding an error, reports any, with what it reported and `fix`.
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

/// Refuses `files` when ktfmt, the jar kept in `jarFolder`, would change any, with ktfmt's `options` after its style.
public func refuseFilesKtfmtWouldChange(
  _ files: [String], jarFolder: String, options: [String] = [], fix: String
) throws {
  let words = try ktfmt(
    files, jarFolder: jarFolder, options: ["--dry-run", "--set-exit-if-changed"] + options)
  if let changed = try ktfmtChanged(attempt(words), files: files) {
    throw Refused("\(changed)\nktfmt would change the files above: \(fix)")
  }
}

/// Rewrites `files` in ktfmt's layout, the jar kept in `jarFolder`, with ktfmt's `options` after its style, again
/// until a pass changes none.
public func rewriteByKtfmt(_ files: [String], jarFolder: String, options: [String] = []) throws {
  let words = try ktfmt(files, jarFolder: jarFolder, options: ["--set-exit-if-changed"] + options)
  try rewriteUntilUnchanged(by: "ktfmt") { try ktfmtChanged(attempt(words), files: files) }
}

/// The words that run ktfmt in the Kotlin coding conventions' style (4-space indent, 100 columns) on `files`.
private func ktfmt(_ files: [String], jarFolder: String, options: [String]) throws -> [String] {
  let files = try given(files, to: "ktfmt")
  return ["java", "-jar", try Jar.ktfmt.fetched(into: jarFolder), "--kotlinlang-style"] + options
    + files
}

/// What a run of ktfmt with `--set-exit-if-changed` said of the files it changed, or would change with `--dry-run`:
/// nil when it ended with 0. It ends with 1 as well when it cannot read a file, or when java fails, so an end of 1 is
/// a change only when each line names one of `files`, `Done formatting <file>` or, dry, the file alone; any other
/// run is refused with its lines.
func ktfmtChanged(_ run: (end: End, text: String), files: [String]) throws -> String? {
  if run.end == .exited(0) { return nil }
  let named = Set(files + files.map { "Done formatting \($0)" })
  let changed = run.text.split(separator: "\n").allSatisfy { named.contains(String($0)) }
  guard run.end == .exited(1), changed else {
    let said = "ktfmt ended with \(run.end): mend what it says above"
    let why = why(run.text)
    throw Refused(why.isEmpty ? said : "\(why)\n\(said)")
  }
  return run.text
}

/// `files`, refused when there are none: a check of no file holds nothing.
private func given(_ files: [String], to tool: String) throws -> [String] {
  guard !files.isEmpty else {
    throw Refused("\(tool) was given no file: the list of the files to lay out came out empty")
  }
  return files
}
