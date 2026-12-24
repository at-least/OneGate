import Foundation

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

/// Runs a formatter on `files` files, which its words name, and refuses a run that did not read each
/// (`refuseARunThatDidNotRead`). `copies` is a folder in which some of those files stand as copies: it is
/// taken off what the formatter says, so that its words name the file to mend.
func attemptLayout(
  by formatter: String, _ words: [String], files: Int, in repository: String,
  copies: String? = nil
) throws -> (end: End, text: String) {
  let (end, log) = try attempt(words, in: repository)
  // of both, as each formatter says on a stream of its own choice what it did and what it could not
  var run = (end: end, text: log.asOneLog)
  if let copies { run.text = run.text.replacing("\(copies)/", with: "") }
  try refuseARunThatDidNotRead(formatter, run, files: files, openAtOnce: try openFilesAllowed())
  return run
}

/// Runs a formatter that writes the files its words name, `files` of them, as it lays them out; `fix` is for what it
/// says it cannot, and `copies` as `attemptLayout` takes it.
func layOut(
  by formatter: String, _ words: [String], files: Int, in repository: String,
  copies: String? = nil, fix: String
) throws {
  let run = try attemptLayout(
    by: formatter, words, files: files, in: repository, copies: copies)
  guard run.end == .exited(0) else {
    throw Refused(
      failure(run.text, why: why(run.text), said: "\(formatter) ended with \(run.end): \(fix)"),
      end: run.end)
  }
}

/// Refuses the run of a formatter that crashed, was ended or could not open a file, with its own words: what it says
/// then is not to be told as files to lay out another way. A crash may show in its words alone, as the `swift` a
/// toolchain's manager puts on the PATH ends with 1 after one.
func refuseARunThatDidNotRead(
  _ formatter: String, _ run: (end: End, text: String), files: Int, openAtOnce: rlim_t
) throws {
  // what swift-format says of a file that does not open, shfmt, ruff as it checks and as it writes, and Biome's findings
  let unopened = run.text.contains(
    /(?m)^(?:<unknown>: error: Unable to open |open \.\/.*: |(?:.*: io: |error: Failed to (?:read|write) ).* \(os error \d+\)$|.* \[fs\/io\]$)/
  )
  let crashed =
    switch run.end {
    // over 128 is a shell's status for a program a signal ended; Swift's backtrace begins with that line, whether it
    // comes to its end or not
    case .exited(let status): status > 128 || run.text.contains(/(?m)^\*\*\* Signal \d+:/)
    case .signaled: true
    case .stopped: false
    }
  let what: String
  switch (run.end, crashed, unopened) {
  case (.stopped, _, _): what = "\(formatter) ended with \(run.end)"
  case (_, true, true):
    what = "\(formatter) could not open a file and crashed, and ended with \(run.end)"
  case (_, true, false): what = "\(formatter) crashed, and ended with \(run.end)"
  case (_, false, true): what = "\(formatter) could not open a file, and ended with \(run.end)"
  case (_, false, false): return
  }
  let next =
    if case .stopped = run.end {
      ""
    } else if run.text.isEmpty {
      ". It printed nothing, so its cause is not known: look at whether the machine's memory ran out, as a signal 9 often "
        + "comes of that"
    } else {
      ". It was given \(files) files, and a program of this run may hold \(openAtOnce) open at once: where the files are "
        + "nearly as many or more, \(howToAllowMoreOpenFiles); otherwise the cause is in its own words above, as a file it "
        + "may not read"
    }
  throw Refused(
    failure(
      run.text, why: why(run.text),
      said: "\(what); this run does not tell how the files are laid out\(next)"),
    end: run.end)
}
