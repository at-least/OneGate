/// `onegate running`: a line for each run of a gate on this machine, its process's number and its words, and nothing
/// where none runs, so that a program that waits for them looks for no process by a name of its own. A run of every step
/// on Linux has a second line, of the program in its container. One that is `--unattended` is the run it starts, whose lines
/// stand for both. A run by a repository's `Gate/` package counts too, as repositories move one at a time.
package func gatesRunning() throws -> [String] {
  // not ps, which on macOS no program in a sandbox may start, as it is setuid root; -a takes in on macOS what started
  // this program, which a gate may be
  let words = ["pgrep", "-afl", " (test|reads)( |$)"]
  let (end, text) = try attempt(words)
  // what pgrep ends with where it finds none
  if end == .exited(1) { return [] }
  guard end == .exited(0) else {
    throw Refused(
      "the gates that run are not known: \(words.joined(separator: " ")) \(end): \(text)")
  }
  return gatesRunning(among: text)
}

/// `processes` is a line for each, its number and its words. `onegate test-main` and what starts a gate (a shell, strace,
/// `onegate test --all --note --unattended`) are none.
func gatesRunning(among processes: String) -> [String] {
  let gate = /^\d+ +(?:Gate\/\.build\/debug\/gate|(?:\S*\/)?onegate) (?:test|reads)(?: |$)/
  return processes.split(separator: "\n").map { String($0.drop(while: \.isWhitespace)) }
    .filter { $0.contains(gate) && !$0.split(separator: " ").contains(Run.unattended[...]) }
}
