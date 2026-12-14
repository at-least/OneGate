# GateRun

What a repository's gate is made of, in Swift: a gate is a list of parts, and a part runs its checks (format, build,
rule checks) first and its test steps after them. A check that fails ends the gate where it is, as its writer mends it
in seconds; every test step runs to its end, so one run shows every failure, and the gate's last line names each step
that failed. Each test step says how many seconds it took.

```swift
import GateRun

let server = Part("server", holds: "its tests") { steps in
  try run(["swift", "build", "--build-tests"])  // a check: throwing ends the gate
  try steps.step("unit") { try run(["swift", "test"]) }  // a test step: noted, and the next one runs
}
exit(runGate([server]) { line in print(line) })
```

- `run`, `answer` and `attempt` start a program with `posix_spawnp`, in the folder given or this process's, and refuse,
  return the output of, or report how it ended; `Running` starts one, can signal it, and waits for it later, or for a
  time. A program starts with no signal blocked or ignored, whatever this process blocks or ignores.
- `cleanUpWhenInterrupted()` passes SIGINT, SIGTERM and SIGHUP on to the program being waited for and refuses its
  wait. `step` then throws, so the part unwinds and its `defer`s clean up what it made (a folder, a server, a copy on another machine)
  before the gate exits.
- `refuseADetektConfigurationOtherThan(shared:project:)` refuses a Kotlin project's `detekt.yml` that is not the shared
  configuration byte for byte.

Add it to a gate's own package, which declares `.macOS(.v26)` or later, so the project's package does not resolve it:

```swift
.package(url: "https://github.com/newlix/GateRun.git", exact: "0.1.0")
```

`make test` is this repository's gate: the layout by `swift format`, then the tests, run on Linux and on a Mac before
a version is tagged.
