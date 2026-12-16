# OneGate

- Two or more gates use this library, each in the Gate/ of its own repository: a change is weighed against each, and each
  is told of a new version. What one gate alone needs stays in that gate.
- This repository is public: no file, test or commit message names a private repository, a customer or their machines.
- A version is tagged once `make test` passes on Linux (lab) and `make mac`, the gate on the mini in a copy of the tree:
  `Programs.swift` has a branch for each system.
