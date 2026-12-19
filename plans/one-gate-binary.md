# Plan: one `gate` binary with subcommands, and a description of each repository's parts in place of its own program

Status: direction approved by the user, not built. For the agent that builds it: read AGENTS.md and README.md first;
this plan says what changes and why, and the code and its tests say the rest once it is built. When a stage lands,
this file says so; when the last one lands, this file goes.

## Why

Today `gate` builds a Swift package, `Gate/`, in each repository and runs the program it makes. Read on 2026-12-19, 15
repositories have one, and this is what that costs:

- The standard is not one. The 15 pin 10 versions of OneGate, from 0.26.0 to 0.35.2, and each holds its files to the
  rules of its pin: 10 of them lack the check for private repositories' names (0.33.7), though some of those are
  public.
- The same program is compiled in each: the standard, the runner and swift-syntax. On one machine 13 of the `.build`
  folders take 6.4 GB.
- The same steps are written in each: build, list the tests, run them, refuse a run that held fewer.
- Two programs are named `gate`, the launcher and each repository's. SwiftPM refuses a package graph with two targets
  of that name, and where only a product of OneGate has it, `swift build --product gate` in a repository's `Gate/`
  builds OneGate's program and says nothing (tried with Swift 6.4.3, native build system).

## The design

### One program

`gate` is OneGate's one product, installed on a machine, and every feature is a subcommand of it: `test`, `format`,
`standard`, `passed`, `reads`, `shipped`, `times`, `systems`, `simulator`, `gradle`, `test-main` and `private-names`.

- The library product `OneGate` goes, with `gateMain`, `TestCommand`, `Command` and every `public` made for a gate's
  code. `gate-launcher` becomes `gate`.
- `onegate-private-names` becomes `gate private-names`, with the same words, output and exit statuses. It was a program
  of its own so that no pin held it back, and there is no pin any more.
- `onegate-standard` goes: this repository gets a description too, and `make test` becomes `gate test` run by the
  program just built from the checkout, so that a fault in OneGate is met by its own gate.
- A repository adds no subcommand. What four of them have today (generate an API, serve test data, build a release) is
  a script or a program of that project, run by its own name. Two things they each wrote become OneGate's:
  - `gate test <part>...` runs the parts named, and `gate test --step <part>/<step> [--filter <text>]` one step, for
    work under way. Neither is recorded as a pass, and a filter that matches no test is refused.
  - `gate passed --here` asks whether this machine recorded a pass of the whole gate for the files as they are.

### One version on a machine

- No repository names a version of OneGate. The installed `gate` is the one that counts, `gate version` prints it, and
  each run's first line says it.
- An upgrade therefore holds every repository to the new rules at once. So that this is met before and not after,
  `gate standard --each <folder>` holds the tip of main of each clone in a folder to the standard and ends with the
  findings by repository; it runs before a version is tagged, and the version's notes give its counts.
- On GitHub, `gate-on-github.yml` is called at the branch `released`, which moves to each version's tag as the tag is
  pushed, and builds `gate` from the commit it was itself called at. A repository's workflow then names no version.

### What a repository keeps: `gate.json`

`gate.json` at the repository's root, named as the command that reads it. The container of the full run is made from
`gate.Dockerfile` beside it, where there is one: today's `Gate/Dockerfile` moved, its lines unchanged. `Gate/` goes, as
no Swift is left in it. The image is built with an empty folder as its context, as none of the six there are copies a
file in, and a `COPY` or `ADD` from the context is refused: the run's files reach the container as they do today.

```json
{
  "systems": ["linux", "macOS"],
  "lock": "example",
  "parts": [
    {
      "part": "server",
      "checks": [
        {
          "check": "build",
          "run": ["swift", "build", "--build-tests"],
          "in": "server",
          "fix": "the server does not build: mend the errors above"
        },
        {
          "check": "generated",
          "run": ["scripts/generate.sh"],
          "leaves-unchanged": ["server/API.generated.swift"],
          "fix": "keep the files it wrote again with the change"
        }
      ],
      "steps": [
        {
          "step": "unit",
          "why": "its tests compare README.md's example with the library's",
          "swift-test": "server",
          "reads": ["server", "README.md"]
        },
        {
          "step": "fuzz",
          "run": ["scripts/fuzz.sh", "{folder}"],
          "only-on": "linux",
          "only-in-all": true,
          "stops-after": 120,
          "reads": ["server"],
          "fix": "mend what the seed it prints fails on"
        }
      ]
    }
  ]
}
```

