# OneGate

- Two or more gates use this library, each in the Gate/ of its own repository: a change is weighed against each, and each
  is told of a new version. What one gate alone needs stays in that gate.
- This repository is public: no file, test or commit message names a private repository, a customer or their machines.
- What starts and ends programs is ProcessRunner's (github.com/at-least/ProcessRunner), pinned by Package.swift: a fault
  of it is mended and tagged there first.
- A version is tagged once `make test` passes on Linux (lab) and `make mac`, the gate on the mini in a copy of the tree:
  `Sources/ProcessRunner` has branches for each system.

## On macOS

What the mini alone can do, each started from lab's main checkout by `make mac`, which copies the tree to the mini and
runs `make test` there (the Makefile names the copy's folder):

- the macOS branches of the code (`#if os(macOS)`, `#if canImport(Darwin)`) built and tested;
- the tests of Xcode projects and of iOS simulators (`#if os(macOS)` in Tests/OneGateAcceptance), which Linux does not build.
