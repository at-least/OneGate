/// How many passes of a formatter a file may take before it is left as it is: one pass can leave a file the next pass
/// changes again.
private let formatterPasses = 4

/// One pass of a formatter can leave a file the next pass changes again.
func rewriteUntilUnchanged(by tool: String, _ pass: () throws -> String?) throws {
  var said = ""
  for _ in 1...formatterPasses {
    guard let changed = try pass() else { return }
    said = changed
  }
  let fix =
    "\(tool) still changed a file on its pass \(formatterPasses): git diff shows what that pass changed; write it in a shape "
    + "\(tool) leaves as it is"
  throw Refused(said.isEmpty ? fix : "\(said)\n\(fix)")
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
