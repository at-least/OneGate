# OneGate

Agents write this project entirely, and it is fully optimized for agent vibe coding and debugging.

What a repository's gate is made of, in Swift: a gate is a list of parts, and a part runs its checks (build, rule
checks) first and its test steps after them. A check that fails ends the gate where it is, as its writer mends it
in seconds; every test step runs to its end, so one run shows every failure, and the gate's last line names each step
that failed. Each check and test step says how many seconds it took, and a part that passed names them in its last
line.

A repository's gate is a Swift package at `Gate/` in its checkout, which pins OneGate's version. Its parts and checks
are a library, so a test target can import them, as `gate test` runs the gate's own tests first and refuses a package
with none; the program `gate` is the library's `gateMain`:

```swift
// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [
  .treatAllWarnings(as: .error), .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .strictMemorySafety(),
]

let package = Package(
  name: "Gate", platforms: [.macOS(.v26)],
  dependencies: [.package(url: "https://github.com/at-least/OneGate.git", exact: "0.35.6")],
  targets: [
    .target(name: "ServerGate", dependencies: ["OneGate"], swiftSettings: strict),
    .executableTarget(
      name: "gate", dependencies: ["ServerGate", "OneGate"], swiftSettings: strict),
    .testTarget(name: "ServerGateTests", dependencies: ["ServerGate"], swiftSettings: strict),
  ])
```

and `Sources/gate/main.swift`, the test's parts and the gate's other commands:

```swift
import OneGate

let server = Part("server") { (steps) throws(PartStopped) in
  // a check: failing ends the gate
  try steps.check("build") { try run(["swift", "build", "--build-tests"], in: "server") }
  // a test step: noted, and the next one runs; a run of the changed steps skips it when nothing under server/ changed
  try steps.step("unit", reads: ["server"]) { try run(["swift", "test"], in: "server") }
}
gateMain(
  // every system the test runs on
  on: [.linux],
  test: TestCommand { _ in [server] },
  commands: [
    Command("generate") { _, _ in try run(["swift", "run", "GenerateAPI"], in: "server") }
  ])
```

`gate`, built from this repository's `gate-launcher` product and installed on each machine as `gate`, builds that
package's program and runs it from the checkout's root with the words given. The launcher has a version, and its
contract with `Gate/` does not change with it, so each repository moves to a new OneGate on its own; it clears git's
variables first, so a git hook's `gate` finds the folder's repository. It builds with the native build system, which
does nothing in a second when nothing changed, and a build left by a folder the gate moved from is named, with its fix.

- `gate test` and `gate test --all` run the gate. The repository is held to the standard (below), and then the
  gate's own tests are built and run, as what runs the steps is tested before it is trusted with them; either
  failing, no part runs. Their pass is recorded for the tree of `Gate/` on
  this system, so a run with nothing changed there does not run them again. A test that takes words of its own (the
  parts to run, a Mac's ssh host) names their usage in `TestCommand(words:)`, and its `parts` makes the parts from
  them and refuses what it does not take, its refusal followed by the usage; one that takes none is given none.
  `parts` runs before the gate's tests, so what holds the machine for the run (a lock, a probe of another machine)
  goes there. Then a public repository is refused what would name one of its owner's private ones once pushed:
  `refuseNamesOfPrivateRepositories` in Sources/OneGate/PrivateNames.swift says what it reads, what it passes over
  and where it looks for none. And every repository is refused a commit a push would publish whose message does not
  end with the trailers `trailersOfACommit` in Sources/OneGate/Trailers.swift as git reads them:
  `refuseMessagesWithoutTheirTrailers` there says the form. And while a plan stands in `plans/`, a change outside it
  waits until the commit that added the plan has a finished plan review noted on origin by commit-review, or one that
  failed for its reviewer's spent quota, which the run says:
  `refuseWorkOnPlansNotReviewed` in Sources/OneGate/Plans.swift says what counts and what it fetches.
- `gate passed [<commit>]` (HEAD unless given) asks whether the whole gate passed for a commit, on every system
  `gateMain(on:)` names: it says each system's pass and refuses when one is missing, naming it, so a release or a
  library's tag asks it. It reads what `gate test --all --note` wrote on each system: a git note on the commit, the
  record's line (`Linux, Swift 6.4.3: server; left to macOS: app`), in a ref of that system's own
  (`refs/notes/gate/linux`), pushed to origin. `--note` takes a run of every part, so no word that picks among them (one
  whose usage starts with `[`), and files that are committed. `gate systems` prints the systems. A `gate test` on
  another system is refused, and so is a part left to one that `on` does not name. `gate passed` also refuses what each
  system left to the other, as a part an `#if os` hides from one of them. It speaks of the commit alone: a
  release that builds the checkout's files as they lie asks `git status --porcelain` itself.
- `gate shipped <folder>` copies into the folder the files a passed `gate test --all` of the tree of HEAD's commit
  built and tested on this machine, for a deploy that builds nothing again (below, by `Shipped`).
- `gate times` says how long the last runs of `gate test --all` took, for each system and kind of machine (`GitHub's, 4
  cores`): each run, the newest one's steps beside the middle of what they took before, and its slowest tests, as many as `slowestKept` in Sources/OneGate/Times.swift, by
  the lines Swift Testing and XCTest end a test with. Every such run that ran a step keeps its times in the clone, whether it
  passed or failed, and `--note` adds them to its commit on origin (`refs/notes/gate-times/linux`), which changes nothing
  of how the run ended. One that a signal or its bound ended keeps none: each step's seconds are in what it printed. Tests
  run side by side, so a test's time holds what it waited for the others; and one GitHub machine may be twice as fast as
  the next, so a trend of several runs is worth a look where a single one is not. No run fails for its times.
- `gateMain(on:frozen:…)` names each file that may never change, by its path from the root, and the SHA-256 it must keep
  (`["server/sql/001.sql": "<sha256sum's>"]`): a migration that ran in production, whose database compares its bytes.
  `gate test` refuses one that changed or is gone, and holds it to nothing else of the standard, as the mend of a
  finding would change it; `gate format` leaves it alone.
- `gateMain(on:simulatorKeepers:…)` names the files of the one repository that keeps a Mac's own simulators
  (`["bin/simulators-clean"]`), which the rule on simulators, below, leaves; a file in which that rule finds nothing is
  refused there. A project's tests take OneGate's simulators and need it not.
- `gate <command> <words> [flags]` runs one of `commands`: a `Command` names its words, each given once and in order
  (`words: ["<filter>"]`), and the flags it may take after them (`flags: ["--in-debian"]`). Its work is given the
  words and `Flags`, read by name, `flags["--in-debian"]`; reading a name the command does not declare stops the gate,
  as a misspelled flag would read as never given.
- `gate gradle <folder> <Gradle's words>` runs a Gradle task by hand as a gate runs it, `gradleByHand` in
  Sources/OneGate/Commands.swift: the folder's `gradlew` with OneGate's init script first (`gradle(_:)`, below), so a
  hand run holds what `gate test` holds; `./gradlew` alone builds without it. Its output is the command's, and it ends
  with Gradle's status.
- `gate format` lays out the Swift, the Kotlin, the TypeScript, the JavaScript, the CSS, the Python and the shell the standard checks, as the
  standard has them. `gate standard` holds the files to the standard as `gate test` does first, with the gate's own
  `gateMain` settings, for a mend's next look in seconds, and runs neither the gate's own tests nor a step.
- Any other word, an empty word, a word a command does not take, a word that starts with `--` where a command takes a
  word (a flag, so a value cannot), and `gate` alone are refused with every command's usage (`gate` alone prints the
  launcher's own `test-main` command first, then the repository's list inside a checkout with `Gate/`, or says there is
  no repository here).

