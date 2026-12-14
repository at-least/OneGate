# OneGate

- Two or more gates use this library (crashcart's server/Gate, OneRPC's Gate, totality's Gate): a change is weighed
  against each, and each is told of a new version. What one gate alone needs stays in that gate.
- A version is tagged once `make test` passes on Linux (lab) and on a Mac (the mini, over ssh with a copy of the tree):
  `Programs.swift` has a branch for each system.
