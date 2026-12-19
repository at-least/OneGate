/// `onegate running`: a line for each run of a gate on this machine, its process's number and its words, and nothing
/// where none runs, so that a program that waits for them looks for no process by a name of its own. A run of every step
/// on Linux has a second line, of the program in its container. A run by a repository's `Gate/` package counts too, as
/// repositories move one at a time.
package func gatesRunning() throws -> [String] {
  gatesRunning(among: try answer(["ps", "-A", "-ww", "-o", "pid=,args="]))
}

/// `processes` is a line for each, its number and its words. `onegate test-main` and what starts a gate (a shell, strace)
/// are none.
func gatesRunning(among processes: String) -> [String] {
  let gate = /^\d+ +(?:Gate\/\.build\/debug\/gate|(?:\S*\/)?onegate) (?:test|reads)(?: |$)/
  return processes.split(separator: "\n").map { String($0.drop(while: \.isWhitespace)) }
    .filter { $0.contains(gate) }
}
