import Foundation

@testable import OneGate

/// What `work` makes, and where it throws, the end of this process with the error said.
func exitOnError<Made>(_ work: () throws -> Made) -> Made {
  do {
    return try work()
  } catch {
    if let status = interruptedStatus {
      sayHowASignalEndedIt()
      exit(status)
    }
    say(.failed("gate: \(error)"))
    exit(1)
  }
}

/// A test's simulators, of what xcrun the PATH holds, whatever the system.
func simulators(heldIn holds: String) -> SimulatorPlaces {
  SimulatorPlaces(
    holds: holds, turn: "\(holds)-turn/\(simulatorTurn).lock", pause: 0, onlyOn: nil)
}

// Nothing here asks for the signals to be handled: the gate does.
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
if place == "holds-lock" {
  // holds the lock named, says so in the file given, and ends; where a second file is given, once that is there, or a
  // minute later, so that none is left of a test that failed
  let words = CommandLine.arguments.dropFirst(2)
  exitOnError { try holdTheGateLock(named: words.first ?? "") }
  exitOnError { try Data().write(to: URL(fileURLWithPath: words.dropFirst().first ?? "")) }
  if let other = words.dropFirst(2).first {
    let limit = ContinuousClock.now + .seconds(60)
    while !FileManager.default.fileExists(atPath: other), ContinuousClock.now < limit {
      usleep(10_000)
    }
  }
  exit(0)
}
if place == "waits-for-lock" {
  // waits for the lock named, a SIGTERM going to another thread than the one that waits, as macOS may give it
  let name = CommandLine.arguments.dropFirst(2).first ?? ""
  exit(
    saidWhenSignalled {
      Thread.detachNewThread { while true { sleep(60) } }
      var held = sigset_t()
      unsafe sigemptyset(&held)
      unsafe sigaddset(&held, SIGTERM)
      unsafe pthread_sigmask(SIG_BLOCK, &held, nil)
      exitOnError { try holdTheGateLock(named: name) }
      return 0
    })
}
if place == "gives-way" {
  // holds the lock named as the background's run does, says so in the file given, and ends when another run waits
  let words = CommandLine.arguments.dropFirst(2)
  giveWayToOtherRuns()
  let part = Part("held") { (steps) throws(PartStopped) in
    try steps.step("waits") {
      try Data().write(to: URL(fileURLWithPath: words.dropFirst().first ?? ""))
      try run(["sleep", "60"])
    }
  }
  exitOnError { try holdTheGateLock(named: words.first ?? "") }
  exit(runGate([part], repository: FileManager.default.currentDirectoryPath, run: .all))
}
if place == "finds" {
  print(exitOnError { try programOnPath(CommandLine.arguments.dropFirst(2).first ?? "") })
  exit(0)
}
if place == "says-then-killed" {
  say(.passed("said before the kill"))
  raise(SIGKILL)
}
if place == "simulator" {
  // a simulator held in the folder given, for the words after
  let words = Array(CommandLine.arguments.dropFirst(2))
  exit(
    exitOnError {
      try runOnASimulator(
        "iPhone 17 Pro", iOS: .newest, Array(words.dropFirst()), in: simulators(heldIn: words[0]),
        say: say)
    })
}
if place == "steps-on-simulators" {
  // every step of the folder's onegate.json, their simulators held in the folder given; with a lock's name after it, as
  // the background's run does, which gives way to another that waits for that lock
  let words = Array(CommandLine.arguments.dropFirst(2))
  let repository = FileManager.default.currentDirectoryPath
  let parts = exitOnError {
    if let lock = words.dropFirst().first {
      giveWayToOtherRuns()
      try holdTheGateLock(named: lock)
    }
    return try descriptionOfTheGate(in: repository, asked: ["test"])
      .gateParts(simulators: simulators(heldIn: words[0]))
  }
  exit(saidWhenSignalled { runGate(parts, repository: repository, run: .all) })
}
if place == "deletes-simulator" {
  // deletes the simulator named after the folder, as a gate does, in a few seconds where nothing answers
  let name = CommandLine.arguments.dropFirst(3).first ?? ""
  let left = deleteAll(named: name, bounds: DeletionBounds(act: 1, whole: 2), say: say).left
  print(left ?? "none is left")
  exit(left == nil ? 0 : 1)
}
if place == "says" {
  let part = Part("said") { (steps) throws(PartStopped) in
    try steps.check("passes") {}
    try steps.step("fails") { throw Refused("planted") }
  }
  exit(runGate([part], repository: FileManager.default.currentDirectoryPath, run: .all))
}
/// What a signal's lines are read of: a step that waits for a program, sent the signal by its name, or by the gate itself.
if place == "private-names" {
  // a commit's message read as onegate private-names reads it, GitHub's list given
  exit(
    privateNamesMain(
      Array(CommandLine.arguments.dropFirst(2)), say: say,
      privateRepositories: { [PrivateRepository("owner/kite", nameMayBeSaid: false)] }))
}
if place == "ended-by" {
  let by = CommandLine.arguments.dropFirst(2).first ?? ""
  let part = Part("held") { (steps) throws(PartStopped) in
    let folder = try steps.folder
    print("folder \(folder)")
    try steps.step("first", reads: ["a"]) {}
    try steps.step("waits") {
      switch by {
      case "itself":
        try run(["true"])
        kill(getpid(), SIGTERM)
      case "told":
        let script = #"echo "a program is given ${ONEGATE_PLACE:-no place}"; kill -TERM $PPID"#
        try run(["sh", "-c", script])
      case "twice":
        try run(["sh", "-c", "trap '' INT; kill -INT $PPID; sleep 0.3; kill -TERM $PPID; sleep 60"])
      default:
        // a shell may start a program in the moment it holds a signal back, which that program then never gets
        try run(["sh", "-c", "kill -\(by) $PPID; while :; do :; done"])
      }
    }
  }
  let repository = FileManager.default.currentDirectoryPath
  exit(saidWhenSignalled { runGate([part], repository: repository, run: .all) })
}
let forwarded = CommandLine.arguments.dropFirst(2).first ?? "/dev/null"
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
    let script = """
      # the second once the gate has passed the first on, as two of one kind that wait are given as one; each sleep is
      # waited for by wait, which a signal ends, as a shell may drop one that comes while it runs a program
      trap ': >"$1.passed"' INT
      echo $$ > "$1"
      kill -INT $PPID
      n=0
      until [ -e "$1.passed" ]; do n=$((n + 1)); [ $n -lt 6000 ] || exit 3; sleep 0.05 & wait $!; done
      trap '' INT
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
  [part, next], repository: FileManager.default.currentDirectoryPath, run: .all
) { print($0) }
print("runGate answered \(status)")
exit(status)