Every repository is held to one standard, OneGate's, and keeps no configuration of its own: a file that `configurationsOfTheStandard` or `configurationsOfTheStandardByStart`
in Sources/OneGate/Standard.swift names, and a table of a `pyproject.toml`, `setup.cfg` or `tox.ini` (`[tool.ruff]`,
`[flake8]`), anywhere in it is refused.
`gate test` refuses, before anything is built, all of these in one run (but the findings of a linter that waits for the
layout or for tsc):

- A text of any kind that tells a decision by who made it and when, the word user, audit or 使用者 and a date (`user <date>`, `使用者決策 <date>`; a log of what was done puts the date first): it states
  the design, and the reason beside it.
- Swift that swift-format, every finding an error, reports by the configuration OneGate holds: swift-format's layout
  and every rule on but the two that ask a doc comment for a human reader's shape. `gate format` rewrites the layout;
  a finding it leaves (a `.forEach`, an `x!`) is mended by hand. A `swift-format-ignore` comment is refused, as an
  exception a file writes for itself.
- Swift that one of OneGate's own rules on its syntax reports (`Sources/OneGate/SwiftRules.swift`), each finding with what
  mends it on the next line:
  - `one-condition-per-expect`: an `#expect` or `#require` of conditions joined by `&&` or `||`, whose failure prints no
    value. Each condition is a line of its own, one that guards the next a `try #require`.
  - `test-decides`: an `#expect` in a function that is no `@Test`. It returns the value, and the test compares it; a
    `#require` in a setup or a wait, which throws, stands.
  - `no-crash-in-tests`: an `x!`, `try!`, `as!`, `fatalError`, `precondition` or `preconditionFailure` in a file that
    imports Testing or XCTest, as it ends the process and every other test's result with it. The body of an exit test
    (`#expect(processExitsWith:)`) may.
  - `environment-at-entry`: `ProcessInfo.processInfo.environment`, `getenv`, `setenv` or `unsetenv` outside `main.swift`,
    the file of the `@main` type, a `Package.swift`, a test and a file named `Environment.swift`, which a target that
    starts programs has.
  - `sharing-is-checked`: `@unchecked Sendable`, `@preconcurrency import`, and `nonisolated(unsafe)` but of a `let` whose
    written type is a pointer of the standard library's (`OpaquePointer`, `UnsafeMutablePointer<…>?`), as the compiler does
    not check what threads share of the value they name, and only warns of the types of a module so imported. State that threads share is in a `Mutex` or an `Atomic`, which a final
    class holds in a `let` and is then `Sendable`; what one thread uses at a time is no `Sendable` and is given over
    through a `Mutex<Value?>`. A system class whose subclass must say `@unchecked Sendable` again (`JSONDecoder`,
    `Operation`) is held by a type of one's own, and not subclassed. What a pointer points to is not checked.
  - `swift-testing`: `import XCTest` outside a folder whose name ends in `UITests`.
  - `no-c-varargs`, in a gate whose `gateMain(on:)` names macOS: `String(format:…)` (`String.init(format:…)`,
    `Foundation.String(format:…)`, with `arguments:` too), which takes C's varargs. macOS's Foundation marks it unsafe
    and Linux's does not, so under the strict memory safety every target has it fails the build on the Mac alone. The
    text is built in Swift (`String(n, radix: 16)` padded, `x.formatted(.number.precision(.fractionLength(2)))`). One
    marked `unsafe` stands, as only what Linux does not build can mark it: an app's localized format, or the
    `#if canImport(Darwin)` clause of a split whose `#else` holds the bare call. One in a clause that no Apple SDK
    surely builds stands too: the systems are `appleSystems` in Sources/OneGate/SwiftRules.swift and the conditions it
    reads are `value(of:on:)`'s there, and any other condition counts as built. The Mac builds iOS's as well as its
    own, so the `#else` of an `#if os(macOS)` is refused.
- Kotlin (`.kt`, `.kts`) that ktfmt in the Kotlin coding conventions' style would change, on Linux, where Java and
  Android's builds run; on macOS no Kotlin's layout is checked. A suppression written in a file,
  `@Suppress`, `@SuppressWarnings` or `@kotlin.Suppress` of any use-site target, its names on one line or more, is
  refused on every system for each name it gives but a compiler warning's, which is named in capitals
  (`DEPRECATION`): a detekt rule (`TooGenericExceptionCaught`), Android lint's, and a name given by a constant. The code
  is mended, and a rule that fights the design is OneGate's configuration to change. A hand-written file named
  `.generated.kt`, which detekt's configuration leaves out, is refused.
- A `tsconfig.json` without these `compilerOptions`, best read in the refusal, which prints the lines to write: every
  check the compiler has that no program needs to be without, and `erasableSyntaxOnly`, as node and Playwright run
  TypeScript with its types stripped. They stand in the file, so `tsc` run by hand reports what the gate does; what
  takes one away (`"strictNullChecks": false`, `noCheck`) is refused.

  ```json
  "strict": true,
  "noUncheckedIndexedAccess": true,
  "exactOptionalPropertyTypes": true,
  "noImplicitOverride": true,
  "noImplicitReturns": true,
  "noFallthroughCasesInSwitch": true,
  "noPropertyAccessFromIndexSignature": true,
  "noUnusedLocals": true,
  "noUnusedParameters": true,
  "noUncheckedSideEffectImports": true,
  "allowUnreachableCode": false,
  "allowUnusedLabels": false,
  "erasableSyntaxOnly": true,
  "verbatimModuleSyntax": true,
  "allowImportingTsExtensions": true,
  "noEmit": true
  ```

- TypeScript (`.ts`, `.tsx`, `.mts`, `.cts`) that tsc reports over each `tsconfig.json`, or that is in no
  `tsconfig.json`'s program, as nothing else compiles it. A fault in a package's own declarations is not reported, a
  `tsconfig.json` has no `references`, as no program here writes the output they need, and a `.d.ts` written by hand is
  checked, so `skipLibCheck` is refused beside one.