- JSON, as agents write it and read it: it has one way to write a value, its types are seen, no indentation carries
  meaning, and what an agent knows of it holds here with no exception. YAML would need rules of OneGate's own on what it
  may not hold (anchors, tags, `016` as 14), each to be learnt by being refused. `gate format` lays the file out.
- A reason stands in a `why`, which a part, a check and a step may have, as JSON holds no comment. It is better than
  one: it belongs to one entry, and the gate prints it with that entry's failure.
- The reader is strict JSON that keeps each value's line, as Foundation's decoder names no line for a key it does not
  know and lets a key given twice pass. It refuses a key given twice.
- Parts, checks and steps are lists, as they run in the order written, and JSON gives an object's keys no order.
- A key that is not known is refused with the known ones nearest to it. So are a step with two kinds or none, a name
  used twice, a `reads` that names no file, and a `needs` that names no earlier step. Each refusal gives the file, the
  line, what stands there, what was wanted and the text to write. `gate standard` reads the file first, so a mistake
  costs seconds.
- `reads` is required of every step. `"reads": "everything"` says that a step always runs, which leaving it out says
  today.
- What a step does is part of what it reads: its own entry, so that a change of another entry does not run it again.
  Today that is the whole source file that writes it.
- `{folder}` is the step's own temporary folder and `{udid}` the simulator made for it, as `gate simulator` has it.
  There is no other substitution, no condition and no loop: a step that needs one calls a program of the project.

Keys of a check and a step, beside its kind:

| key | says |
|---|---|
| `in`, `environment`, `stops-after` | the folder, variables added, the bound in seconds |
| `only-on`, `only-in-all`, `reads`, `ships` | as `on:`, `onlyInAll:`, `reads:` and `ships:` say today; `reads`, `only-in-all` and `ships` are a step's alone |
| `needs` | earlier steps of the part; where one failed, this one is not run and the run says why |
| `simulator` | the device, made for the step and deleted after it |
| `under` | a program of the project that the words are given to, for what must run beside them (a database, a server) |
| `why` | the reason for the entry, or for what it reads; printed when it fails |
| `fix` | what to do when it fails; required of `run` |

### The kinds

Each is what several gates wrote for themselves, taken into OneGate:

| kind | does | replaces |
|---|---|---|
| `run` | runs the words; `ends`, `prints` and `leaves-unchanged` say what else a pass is; `says` is the start of the output lines shown in the gate's own output | `passing`, `attempt` and a comparison, the stale-file checks, the planted fault a compiler must refuse |
| `swift-test` | runs a package's built tests, and refuses a run that held other than `swift test list` lists | the pair `swiftTests` and `refuseSwiftTestsOtherThan`, in all 13 gates of a Swift package |
| `xcodebuild-test` | runs a scheme's tests and reads its result bundle: none failed, as many ran as are declared, the skipped named | the ways four gates count xcodebuild's tests |
| `gradle-test` | runs a Gradle test task and reads its reports against the tests declared | `refuseKotlinTestsOtherThan` and the reading of its folder |
| `detekt` | detekt with its plant | `refuseADetektThatMissesThePlant` |
| `refuse-lines` | refuses each line that a pattern takes under some folders, but for the files named as exceptions | the line rules six gates wrote |

`swift-test` also takes `targets`, which makes one step of each test target. Each names its `reads`, or
`"reads": "its-sources"`, which is the target's folder and those of the targets it depends on, from
`swift package dump-package`, with `also` for the rest. A target the package has and the file does not name is refused,
as is one named that is gone; three gates hold this by hand today.

### Names

Every name is lowercase words joined by hyphens, whole words, with no alias and no second spelling. What it is named
after depends on what it is:

- A kind that runs one tool has that tool's command as its name, as it is typed: `swift test` is `swift-test`,
  `xcodebuild test` is `xcodebuild-test`, a Gradle test task `gradle-test`, `detekt` is `detekt`. An agent knows the
  tool by that name, meets it in the output and finds it by search. It is not named after the language: Gradle runs
  Kotlin's tests and Java's alike, and Swift's are run by two tools. A kind added later is named the same way
  (`node-test`, `playwright-test`).
