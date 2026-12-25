# OneGate

- Every repository's gate is run by this program, of one version on a machine: a change is weighed against each, a new
  rule is held against every clone before a version is installed (`one-gate standard --each`), and each is told of a new
  version. What one gate alone needs stays a program of that repository, which its `one-gate.json` runs.
- The targets share names by `package`, and nothing of OneGate's is public but what the tests' fixtures give, as no
  other package builds on it. ProcessRunner's names come with `import OneGate`, as Sources/OneGateSteps/Programs.swift
  says.
- What runs a step and judges how it ended is the target OneGateSteps, which `import OneGate` gives too. It imports
  nothing of the standard, the notes, the reviews or the commands, which stand in OneGate, above it.
- This repository is public: no file, test or commit message names a private repository, a customer or their machines.
- What starts and ends programs is ProcessRunner's (github.com/at-least/process-runner), pinned by Package.swift: a fault
  of it is mended and tagged there first.
- This repository's gate is run by the program built from the checkout: `make build`, then
  `.build/program/debug/one-gate test` before each stage's commit. `make test`, the whole gate, ends with the command
  that notes its pass where it recorded one, by that program's whole path, as a pass counts for the program that gave it
  alone.
- A version is tagged once `make test` passes on Linux and `make mac`, the gate on the Mac in a copy of the tree,
  passes: the sources have branches for each system. Once the tag is pushed, origin's branch `released`, at which
  GitHub's runs take the gate, is moved to it: where that is forgotten, `one-gate test` refuses the next version, with
  the commands that move it.

## On macOS

What the Mac alone can do, each started from the Linux machine's main checkout by `make mac`, which copies the tree to
the Mac that `ONE_GATE_MAC` names, as ssh takes it, and runs `make test` there (the Makefile names the copy's folder):

- the macOS branches of the code (`#if os(macOS)`, `#if canImport(Darwin)`) built and tested;
- the tests of Xcode projects and of iOS simulators (`#if os(macOS)` in Tests/OneGateAcceptance and
  Tests/OneGateOnASimulator), which Linux does not build.
