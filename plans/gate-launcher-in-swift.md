# Plan: `gate` in Swift, and `onegate-background` as its `gate test-main`

Status: Stage 1 and Stage 2 landed; Stage 3 pending. For the agent that builds it: read AGENTS.md and README.md first; this plan
says what changes and why, and the code and its tests say the rest once it is built. When a stage lands, this file
says so; when the last one lands, this file goes.

## Why

- `bin/gate` is a 90-line shell script. Its signal handling, its build failure messages and the module-cache hint can
  be checked only by reading it; in Swift each is held by a test, as the rest of OneGate is.
- `onegate-background` is a second program with a name that says when it runs, not what it does. It works across a
  folder of clones, outside any repository's `Gate/`, which is what the launcher is too: one program, one name.

## What stays

The launcher's contract with each repository's `Gate/`: build its `gate` product with the native build system and run
it from the checkout's root with the words given. Every repository keeps pinning its own OneGate version, and a
launcher of a later version runs a gate of any pin from `oldestPin` on.

## Stage 1: the launcher in Swift, doing what `bin/gate` does (landed)

- A library target `GateLauncher` (testable, as `OneGateBackground` is) and an executable target and product
  `gate-launcher` (installed as `gate`; SwiftPM refuses a target or resolves `--product gate` to OneGate's own product
  when a consumer `Gate/Package.swift` declares `.executableTarget(name: "gate", ...)`).
- The same behavior and the same words of each message as `bin/gate` today:
  - unset `GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY`;
  - with no `swift` on the PATH, `~/.local/share/swiftly/bin` put first; still none: the message and exit 1;
  - the root by `git rev-parse --show-toplevel`, its status and message kept on failure;
  - no `Gate/Package.swift`: the message and exit 1;
  - `swift build --package-path Gate --product gate --build-system native --quiet`, its output kept; HUP, INT or TERM
    during the build ends the build and exits 129, 130 or 143 with the message that no check and no step ran;
  - a failed build: its output, then the message with its exit status, and the module-cache hint where the output has
    "was compiled with module cache path";
  - on success, any build output to stderr, then `execv` of `Gate/.build/debug/gate` with the words, so the repository's
    program gets the signals from then on.
- The tests that hold `bin/gate` today (Tests/OneGateAcceptance/GateCommandTests.swift and others that name it) hold the
  Swift launcher instead, one test per behavior above, the signal ones by sending the signal on purpose mid-build.
- The container of Linux's full run (Sources/OneGate/Container.swift) copies `bin/gate` from OneGate's source into the
  container today. It copies instead the launcher the host runs (the file `~/.local/bin/gate` resolves to), so the
  launcher is built with `--static-swift-stdlib` on Linux to run in the container's image. A repository pinning an
  older OneGate copies its own `bin/gate` as before, untouched.
- `bin/gate` goes. README's install line (`curl … bin/gate`) becomes the build from a version's tag, as
  `onegate-background`'s is:
  `swift build --package-path <source> --configuration release --product gate-launcher` (`--build-system native
  --static-swift-stdlib` on Linux), then `install` into `~/.local/bin/gate`. "It knows no version" becomes: the
  launcher has a version; the contract above does not change with it.

## Stage 2: `gate test-main` replaces `onegate-background` (landed)

- `gate test-main <folder> [--tell <program>] [--alert <program>] [--watch <ssh host>] [--ci all|<repository>]
  [--repository <folder>]` does what `onegate-background` does today, with the same options, by the same
  `OneGateBackground` library. The launcher handles `test-main` itself, before looking for a checkout; every other word
  goes to the repository's gate as in stage 1.
- `gate` alone prints the launcher's own commands (`test-main`), then, inside a checkout with `Gate/`, the repository's
  list as today; outside one, it says there is no repository here and so no repository command.
- A repository's own command named `test-main` would never be reached: OneGate refuses one when it builds the gate,
  with the message naming the command and saying the launcher owns that word.
- The `onegate-background` product, its target and its name go everywhere in this repository (README's section and
  its examples, comments such as Background.swift's "as bin/gate starts each gate"). No alias stays.
- Its runs still call each clone's gate by `gate` on the PATH (`gate` in Background.swift), now the launcher itself.

## Stage 3: the version

- A minor version (the next after the latest tag), tagged once `make test` passes on Linux and `make mac` on the Mac,
  as AGENTS.md says. Its notes tell users, in this order: build and install the `gate` launcher from the tag (it
  replaces `bin/gate` and `onegate-background`), then change each schedule that started `onegate-background
  <folder> …` to `gate test-main <folder> …`. The machines' own schedules and install scripts live in the user's other
  repository and are changed there, not here.

## Each stage

- `make test` passes before its commit; `make mac` before the tag.
- Commit messages in this repository's style; trailers `Gate:` (the commands run and the key output line) and
  `Untested:`, then `Co-Authored-By: agy (gemini-4-neon-high)`.
- This repository is public: no file, test or commit message names a private repository or a machine of the user's.
