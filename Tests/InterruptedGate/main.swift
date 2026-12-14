import Foundation
import GateRun

// A gate asked to end, as Ctrl-C does, while its part runs: in a step's wait (`step`), between a program's start and
// its wait (`before-wait`), in a step's own work (`in-process`), or after its last step (`check`). The part's defer
// must still run its program, a program running must get the signal, and nothing after must run.
cleanUpWhenInterrupted()
let place = CommandLine.arguments.dropFirst().first ?? ""
let forwarded = CommandLine.arguments.dropFirst(2).first ?? "/dev/null"
/// Writes `forwarded` when it gets SIGINT; asks the gate to end first when `asks`.
func program(asks: Bool) -> [String] {
  let script = """
    trap 'echo forwarded > "$1"; exit 1' INT
    : > "$1.ready"
    \(asks ? "kill -INT $PPID" : "")
    i=0; while [ $i -lt 200 ]; do sleep 0.05; i=$((i + 1)); done
    """
  return ["sh", "-c", script, "sh", forwarded]
}
let part = Part("held", holds: "nothing") { steps in
  // a program, which must run to its end though the gate was asked to end
  defer { try? run(["echo", "cleaned up"]) }
  if place == "step" {
    try steps.step("waits") { try run(program(asks: true)) }
    try steps.step("after") { print("after ran") }
  } else if place == "before-wait" {
    try steps.step("waits") {
      let running = try Running(program(asks: false))
      // once the shell's trap is set
      while !FileManager.default.fileExists(atPath: forwarded + ".ready") { usleep(10_000) }
      raise(SIGINT)
      _ = try running.wait()
    }
    try steps.step("after") { print("after ran") }
  } else if place == "in-process" {
    try steps.step("raises") { raise(SIGINT) }
    try steps.step("after") { print("after ran") }
  } else {
    try steps.step("first") {}
    try run(["sh", "-c", "kill -INT $PPID"])
  }
}
let next = Part("next", holds: "nothing") { _ in print("after ran") }
exit(
  runGate([part, next], repository: FileManager.default.currentDirectoryPath, run: .whole) {
    print($0)
  })