- TypeScript and JavaScript that oxlint reports by the configuration OneGate holds (`Sources/OneGate/TypeScriptRules.swift`):
  typescript-eslint's strictTypeChecked and ESLint's recommended rules, oxlint's correctness rules, and those that leave
  one way to write a thing or have what is implicit written out (a return type, a comparison with null in a condition,
  every case of a switch). No `as` (but `as const`) and no default export (but in a tool's `*.config.ts`) is taken. The
  rules that read types see the packages' too, so a Playwright call not awaited is named: JavaScript that imports a
  module is therefore refused unless it is in a `tsconfig.json`'s program (`"allowJs": true`) and every import of it
  has types, from a package its `package.json` names (`@types/node` for node's own), and every parameter one, in a
  `@param` comment where the call gives none; `node:test`'s `test` is awaited
  by its runner. In JavaScript, which has no types to write, the rules that ask for one are off, and a name nothing
  defines is found (one another script defines is read as `globalThis.htmx`). A finding stands with its rule and, on the
  next line, what mends it. `process.env` is read in a file named `environment.ts` or a tool's `*.config.ts` alone.
  node's assertions are imported as `import assert from "node:assert/strict"`, and `assert.ok` and `assert` hold a
  message that says what was got, as a condition alone fails without it; ast-grep holds that one, as oxlint has no rule
  for it, and that a promise which ends in `.catch(…)` is awaited or has `void` before it.
- CSS that Stylelint reports by the configuration OneGate holds: what a browser drops with no word, as a value its
  property does not take, or a custom property or an animation no stylesheet defines. The definitions are read from every
  stylesheet of the repository and those an `@import` reaches, a package's among them; one a script or a `style`
  attribute sets is declared with `@property`. Tailwind's at-rules are known.
- TypeScript, JavaScript and CSS not laid out as Biome does by `biomeConfiguration` in Sources/OneGate/TypeScriptRules.swift, imports sorted. `gate format`
  rewrites it, a number in a custom property's value too (`0.30` to `0.3`), so a test of one compares values, not text.
- A comment that turns a check off in its file, as `exceptions` in Sources/OneGate/TypeScript.swift reads one
  (`@ts-ignore`, `eslint-disable`), as an exception a file writes for itself. A test that tsc refuses a line is written
  in a file named `*.refused.ts`, each such line under `// @ts-expect-error: why`, which tsc reports when the line
  compiles; oxlint does not read that file, and one that holds none, or that another file names, is refused.

  The tools are OneGate's, each at one version and checked by its sum, fetched once to `~/.cache/onegate/tools`, so a
  repository keeps none of them among its packages. Stylelint runs on node, so a repository that holds CSS needs node and
  npm on the PATH. tsc and oxlint read the packages' types: where a `package-lock.json` stands above a file checked and
  no `node_modules` beside it, the gate runs `npm ci --ignore-scripts` there and says so; where that install fails or a
  signal ends it, the gate deletes what it had made. A `node_modules` that is there is never replaced: one that is not
  what the lock names is refused, and `npm ci` is the writer's to run.
- Python (`.py`, `.pyi`, `.pyw`, and any file whose first line names python or `uv run`) that ruff reports by the configuration
  OneGate holds (`Sources/OneGate/Python.swift`): every stable rule but those listed there with why, checked for
  the Python `pythonVersion` in Sources/OneGate/Python.swift names, Debian's; that is not laid out as `ruff format`
  does by `ruffConfiguration` in Sources/OneGate/Python.swift, imports sorted, which `gate format`
  rewrites; or that basedpyright reports with every check on but those listed there. Every parameter's type is written,
  and a value of no known type (`json.loads`) is given its own where it comes in, by `cast`. While such a type is
  missing, the findings that follow from it (`reportUnknown…`) are counted and not listed.
- A Python import that is not of Python's own, of a file beside the script or under the folder of the nearest
  `pyproject.toml` or another of its uv workspace, or of a package that `pyproject.toml` names. A package of the machine's
  and a module git ignores are none of these, so every checkout gives the same. The packages are read from the `.venv`
  beside the `uv.lock`, the `pyproject.toml`'s own or its workspace's: where there is none the gate runs `uv sync --locked`
  with every group and no extra, the repository's own projects not built, and says so, which needs uv on the PATH, and
  deletes what it had made where that install fails or a signal ends it; one that lacks what `uv.lock` names is refused.
  A package with no types, or of another system's alone, has those of the names used written in
  `typings/<package>/__init__.pyi`. basedpyright runs on node.
- Shell (`.sh`, `.bash`, and any file whose first line names a shell, but Gradle's `gradlew`) that shellcheck
  reports, its optional checks on but those listed with why in `Sources/OneGate/Shell.swift`; that is not laid out as
  shfmt does by `shfmtStyle` in Sources/OneGate/Shell.swift, which `gate format` rewrites; or whose first line is another shell's than `sh`'s and not `#!/usr/bin/env bash`. A
  script that is run has `set -euo pipefail` (or `set -Eeuo pipefail`) as its first command, one of `sh` `set -eu`, and none turns these off.
- A Python comment or decorator that turns a check off, as `refuseExceptionsInPython` in Sources/OneGate/Python.swift
  reads one (`# noqa`, `@no_type_check`), or `# shellcheck disable=`, as an exception a file writes for itself. `# shellcheck shell=` and `source=` tell shellcheck
  what it cannot see, and are taken.
- A package of any `Package.swift` that sets another language mode than Swift 6, and a Swift target of one built with
  other Swift settings than `standardSwiftSettings` in Sources/OneGate/Standard.swift, each unconditioned. A manifest
  cannot import OneGate, so each writes them (`let strict`, above) and the gate reads every target's, as `swift package
  dump-package` describes them. The settings of `settingsBeyondTheStandard` in Sources/OneGate/Standard.swift may be added, as none takes a
  check away, each with why there. Of them, `.treatWarning("ExplicitSendable", as: .error)` has each public type say
  whether it is `Sendable` (`: Sendable`, or `: ~Sendable`): a target that a `.library` product names must have it, and
  so must each target of the package that one depends on, as without it a type that does not say is first refused in
  the package that shares it.

  A target of C alone takes none, and a target in no folder is refused.
- A `Package.swift` whose `platforms` name no macOS (but of a package with no library whose gate runs on Linux alone), a system older than `lowestSystems` in Sources/OneGate/Standard.swift names, or no iOS where a file of its
  targets has `#if os(iOS)` or imports UIKit, and a target of an Xcode project for an older one: `Mutex` is from those
  two on. Any newer one may be asked for, but a library's is the lowest that any app taking it can have. A spec writes
  the versions under `options: deploymentTarget:`, by system, and a target that alone needs a newer one in its
  `settings`; a target's own `deploymentTarget`, which names no system, is refused. A version is read as xcodegen
  reads it: a plain number by YAML 1.1, so `016` is the octal 14 and `0x12` is 18, and under `deploymentTarget`,
  where xcodegen leaves a whole number out, `iOS: 18` is refused; write each version quoted, `"18.0"`.
- An Xcode project written any way but as XcodeGen's `project.yml`: a `.xcodeproj` or `.xcworkspace` git holds, and a
  spec named otherwise, are refused on every system, and the generated project is left to `.gitignore`. The spec
  holds the settings itself, so on every system it is refused when it includes another spec, names an xcconfig
  (`configFiles`), runs a command as it is generated, reads the environment (`${…}`), gives a build rule, or sets
  a setting below, or a deployment target, under a condition (`[sdk=…]`, `[arch=…]`) or to another setting's value (`$(…)`, but
  `$(inherited)`). The spec is read by libyaml, the parser xcodegen reads it by (through Yams): a value whole,
  over any lines, an alias as its anchor's value, a merge key's (`<<`) keys as the mapping's own and a key ending
  in `:REPLACE` as the key it replaces; a spec that does
  not parse, or writes a key twice in one mapping (of which xcodegen takes the later), is refused at the line its
  parser names. On macOS, where Xcode is, each spec is generated by
  xcodegen into a folder of the run's own (its local packages found from the spec's folder, derived data kept
  there, the checkout left as it was), and every target, in every configuration, must resolve by `xcodebuild
  -showBuildSettings` to these settings, best written once at the top of the spec:

  ```yaml
  settings:
    base:
      SWIFT_VERSION: "6.0"
      SWIFT_TREAT_WARNINGS_AS_ERRORS: YES
      SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY: YES
      SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY: YES
      SWIFT_UPCOMING_FEATURE_INTERNAL_IMPORTS_BY_DEFAULT: YES
      SWIFT_STRICT_MEMORY_SAFETY: YES
  ```

  `SWIFT_SUPPRESS_WARNINGS` in any value but `NO` or none, `SWIFT_EXEC`, an `OTHER_SWIFT_FLAGS` that holds anything but compilation conditions
  (`-D NAME`) and Xcode's own flags of a test bundle, and a Swift file's own `compilerFlags` are refused. A gate's
  `xcodebuild` given one of these settings, or `MACOSX_DEPLOYMENT_TARGET` or `IPHONEOS_DEPLOYMENT_TARGET` (conditioned too), `-xcconfig` or `XCODE_XCCONFIG_FILE` is refused as it
  starts, after `env` or `xcrun` too, and so is one in a shell's line, whose words OneGate does not read. On Linux
  `gate test` says the settings are left to a run on macOS. The settings are what is held, not every warning: warnings
  as errors has been seen to leave actor-isolation warnings as warnings in an Xcode build.

- A simulator of a project's own, in any file but a document, `AGENTS.md` excepted, as an agent follows it: `xcrun simctl`
  with `create`, `clone`, `boot`, `erase`, `delete` or `shutdown`, or a variable in the verb's place, its words a list
  or a line; `bootstatus -b`, which boots; and an xcodebuild `-destination` that picks one by `name=`. A line that is a
  comment is not read. A gate's program is refused for the same as it starts, its words resolved by then, and so is an
  xcodebuild that tests on `iphonesimulator` with no destination. `withSimulator` or `gate simulator`, below, gives
  one; what is done on it (`simctl install`, `launch`, `spawn`, `ui`, `reboot`, `bootstatus` with no `-b`, which waits
  for it) is the project's.

The files checked are every file git lists, tracked or not ignored, but those no one writes by hand, as `filesWrittenByHand` in Sources/OneGate/Standard.swift says: one whose first
line says so (`// Code generated … DO NOT EDIT.`, read by `isGenerated` in Sources/OneGate/Standard.swift), one published minified (`.min.js`, `.min.css`), a symbolic link, one
whose `filter` attribute is `git-crypt`, as a refusal would print a line of the secret where the checkout is unlocked, one
in a hidden folder (but for a simulator, and who decided a thing, looked for there too) and one in a `testdata` folder. `gate format` leaves the same files alone, so a record a program writes
keeps the form it was written in by that first line.
The standard's pass is recorded for the tree, so a run on files that met it checks nothing again. A gate names no
command `format`, `gradle`, `passed`, `reads`, `shipped`, `simulator`, `standard`, `systems`, `test` or `times`, which are OneGate's,
nor `test-main`, which the `gate` launcher owns.

A test step too slow for each commit, or one that takes another machine, is left to the full run by
`try steps.step("linux", reads: [ … ], onlyInAll: true) { … }`: `gate test` skips it and says so, but where it failed for
the last commit's files, so that its mend is tried.

What ships is built once, by the full run, and tested there as it ships: a step that builds it names its files and the
steps that test them, `try steps.step("release", reads: [ … ], onlyInAll: true, ships: Shipped(["server/.build/release/server"],
testedBy: "release-tests")) { … }`, `Shipped` taking one suite at least. Each run refuses a suite that is no test step
of the part. A run of `gate test --all` refuses, before the step builds, a shipped path git does not ignore (a file the
tree holds is changed by its build) and a run given files git ignores (`LABEL onegate.reads`, below), as what it builds
from them is named by no tree. It fails the step where its build left a file missing or a folder, and the part where a
suite did not pass after the step, where a later step changed a shipped file, or where two steps ship one path. Once
every part has passed, and before its pass is recorded, each file is copied into the clone's git folder for the tree
and the system, its sha256 checked against the one it had when its step passed, so a later part that changed it fails
the run and leaves the tree to run again; on Linux from the container's copy of the clone. The manifest names the
commit whose files the run built them from, or none where no commit held them, as what ships may name the commit it was
built from (a server that says its version): a full run of a tree that passed runs again where the files kept for it
are another commit's, a reword or a rebase to the same tree, and says why. A run of some parts adds to what a run of
the others kept for the same commit. Each worktree's newest trees are kept, as many as `shippedTreesKept` in
Sources/OneGate/Shipped.swift says, so another worktree's runs do not delete a stack's tree before its deploy; an older
one is deleted and said, and so is each tree of a worktree that is gone. `gate shipped <folder>`, the folder an
absolute path, gives a deploy the files kept for the tree of HEAD's commit, the copies' hashes checked, and builds
nothing: it says each file given on a line of its own, its whole path alone, then what the runs left to the other
system, which did not pass here (`gate passed` tells whether it passed there). It refuses a checkout whose files are not
HEAD's, a tree no full run passed for on this machine, files kept from another commit than HEAD's, naming both, a run
whose pass is not recorded, and a tree whose run kept no file, each with the run that mends it. A file the tree holds is not shipped, as what ships is built: a deploy reads its
data from the checkout, which `gate shipped` has checked is HEAD's. A deploy's own test runs the real one,
`giveShipped(into:repository:)`, in the repository `withRecordedPass` makes, whose parts write under
`steps.repository`. A run on GitHub's machines keeps nothing a deploy here could take.

A part or a test step that one system alone can run says so, `Part("app", on: .macOS) { … }` and
`try steps.step("screens", on: .macOS, reads: [ … ]) { … }`: it is built on both, so that either's compiler holds it,
and the other system says that it did not run it, on its line and by its name at the end of the line that tells
how the gate ended (`; left to macOS: app site/screens`). One left out by `#if os(macOS)` is in no line, so that is kept for code the other
system cannot build.

A step's `reads` are its prerequisites, as a Makefile's are: listed by the gate's writer, and a step that lists too few
is skipped when what it tests changed. So a gate has two runs, `gate test` and `gate test --all`:

- `gate test`, before each commit: every check, and each test step that has not passed for the files it reads. What a
  step passed for is kept in git's folder, by the files' contents, so it holds on every branch and worktree of the
  clone, and after a run that another step failed: once that is mended, only what the mend touches runs. A step also
  reads the file of `Gate/` it is written in (`writtenIn:`, the caller's `#filePath` unless given: a helper that calls
  `step` for others takes theirs and hands it on), and nothing else of `Gate/`: OneGate's pin raised, or another step's file
  changed, runs none, and code a step calls in another file of `Gate/` is tried by the next run of all. A step with no
  end kept is skipped too when nothing it reads changed since the last commit every step passed for on this system: the
  newest of HEAD's last commits, as many as `commitsLookedBack` in Sources/OneGate/Record.swift, whose pass this clone recorded or origin has a note of, its notes being fetched, for some two
  seconds, where they may tell of a newer one. With none, as on a system the gate was just given, each step runs that has
  no pass of its own. One that failed when it last ran for the files it reads runs until it passed, a step that declares no `reads` always
  runs, and a tree that may not be the files runs every step. It records what each step passed for, and no pass of the
  tree, as a step that names too few paths would be skipped unseen. So a step may be skipped beside one that runs, and needs nothing another step made: what two
  steps share is made by a check, or by whichever of them needs it first. Its `Untested:` names the steps it skipped. Its last
  line says how many commits came since that last pass of every step.
- `gate test` begins once the machine has `memoryForARun` in Sources/OneGate/Memory.swift free, and waits for it
  itself, saying so, as long as `waitForMemory` in Sources/OneGate/Memory.swift waits. The check is at the start alone: a
  run takes more later, and several begun together each see the same free memory.
- `gate reads`, on Linux, tells a step that lists too few before a change breaks what it tests: it runs every step once
  more under `strace` and refuses one that opened a file of the repository its reads do not name, or ran the tests of a
  Swift target built of one, as swift test's own build system names its programs (the target, what it links, and the packages taken by a path), each file named. The
  schedule runs it after a pass, where `Gate/` changed since it last did and once `readsHoldFor` in
  Sources/OneGateBackground/Schedule.swift has passed. It is no part of a pass: a program may end otherwise when it is
  traced, so a step that fails there is said and judged by what it opened till then. It does not see a file read by a
  container, over ssh or by a service that runs already, a folder listed and not opened, what another build than Swift's
  put into a program before the step, tests chosen by a filter that names no target, nor a step macOS alone runs: of
  those, `gate test --all` tells once one fails.
- `gate test --all`, run by a machine's schedule (`gate test-main`, below), or for Linux on GitHub's machines (below), and by hand before a release (whose program asks `recordedPass` for it) and
  before a library's tag: every test step, and a pass recorded. A step it fails that reads none of the files changed
  since that last pass was skipped by every run since, and it says so: when the failure comes from one of those files,
  the step's `reads` miss the path its test reads, and that path is added in the fix.

### The container of a full run

On Linux `gate test --all` runs the standard, the gate's own tests and every step in a container made for that run and
gone after it, so that a package no file of the repository names is missing there, whatever the machine has. `gate test`
runs on the machine itself. The repository names the system and the packages in `Gate/Dockerfile`, a Dockerfile as Docker
has it, with nothing of OneGate's in it. Every line of it is run anew in every run, and the image is deleted with the
container, so a package is of the day it runs, as on GitHub's machines:

```dockerfile
FROM swift:6.4.3-trixie
RUN apt-get update -q && apt-get install -qy --no-install-recommends curl python3 && rm -rf /var/lib/apt/lists/*
```

- It needs `curl`, by which OneGate fetches its pinned tools, and, where the repository has Python files, `nodejs`, as
  the standard checks them with basedpyright, which runs on node. A run with no such file is refused with the text to
  write, and a program that is not there with the line its package belongs in, by the package's own name where it is
  another than the program's (`debianPackages` in Sources/OneGate/Programs.swift). That is a program the gate starts: one a test
  starts itself (by `/usr/bin/env`, by `Process`) the gate never sees, so the step asks for it first,
  `_ = try programOnPath("ffmpeg")`, and is refused with that line the same way.
- It holds the checkout's files as they are, uncommitted ones too, with the clone's history, at the path they have on
  the machine, and the files git ignores that `LABEL onegate.reads` names (below). Of the machine it sees nothing else:
  no other file of the home folder, no key, no service. A package read by ssh is
  fetched before it starts, with the user's own key, which stays outside.
- What stays on the machine after it: Swift packages as fetched (in the clone's git folder, so no other repository's run
  reads them), what failed programs printed (`~/.cache/onegate/failures`), and the pass and the times, recorded in the
  clone for the Swift of the container, and what its steps ship (`Shipped`, above), kept in the clone. Everything is
  built anew.
- It has the memory limit of the session that starts it, where one is set on its cgroup, and says so as it begins: a
  container is started by docker, outside that session.
- A signal to the gate, as `--give-way` sends itself, ends the container with it. The gate outside says which step the one
  inside was in; the one inside says its own lines too, but in a container systemd boots, where no signal reaches it.
- What else the machine runs goes before it, in processor time and in memory. So a run on a busy machine may take many
  times as long as on an idle one, and a test that passes only when it is quick fails there.
- The steps run as the user who started the gate, by number, named `gate`, with each `ENV` of the file.
- `LABEL onegate.boots=systemd` boots it by its own systemd, for a step that starts units: the file then installs
  `systemd`, `systemd-sysv` and `dbus-user-session`. That takes rights near the machine's own, so it is for the
  repository's own code alone. Nothing is started in it until its systemd has given its root cgroup the controllers
  of memory and tasks, read from the machine: a process standing in that root as systemd boots leaves the user's
  manager without them, and then no unit of a step is held to its `MemoryMax` or `TasksMax`. A manager that lacks them
  all the same is refused, as systemd needs to be the container's first process.
- `LABEL onegate.reads="data rom.bin"`, on a line of its own, names files and folders of the checkout that git ignores, as no commit may hold
  them, by the `.gitignore` the repository has: the steps read the machine's, and cannot write them. Such a run shows less than one without: a file missing from
  the repository is named there and not refused.
  - A worktree git added holds none of the main checkout's ignored files, as `gate test-main`'s does not: a path it
    lacks is read from the clone's main checkout, and the run says so. A run that runs the steps on the machine (`gate
    test`, `gate test --all` on macOS, `gate reads`) links each such path to the main checkout's, and the links stay,
    as another run in the worktree may be reading through them. git ignores no link by a folder's pattern (`data/`),
    and one it does not ignore would go into the tree the run records, so such a run in a worktree asks `/data` in
    `.gitignore`. A link to the same path of the main checkout is read as the main checkout's, whichever run left it.
  - A path that is a symbolic link, or lies under one, is refused: it would show the container a path of the machine
    that the repository does not name. A tool the steps run is installed by `Gate/Dockerfile`, by its release's address
    and checksum where Debian has no package of it, so that its version is the repository's; data no commit may hold
    is put in the checkout itself.
  - GitHub's machines have no ignored file, so such a gate has its full run on Linux on a machine that holds them, by
    `gate test-main`: `gate test` refuses a `.github/workflows/gate.yml` that runs it on Linux beside the label.
- `LABEL onegate.devices="/dev/kvm"` gives the container those devices of the machine, as an Android emulator needs
  KVM, and puts the steps' user in the group of the machine that may open each, by its number. A run on a machine that
  lacks one is refused before a step runs. GitHub's Linux machines have `/dev/kvm`, and lab has it.
- A program no Debian package holds, as the Android SDK, is installed by the file from its release's address and
  checksum, as any tool is: its command-line tools' zip, checked by `sha256sum -c`, then their `sdkmanager`, which checks
  each package it fetches against the repository it reads, with `ENV ANDROID_HOME` naming where. Java is Debian's
  `openjdk-21-jdk-headless`. As every line runs anew in every run, what it downloads is downloaded each full run.

The gate's lines go to `say`, which writes each at once, what passed to standard output and what did not to standard
error, so a line said is in the log though the gate is killed after it. A
gate's work outside a part runs in `exitOnError`, which answers what its work made, and when the
work throws says `gate: <error>` and ends the process with 1, or with 128 and the signal's number when a signal asked it
to end, which its last line then tells (below); a `Command`'s work is run so by `gateMain`.

A part's work throws only `PartStopped`, which `Steps` alone makes, and states it, as Swift infers `any Error` for a
closure that tries: a call that throws anything else does not compile there, and goes inside `steps.check`, so every
check is named and timed. `check` answers what its work made, and `step` that or nil when it failed or was skipped.

`steps.folder` is an empty folder of the part's own, `gate-<the folder this process runs in>-<pid>-<part>-…`, the same
on each ask: made at the first, and removed once the part's work has returned, its `defer`s run, whether it passed,
stopped or a first signal ended it (a second ends the gate at once, and leaves it). One that cannot be made stops the
part as a failing check does (`stopped at <part>/folder`), or fails the check or the step that asked; one that cannot be
removed fails the gate, which says so in its last line, and the next parts still run. `steps.say` says a line of the
part's own, passed, after the part's name as its other lines are (`server: 412 tests ran`).

- `gate test --all` runs every check and every test step, unless the tree of the repository's files (uncommitted and untracked
  ones too, the tree their commit would have) already passed the same parts on this system: it then says so and runs
  nothing. A pass is recorded for the tree in git's own folder (`gate-records/<tree>`), which the clone's worktrees
  share, with the system and the Swift on the PATH (`Linux, Swift 6.4.3: server`), so another Swift runs the parts
  again; a pass while files changed is recorded for no tree. Deleting the record runs the gate again. A tree that may
  not be the files (a repository inside them, a submodule or a clone, a file git is told to take as unchanged, or one
  it cannot add) has no record read or written. `recordedPass(of:repository:commit:)`, given the parts' names
  (`Part.name`), answers the pass recorded for the files as they are, or with `commit` for that commit's tree, as a release
  that builds a commit asks, and nil where no run recorded one. Its `leftToTheOtherSystem` names each part and step
  (`app`, `site/screens`) that run left to the other system: an app's release takes a pass that left none, a server's
  compares it with what it knows not to be its own. A gate's own test of what reads the record runs its parts in
  `withRecordedPass(of:files:_:)`: they run as `gate test --all` runs them, in a repository it makes for the test and
  removes after, holding the files given, and its work is given that repository once the pass is recorded, so no pass
  is written for a repository's own files but by its gate.
- `holdTheGateLock(named:)`, called in `TestCommand`'s `parts`, holds the machine's one run of the gate named until the process
  ends, after waiting for another to end and saying so, for the parts that share the machine's cores, containers or
  daemons. Its file is `~/.cache/onegate/locks/<name>.lock`: a cleaner of the temporary folder deletes a file it takes
  for old though a run holds it. No program the gate starts holds it on.
- Every run refuses a `reads` path that names no file of the repository (paths are from its root, as `git ls-files`
  prints them), and a name of a part, a check or a test step that is empty or holds a space or a slash.

- `run`, `answer` and `attempt` start a program found on the PATH it is given (a folder of it not from the root read in
  the folder the program starts in), in the folder given or this process's, and refuse, return the output of, or report
  how it ended. `answer` keeps the program's errors apart from its output: refused, the lines `why` picks of them (of
  its output when it wrote no error) come before how it ended; passed, they are dropped. Each, `passing`,
  `swiftTests` and `Running`'s `wait` too, stops a program run past `stoppingAfter` seconds, `programBound` in Sources/OneGate/Programs.swift
  unless given, with every process of its group: its end is `.stopped(after:)`, and what it printed is kept, as one
  waiting for a lock another process holds or for a thread blocked for good would hold the gate without end. `Running`, which empties the files given for its output and its errors first, starts one and waits for it later, or for a time, which answers `Waited`: the end, or the
  program to wait for again. A `Running` given up unwaited is ended with every process of its group, and waited for.
  Given up or past its bound, it is ended with the processes it started in groups of their own too, as `swift test` starts
  the one that holds the tests; a signal (below) reaches its own group alone.
  A program starts in a process group of its own, which a signal to it reaches whole, with no signal blocked or ignored,
  whatever this process blocks or ignores; what it runs elsewhere (`docker exec`, `ssh`) gets no signal, and is ended
  its own way.
- From the start of `gateMain`, or elsewhere from the first program started, SIGINT, SIGTERM, SIGHUP and SIGPIPE (the reader of its lines is gone, as of `gate test |
  head`) are passed on to every program started and not waited
  for, and a wait of one started before the signal is refused once every process of its group has ended (killed after
  `groupEndSeconds` in Sources/OneGate/Programs.swift, the run in a container after what `runInAContainer` in
  Sources/OneGate/Container.swift gives it), whether the wait began before the signal or after it. `check` and `step` then throw, so the part unwinds
  and its `defer`s clean up what it made (a folder, a server, a copy on another machine); no part runs after it, and
  the gate ends with 128 and the signal's number, the status a shell gives that signal's end. A program the cleanup
  starts runs to its end. A second signal kills every program started and not waited for, with its group, and ends the
  process at once, its cleanup undone. Work that starts no program goes on after a first signal until it asks
  `refuseIfInterrupted()`.
- A gate that a signal ends says so in its errors, in two lines. The first comes at once: the signal, the process that sent
  it and its command, where the system names one, and how long the gate had been in which step, check or other work. The
  last comes when all is cleaned up: which programs the signal ended, and which had to be killed; which simulators,
  containers, images, parts' folders and packages half installed were deleted, and which are left, with why; and what
  had been recorded as passed before it. After a second signal a line of that one takes the last one's place. SIGPIPE
  has no first line, as its reader is gone. A signal while `gate` still builds the gate's program ends the build, and is
  told by `gate` without its sender. SIGKILL can be told by no program: a run whose output stops with neither an end nor
  these lines was killed so, or its machine stopped; a simulator, a container or an image it made is deleted by the next
  run that makes one.
- On Linux a program starts with a score high enough that the kernel kills it first when memory runs out
  (`scoredToDieFirst` in Sources/OneGate/Memory.swift), and all it starts with it, so that a test dies and not the session the gate was run from. A check
  or a step that fails says how many processes the kernel killed for memory meanwhile.
- A program starts with no descriptor of this process but its input, output and errors: a file or a lock this process
  opened without close-on-exec is not the program's.
- `passing` runs a program as `attempt` does and answers what it printed, its errors with it, and refuses an end
  but 0, or output the reading given does not take as passed (a test run that ran no test ends with 0 too), with the
  lines `why` picks of the output and the fix given after them. `marks:` given to it (`failureMarks + ["gone:"]`) picks a script's own lines too. `why` in Sources/OneGate/Programs.swift keeps the lines
  that say why a build or a test run failed, Swift's and Go's or those holding the marks given, the first and the last
  of them, the lines a Swift Testing issue's description runs on to after its own (a caught error's, with the words of
  the program that failed), and the output's last lines whatever they hold, as many of each as it says there, and says
  first how many it left out. All the program printed is kept in a file of
  `~/.cache/onegate/failures` for as long as `failuresKeptDays` in Sources/OneGate/Failures.swift says, named in the refusal's first line, so a failure is read after a run that
  passed; so are the outputs given to the Swift, Gradle and detekt refusals. A failed run on GitHub's machines keeps
  that folder as its artifact `failures-<system>`, beside `failed-<system>`, the end of what the run printed.
- `programOnPath` answers the file a program started with the PATH given, or this process's, would run, and refuses a
  program no folder of it holds, as a start does; a name holding a slash is answered as it is, refused when it names
  no file that runs. A start reads such a path in the folder the program starts in, as the system does.
- `inFolder` gives the work it runs an empty folder, `gate-<the folder this process runs in>-<pid>-…`, gone after that
  work (`steps.folder` lasts the whole part), and refuses one it cannot remove. Both remove the lock files SwiftPM
  leaves in the temporary folder for a build inside theirs.
- `swiftTests(package:options:stoppingAfter:)` counts each test target's tests by `swift test list --skip-build` with the build's
  `options` (`--build-system native`, say), what the compiler built, keyed by its module's name, and refuses a package
  of no test target or a test target that holds no test, named from the package's own description, as a run of it passes
  with none. `refuseSwiftTestsOtherThan(_:end:output:)`, given those counts, refuses a `swift test` that did not end
  with 0 and print one passed run of each count and no other, or, as the native build system runs every target in one,
  one passed run of them all, with the lines `why` picks and then what failed, or each target whose count no passed run
  held and each run that held no target's count, and, of a run that did not end with 0, the tests it started and did
  not end, Swift Testing's and XCTest's, as the last lines of tests run side by side seldom hold the one that hung or
  crashed; a run's last line that lines of errors were written in the middle of, as a program writes its output to a
  file in blocks and its errors at once, is read whole; `swiftTestsPassed(_:counts:)` is the same reading as a Bool,
  for a run whose counts are known without a list. `swiftTestsPassedInAll` answers the tests the runs held, or 0 when a
  run failed or held no test, so more than 0 is some tests that ran and passed, how many not known.
- `gradle(_:)` answers the words that run Gradle by the project's wrapper with OneGate's init script first, and
  cannot fail: the script is written as the words start Gradle. `./gradlew` is the folder's own, so the words start in
  the Gradle project's folder, never `-p` from elsewhere: `passing(gradle([":app:detektDebug"]), in: "android", fix:
  …)`. Once every project's own build file has run, the
  script sets every detekt task to OneGate's configuration on top of detekt's default rules, with no baseline, no
  exclusion, no finding let pass (`ignoreFailures`, `failOnSeverity`) and no rule set turned off, and every Kotlin
  compilation to warnings as errors with the extra warnings, none suppressed (`suppressWarnings`, `-nowarn`,
  `-Xsuppress-warning`, `-Xsuppress-version-warnings`). Each value is then held: a project that sets one later fails its build, naming the property.
  A project writes none of them. Gradle started any other way (`gradlew` or `gradle` as the program, after `env` and
  its options too, or as a shell's script; a shell's line that names it, given by `-c`, `-lc` or `env -S`; a second
  init script) is refused, naming `gradle(_:)`; the words a shell's line runs (`exec "$@"`) are read as started too.
  Where no Java runtime runs (a Mac with none, or a `JAVA_HOME` given to Gradle's start that holds none), Gradle and
  detekt's program are refused as they start, naming that, so a part's fix for a failed task is not shown for a Gradle that never ran. It also fails a build that holds a library
  module (an Android library, or a Kotlin JVM module without the application plugin) without `explicitApi()`.
- `detekt(reading:classpath:jdkHome:jvmTarget:)` answers the words that run detekt's own program with that
  configuration, for a project no app builds with Gradle (a library an app takes as source); its classpath's
  libraries are `Jar`s. detekt's program run with any word added to these (another configuration, a baseline,
  `--excludes`, `--all-rules`, a compiler argument), started by its main class, or in a shell's line, is refused; a
  failed run's refusal names every finding. Its analysis runs without compiler plugins, so a call
  to what a plugin generates (kotlinx-serialization's `X.serializer()`) is counted among "compiler errors found during
  analysis"; `serializer<X>()`, the library's function, is not. `refuseWhatDetektReports(reading:classpath:jdkHome:jvmTarget:)` runs those words
  and refuses what detekt reports and a run whose analysis found compiler errors, so each source set is read once.
  `refuseADetektThatMissesThePlant`'s run reads its sources beside the plant and refuses what detekt reports of them
  too, so the source set it reads takes no run of its own.
- `refuseADetektThatMissesThePlant(package:in:detekt:)` writes `DetektPlant.kt`, a
  println and a function of a Java platform type, into the folder given, runs the gate's own detekt with its path,
  removes the file, and refuses a detekt that passed or did not report the println as `ForbiddenMethodCall` and the
  function as `HasPlatformType`: its type-resolving rules are silent, with no error, when its classpath or JDK is
  wrong. A folder that holds `DetektPlant.kt` already is refused; a folder of a copy of the
  sources keeps the plant out of the tree while detekt runs.
- `kotlinTestsDeclared(in:)` counts a Kotlin test file's tests, a line that starts with `@Test` each, and
  `refuseKotlinTestsOtherThan(_:end:output:reports:)`, given that count, refuses a Gradle test run that did not end
  with 0 or whose JUnit reports, the text of each, do not hold that many tests, none failed, errored or skipped: with
  Gradle's lines that say why, each failure and each class's count, then how many tests the reports hold and the
  fix for each way they fall short.
- `Jar(url:sha256:)` is a jar pinned by its sha256 (a library detekt's classpath holds); `fetched(into:)` answers its
  path in the folder given, fetched there once by `curl` and kept only when `sha256sum` gives the sum named, so a later
  run needs no network. OneGate's own ktfmt and detekt are pinned so, in `~/.cache/onegate/jars`.
- `withSimulator(_:iOS:_:)` gives its work a simulator of the device named (`"iPhone 17 Pro"`), on the newest iOS this Mac
  has that runs it (`.newest`) or the one asked for (`.version("18")`), made and booted for that work alone and deleted
  once it has ended, passed, failed or ended by a signal, so no run meets what another left or shares one with it: `try
  withSimulator("iPhone 17 Pro", iOS: .newest) { simulator in try passing(["xcodebuild", "test", "-destination",
  "id=\(simulator.udid)", …], fix: …) }`. It is a copy of the one
  simulator the Mac keeps for that device and iOS, `onegate-settled-<device> <version>`, which is off and which nothing
  else boots: a new simulator is at work of its own for some two minutes, its first touches seconds late, and a copy of
  one that has done that work is not. The first run to need it makes it, which takes some minutes, once, and the others wait;
  one booted since by anyone is deleted and made again, and a run that cannot copy it has a new one, each said. The work is given one once `simctl bootstatus -b` has answered and `simctl
  list` shows it booted: one it shows off is refused, and one the work ended with off is said. A `simctl` that has run for `secondsUnsaid` in Sources/OneGate/Simulator.swift is said, and one that hangs is
  ended. A run's own is named
  `onegate-<project>-<checkout folder>-<eight digits>`, and held by a lock of that name in `~/.cache/onegate/simulators`,
  which the kernel lets go when the gate ends, however it ends: one a killed gate left is deleted by the next
  `withSimulator` of any gate on the Mac, and no simulator without such a file ever is. One that cannot be deleted is
  said. On Linux it refuses.
- `gate simulator "iPhone 17 Pro" newest -- make -C ios test SIM={udid}` gives a simulator so to a program that is no
  gate's part (a script, npm, a run by hand): `{udid}` in its words is the simulator's id, and words with none are
  refused, as is a program that does not run, before one is made. The program starts in the repository's root, with no
  input, for `programBound` in Sources/OneGate/Programs.swift at most. Its output is the command's, OneGate's lines go to the errors, and the command ends with
  its status, or 128 and the number of the signal that ended it.
- `files(under:endingIn:repository:)` answers the files under the folders given whose names end in the suffix, as git
  lists them, those it tracks and those it would add, each as a path in the repository: what a `.gitignore` holds (a
  build's folders) is never among them, and a folder that is not there is refused. A build's output (a test run's
  reports) is read where the build wrote it, by `FileManager`'s `contentsOfDirectory`.

Add it to a gate's own package, which declares `.macOS(.v26)` or later, so the project's package does not resolve it:

```swift
.package(url: "https://github.com/at-least/OneGate.git", exact: "0.35.6")
```

and install `gate` on the machine, as below.

### Install `gate`

`gate` goes onto the PATH of the machine, built from a version's tag (`--build-system native --static-swift-stdlib` on
Linux, as a full run on Linux copies it into its container and Swift 6.4's default build system does not link static
Foundation there); the launcher has a version, and its contract with `Gate/` does not change with it, so it is
installed again only when a version's notes say `gate` changed:

```sh
git clone --quiet --depth 1 --branch v0.35.6 https://github.com/at-least/OneGate.git ~/.cache/onegate/source-0.35.6
swift build --package-path ~/.cache/onegate/source-0.35.6 --configuration release --build-system native --static-swift-stdlib --product gate-launcher # drop --build-system native --static-swift-stdlib on macOS
install -d ~/.local/bin
install ~/.cache/onegate/source-0.35.6/.build/release/gate-launcher ~/.local/bin/gate
```

Where `~/.local/bin/gate` is a link to a program that a script of one's own installs, that script is what installs the
new version: `install`, Linux's and macOS's alike, puts a file in the link's place and leaves the linked program as it
was.

### Where the full gate runs

A public repository's `gate test --all --note` on Linux runs on GitHub's standard machine, so that no machine of one's
own does it, where the repository has this file as `.github/workflows/gate.yml`. macOS's runs on a Mac of one's own, by
`gate test-main` (below), as GitHub's standard Mac has no Xcode that builds OneGate, and so does Linux's of a
private repository, whose minutes on GitHub's machines are paid for:

```yaml
name: gate
on:
  push:
    branches: [main]
permissions:
  contents: write
jobs:
  gate:
    uses: at-least/OneGate/.github/workflows/gate-on-github.yml@v0.35.6
    with:
      systems: '["Linux"]'
```

- `gate test` refuses such a file that calls another version than the gate pins, names another system than Linux, or
  is started by a pull request, one that does not parse as YAML or merges a mapping by `<<`, one of a gate that names
  no Linux, and one of a private repository, as GitHub lists the repositories gh is logged in for
  (`refuseAWorkflowOfAPrivateRepository` in Sources/OneGate/Workflow.swift).
- The run's own token pushes the pass as the note `gate passed` reads, and a failure, with the run's
  address and the end of what each system printed, as a note on the commit in `refs/notes/gate-failed`.
- A branch's runs are one at a time, and of those that wait GitHub keeps the newest; runs of two branches may overlap,
  as one group for the repository would cancel the waiting run of the other branch. A commit whose pass is noted is
  not run again, nor by a schedule a commit that failed, so a workflow may have `schedule: [{cron: "17 20 * * *"}]`
  (once a day) beside `workflow_dispatch:` in place of `push`: a look that finds no new commit costs a minute.
- It is called by a push or a schedule, never on `pull_request`: a stranger's code would run with a token that writes.
- The steps run in the container `Gate/Dockerfile` makes (above), which names their packages, on GitHub's
  `ubuntu-24.04`; `minutes` is the bound of the run, and `.github/workflows/gate-on-github.yml` here says its default.
- A package from a private repository needs a key, as the run's token reads its own repository alone; only one such
  repository can be read. Its address in the manifest is `git@github.com:<owner>/<repository>.git`, and a public
  package's `https://…`. `ssh-keygen -t ed25519 -N '' -f key` makes the two halves, `gh repo deploy-key add key.pub
  --repo <the package's>` lets the key read that one repository and write nothing, `gh secret set PACKAGE_KEY --repo <the
  gate's> < key` stores it, both files are then deleted, and the job gives it beside `with:`:

  ```yaml
      secrets:
        package-key: ${{ secrets.PACKAGE_KEY }}
  ```
- A gate that needs a service, another machine or a checkout beside its own gets none of them there.

`gate test-main` runs `gate test --all` on a machine of one's own, so that nobody waits for it, and tells the
sessions what GitHub's runs came to: started by a timer, it looks at each clone in a folder, says in a line what it runs
or why it runs nothing, and ends when none is left to run. One machine runs Linux's gates and one macOS's, each with the
`--watch` of the other, and the Linux one tells of GitHub's runs:

```sh
gate test-main ~/projects --tell <program> --alert tg-notify --watch mac --ci all
gate test-main ~/projects --tell <program> --alert tg-notify --watch linux
```

- It runs the tip of origin's main, one repository at a time, once for a commit: when main has been quiet for `quiet` in Sources/OneGateBackground/Schedule.swift and
  `whyBusy` in Sources/OneGateBackground/Schedule.swift finds the machine not busy (another gate's run, its load, its
  free memory), or `longestWait` in Sources/OneGateBackground/Schedule.swift after the first commit that waits,
  whatever the machine does. The commits between are passed over.
- `--repository <folder>` adds a clone that is not in the folder, told of by its own folder's name as the others are.
- It runs in a worktree of its own (in `worktrees` of `backgroundFolderInHome` in Sources/OneGateBackground/Background.swift) of the clone, so `recordedPass` finds
  its passes in the clone's other checkouts, and it moves none of the clone's branches: what it fetched is
  `backgroundsMain` in Sources/OneGate/PrivateNames.swift.
- A run begun on a quiet main gives way: `gate test --all --give-way` ends, recording no pass, once another run waits for
  the lock that `holdTheGateLock` gave it. It is begun again at a later look. A gate that takes no lock runs beside an
  agent's, at the priority the timer's job gives the background.
- After a failure the failed steps run once more, by `gate test`, or every step when a check stopped the first run or it
  named no step. What failed (with the end of the output, where the gate ended by itself and named no step), whether it passed then, the commits since the
  last full pass and the files all was printed to go to the repository's session by `<tell> --from OneGate <repository>
  <text>`, once for the same steps in `toldAgainAfter` in Sources/OneGateBackground/Schedule.swift. What `<tell>` did not deliver (an exit status but 0) is sent again at each
  look, and after `alertAfter` in Sources/OneGateBackground/Schedule.swift goes to the user by `<alert> <text>`, cut to `charactersOfAnAlert` there, as does a repository that could not be run for as long.
- A commit that passes at the first run is noted and the note pushed (`--note`), where `gate passed` reads it on any
  machine; a push that fails (exit status `passedWithNoNote` in Sources/OneGate/Notes.swift) is tried again at each look, with no step run. One that passes only the
  second time has no note: `gate test --all --note` by hand gives it one.
- After a pass on Linux, `gate reads` (above) runs when `Gate/` changed since it last did, or once `readsHoldFor` in Sources/OneGateBackground/Schedule.swift has
  passed: a path missing
  from a step's reads is told to the repository's session, and the pass stands.
- On Linux, for a repository with `.github/workflows/gate.yml` it runs no `gate test --all`, as GitHub's machines run
  it, but `gate reads` where the gate pins
  `oldestPinThatReads` in Sources/OneGateBackground/Background.swift or later; where `--ci all` or `--ci <repository>` gives
  the machine the telling, it reads the notes of GitHub's runs on main's commits and tells the repository's session a failure,
  though main has moved on since, once in `toldAgainAfter` for the same one, and each such time that no run ended in `longestWaitForCI` in
  Sources/OneGateBackground/Schedule.swift, as a schedule may be of once a day. On macOS it reads no workflow, and runs
  each repository's gate as one with none, as GitHub's machines run Linux alone.
- A clone whose main has no `Gate/`, or pins a OneGate before `oldestPin` in Sources/OneGateBackground/Background.swift, or whose gate does not run on this system, is left
  out, and said so.
- A clone that `git-crypt unlock` gave its filters is run with each turned off (`gitCryptTurnedOff` in
  Sources/OneGateBackground/Background.swift), as one fails in a worktree, which holds no key: its secrets are
  ciphertext there, as on a machine without the key, for git and for the gate it runs.
- Each look raises the open files its gates may have to `openFilesOfARun` in Sources/OneGate/Container.swift, the
  container's, or to the hard limit where that is lower, and says so: launchd starts a job with 256.
- On macOS it is started in the user's own session, as a UI test needs the screen, which a run begun beside it shares.
- `--watch <ssh host>` reads the other machine's sign of life, which its own `gate test-main` writes as it runs
  (`giveSigns` in Sources/OneGateBackground/Background.swift), at each look and during a long one, and tells the user
  once when it is older than `silentAtMost` in Sources/OneGateBackground/Schedule.swift or could not be read
  for as long.

A unit that stops it sends the signal to it alone (systemd's `KillMode=mixed`): it passes the signal on, and a gate that
got two would end at once, its cleanup undone, and the unit waits longer than `graceOfAGate` in
Sources/OneGateBackground/Background.swift before it kills it (systemd's `TimeoutStopSec`, launchd's `ExitTimeOut`).

`gate test-main` is part of the `gate` launcher (Install `gate`, above).

### A commit's message, or a text to publish

`onegate-private-names --message <commit>` reads one commit's message for the names of the owner's private
repositories, for a hook right after the commit; `onegate-private-names --text <file>` reads a file's text for them, for
a text about to be published where the repository's readers see it (an issue). Each runs inside the checkout of the
repository the words go to, or a mirror of it (`git clone --mirror`): `privateNamesMain` in
Sources/OneGate/PrivateNames.swift says what it reads, where, and each exit status it ends with. It needs git and gh
alone and no Gate/, so it is built from a version's tag on each machine, apart from any repository's pin:

```sh
git clone --quiet --depth 1 --branch v0.35.6 https://github.com/at-least/OneGate.git ~/.cache/onegate/source-0.35.6
swift build --package-path ~/.cache/onegate/source-0.35.6 --configuration release --product onegate-private-names
install -d ~/.local/bin
install ~/.cache/onegate/source-0.35.6/.build/release/onegate-private-names ~/.local/bin/
```

`make test` is this repository's gate: the Makefile's `test` target names its steps, and AGENTS.md says on which
systems it passes before a version is tagged (`make format` is `gate format`'s rewrite). It is no `gate`, as the library it tests is what a `gate` runs on: a gate of OneGate built on the
OneGate it tests would trust its own change.
