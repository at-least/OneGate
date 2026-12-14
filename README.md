# GateRun

What a repository's gate is made of, in Swift: a gate is a list of parts, and a part runs its checks (format, build,
rule checks) first and its test steps after them. A check that fails ends the gate where it is, as its writer mends it
in seconds; every test step runs to its end, so one run shows every failure, and the gate's last line names each step
that failed. Each test step says how many seconds it took.

```swift
import GateRun

let server = Part("server", holds: "its tests") { steps in
  try run(["swift", "build", "--build-tests"], in: "server")  // a check: throwing ends the gate
  // a test step: noted, and the next one runs; a quick run skips it when nothing under server/ changed
  try steps.step("unit", reads: ["server"]) { try run(["swift", "test"], in: "server") }
}
exit(runGate([server], repository: ".", run: .whole) { line in print(line) })
```

- `.whole` runs every check and every test step, unless the tree of the repository's files (uncommitted and untracked
  ones too, the tree their commit would have) already passed the same parts on this system: it then says so and runs
  nothing. A pass is recorded for the tree in git's own folder (`gate-records/<tree>`), which the clone's worktrees
  share; a pass while files changed is recorded for no tree. Deleting the record runs the gate again. A repository
  with a submodule, or with files git is told to take as unchanged, has a tree that may not be its files: no record
  is read or written there.
- `.quick(gate:)` is a builder's own check, never the gate: every check, and the test steps whose `reads` hold a path
  changed since the branch left main, uncommitted and untracked files counted. A step that declares no `reads` always
  runs, and a change in `gate`, the gate's own folder, runs every step. It records nothing, as a step that names too
  few paths would be skipped unseen; its last line says what it skipped. Every run refuses a `reads` path that names
  no file of the repository (paths are from its root, as `git ls-files` prints them), and a part name that is not one
  word.

- `run`, `answer` and `attempt` start a program with `posix_spawnp`, in the folder given or this process's, and refuse,
  return the output of, or report how it ended; `Running` starts one, can signal it, and waits for it later, or for a
  time. A program starts in a process group of its own, which a signal to it reaches whole, with no signal blocked or
  ignored, whatever this process blocks or ignores.
- `cleanUpWhenInterrupted()` passes SIGINT, SIGTERM and SIGHUP on to every program started and not waited for, and
  refuses the wait under way once every process of that program's group has ended (killed after 10 seconds). `step` then throws, so the part unwinds and its `defer`s clean up what it made (a folder, a server, a copy on another machine)
  before the gate exits. A program the cleanup starts runs to its end, unless another signal comes.
- `refuseADetektConfigurationOtherThan(shared:project:)` refuses a Kotlin project's `detekt.yml` that is not the shared
  configuration byte for byte.

Add it to a gate's own package, which declares `.macOS(.v26)` or later, so the project's package does not resolve it:

```swift
.package(url: "https://github.com/newlix/GateRun.git", exact: "0.2.0")
```

`make test` is this repository's gate: the layout by `swift format`, then the tests, run on Linux and on a Mac before
a version is tagged.