- A kind that is OneGate's own says what it does, a verb first: `run`, `refuse-lines`. `refuse-` says that what it finds
  fails the gate.
- A subcommand that runs one tool has the tool's name too (`gate gradle`). The others keep the names they have, which
  the repositories' documents and the machines' schedules hold.
- A part is named for what it holds of the project (`server`), and a check or a step for what it shows (`unit`,
  `generated`), never for the tool, which its kind says already.

### What a description cannot say

Some checks are one project's alone: rules on its source, how it tells an unreachable test host from a failed test, a
case by case trial of its scripts. They stay compiled Swift, but as that project's own code, not the gate's:

- A check of the project's files or scripts is an ordinary test in a test target of the project, run by `swift-test`
  with its own `reads`. The largest gate, 7,251 lines that try a repository's scripts one by one, becomes such a
  package.
- A program that judges sources is a product of the project's own package, run by `run`. Two gates already do this.
- That such a program is itself tested before it is trusted, which `gate test` does today for all of `Gate/`, is then
  for the project to write: a check that runs its tests, above the check that uses it. OneGate cannot see that it is
  missing, so the README says it.

## Stages

Each is committed once `make test` passes, and the Mac's part by `make mac`.

### Stage 1: `gate` runs `gate.json`

- The reader of the file, each refusal above held by a test that gives the text and compares the whole message.
- `gate` with a `gate.json` runs it itself. With a `Gate/Package.swift` it builds and starts that program as
  today, so a repository not yet moved goes on with its pin. With both it refuses and names the one to delete.
- The kind `run`, every key of the first table, and records and passes kept for a step by its entry and its `reads`.
- The full run's container from `gate.Dockerfile` for a repository with a `gate.json`, from `Gate/Dockerfile` for one
  not yet moved.
- `gate reads` names `gate.json` and the line of the step whose `reads` miss a path.

### Stage 2: the other kinds, tried on three repositories before anything is tagged

- The kinds of the second table, and `gate test <part>`, `--step`, `--filter` and `gate passed --here`.
- To try on the Mac first, as `xcodebuild-test` rests on it: whether `xcodebuild -enumerate-tests` lists a scheme's tests
  without running them. Where it does not, the count is of the tests the sources declare, as two gates count now.
- Three repositories are written as descriptions, each on a branch: TypedHTML, the simplest of those with per-target
  steps; vigil, with the most code of its own among the public ones; and one whose `reads` are computed.
- For each, on one tree, the old gate and the new one are compared: the same parts and steps, the same number of tests
  in each, and one fault planted per check and per step, which both refuse. A difference is mended in OneGate, or
  stated here with its reason. What any of the 15 gates does that the tables do not cover is added here before stage 3.

### Stage 3: the version

- The products and names that go, as above, and `gate private-names`, `gate standard --each` and `gate version`.
- `gate test-main` reads no pin of a moved repository; `oldestPin` stays for the others until stage 5.
- `gate-on-github.yml` builds from the commit it was called at. Whether the workflow can read that commit is tried in a
  run on GitHub before the branch `released` is made; where it cannot, the workflow asks for the newest tag.
- README.md is written anew around the description. Its keys and kinds are generated from the reader's own table, or
  held to it by a test.
- A minor version is tagged. Its notes say in this order: install `gate`, change each call of `onegate-private-names`,
  then move each repository.

### Stage 4: the repositories move

Each by its own session, one at a time, with the comparison of stage 2, its workflow at `released`, and its documents
that name a command of its old gate corrected. The one whose gate tries its scripts goes last, as it is the most work.

### Stage 5: what is left goes

Once no repository has a `Gate/Package.swift`: the building of a repository's program, `oldestPin` and its like, and the
record of a gate's own tests. `gate` then refuses a `Gate/Package.swift` and names the description to write.

## What gets worse, and is accepted

- A mistake in `gate.json` is refused by OneGate's reader and not by the Swift compiler, so each refusal must be as
  exact as a compiler's. That is why stage 1 compares whole messages.
- A new rule can stop every repository on the day of an upgrade. `gate standard --each` before the tag makes that day a
  known amount of work.
- A repository's old commit is gated by today's rules, so an old tree that passed may be refused when run again. A pass
  recorded on origin stands, as `gate passed` reads the note and runs nothing.
