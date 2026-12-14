import Foundation
import GateRun

// A gate asked to end, as Ctrl-C does, while its part runs: in a step (`step`), or after its last step (`check`). The
// part's defer must still run, the step's program must get the signal, and nothing after must run.
cleanUpWhenInterrupted()
let place = CommandLine.arguments.dropFirst().first ?? ""
let forwarded = CommandLine.arguments.dropFirst(2).first ?? "/dev/null"
let part = Part("held", holds: "nothing") { steps in
  defer { print("cleaned up") }
  if place == "step" {
    try steps.step("waits") {
      let program = """
        trap 'echo forwarded > "$1"; exit 1' INT
        kill -INT $PPID
        i=0; while [ $i -lt 200 ]; do sleep 0.05; i=$((i + 1)); done
        """
      try run(["sh", "-c", program, "sh", forwarded])
    }
    try steps.step("after") { print("after ran") }
  } else {
    try steps.step("first") {}
    try run(["sh", "-c", "kill -INT $PPID"])
  }
}
let next = Part("next", holds: "nothing") { _ in print("after ran") }
exit(runGate([part, next]) { print($0) })
