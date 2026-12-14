import Foundation
import OneGate

// A gate asked to end, as Ctrl-C does, while its part runs: in a step's wait (`step`), between a program's start and
// its wait (`before-wait`), in a wait of a time (`wait-up-to`), in a step whose program's group outlives it
// (`group`), in a step's own work (`in-process`), in a check's program after the last step (`check`), in a check's
// own work (`check-in-process`), in a part's defer after its last step (`defer`), in the part's own code before a
// check (`between`) or a step (`between-step`), or in a step of a part that asked for its folder (`folder`), whose
// path it prints, which must be gone after; or one it locked, which cannot be removed (`folder-locked`). The part's
// defer must still run its program, a program running must get the signal, and nothing after must run. Asked twice (`twice`), it ends at once. Nothing here asks for the
// signals to be handled: the gate does. Asked nothing (`passes`), it passes, gating the repository it runs in whatever
// git variables it is given. In a wait begun after the signal, of a program that ignores it
// (`before-wait-ignored`), the program is killed with its group. Started with no PATH (`no-path`), it runs a program
// and gates nothing. What the gate answered is printed, and the process ends with it. Given a place of exitOnError,
// it runs work that answers (`answers`), throws (`throws`) or throws after a signal (`throws-signalled`), and gates
// nothing; given `says`, it gates a part whose step fails with the lines said by OneGate's own say. Given `finds` and
// a program's name, it prints where programOnPath finds it on this process's PATH. Given `says-then-killed`, it says a
// line and is killed.
let place = CommandLine.arguments.dropFirst().first ?? ""
if place == "no-path" {
  do {
    try run(["true"])
    exit(0)
  } catch {
    print(error)
    exit(1)
  }
}
if place == "finds" {
  print(exitOnError { try programOnPath(CommandLine.arguments.dropFirst(2).first ?? "") })
  exit(0)
}
if place == "answers" {
  print("answered \(exitOnError { 7 })")
  exit(0)
}
if place == "throws" {
  exitOnError { throw Refused("planted") }
  print("after ran")
  exit(0)
}
if place == "throws-signalled" {
  exitOnError {
    // a program first, as the first program started handles the signals
    try run(["true"])
    raise(SIGINT)
    try refuseIfInterrupted()
  }
  print("after ran")
  exit(0)
}
if place == "says-then-killed" {
  say(.passed("said before the kill"))
  raise(SIGKILL)
}
if place == "says" {
  let part = Part("said") { (steps) throws(PartStopped) in
    try steps.check("passes") {}
    try steps.step("fails") { throw Refused("planted") }
  }
  exit(runGate([part], repository: FileManager.default.currentDirectoryPath, run: .whole))
}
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
let part = Part("held") { (steps) throws(PartStopped) in
  // a program, which must run to its end though the gate was asked to end
  defer { try? run(["echo", "cleaned up"]) }
  if place == "step" {
    try steps.step("waits") { try run(program(asks: true)) }
    try steps.step("after") { print("after ran") }
  } else if place == "before-wait-ignored" {
    try steps.step("waits") {
      let running = try Running([
        "sh", "-c", #"trap '' INT; : > "$1.ready"; sleep 60"#, "sh", forwarded,
      ])
      while !FileManager.default.fileExists(atPath: forwarded + ".ready") { usleep(10_000) }
      raise(SIGINT)
      _ = try running.wait()
    }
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
  } else if place == "group" {
    // a process of the step's program's group, which ends half a second after the program and then writes
    let late = """
      sh -c ': > "$1.ready"; while kill -0 "$2" 2>/dev/null; do sleep 0.05; done; sleep 0.5; echo late > "$1"' \
        sh "$1" $$ &
      # once that process runs, with SIGINT ignored as a background one is
      while [ ! -e "$1.ready" ]; do sleep 0.01; done
      kill -INT $PPID
      wait
      """
    try steps.step("waits") { try run(["sh", "-c", late, "sh", forwarded]) }
  } else if place == "wait-up-to" {
    try steps.step("waits") {
      // the program asks the gate to end once the gate says it is about to wait; one sent before the wait began would
      // be no wait's to refuse
      let script = """
        trap 'echo forwarded > "$1"; exit 1' INT
        while [ ! -e "$1.waiting" ]; do sleep 0.01; done
        kill -INT $PPID
        i=0; while [ $i -lt 200 ]; do sleep 0.05; i=$((i + 1)); done
        """
      let running = try Running(["sh", "-c", script, "sh", forwarded])
      try Data().write(to: URL(fileURLWithPath: forwarded + ".waiting"))
      _ = try running.wait(upTo: 10)
      print("wait returned")
    }
    try steps.step("after") { print("after ran") }
  } else if place == "twice" {
    // the program outlives the first signal, so the gate waits for its group when the second comes
    let script = """
      trap '' INT
      echo $$ > "$1"
      kill -INT $PPID
      sleep 0.3
      kill -INT $PPID
      sleep 10
      """
    try steps.step("waits") { try run(["sh", "-c", script, "sh", forwarded]) }
  } else if place == "in-process" {
    try steps.step("raises") { raise(SIGINT) }
    try steps.step("after") { print("after ran") }
  } else if place == "check-in-process" {
    try steps.check("raises") { raise(SIGINT) }
    try steps.check("after") { print("after ran") }
  } else if place == "defer" {
    defer { raise(SIGINT) }
    try steps.step("first") {}
  } else if place == "between" {
    raise(SIGINT)
    try steps.check("after") { print("after ran") }
  } else if place == "between-step" {
    raise(SIGINT)
    try steps.step("after") { print("after ran") }
  } else if place == "folder" || place == "folder-locked" {
    let folder = try steps.folder
    print("folder \(folder)")
    try steps.step("raises") {
      if place == "folder-locked" {
        try FileManager.default.createDirectory(
          atPath: "\(folder)/locked/inside", withIntermediateDirectories: true)
        try FileManager.default.setAttributes(
          [.posixPermissions: 0o555], ofItemAtPath: "\(folder)/locked")
      }
      raise(SIGINT)
    }
  } else if place == "passes" {
    try steps.step("first") {}
  } else {
    try steps.step("first") {}
    try steps.check("signals") { try run(["sh", "-c", "kill -INT $PPID"]) }
  }
}
let next = Part("next") { _ in print("after ran") }
let status = runGate(
  [part, next], repository: FileManager.default.currentDirectoryPath, run: .whole
) { print($0) }
// what the gate answered reaches its caller, which ends with it
print("runGate answered \(status)")
exit(status)
