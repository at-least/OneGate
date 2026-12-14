# OneGate

- Two or more gates use this library (crashcart's server/Gate, OneRPC's Gate, totality's Gate, OneDB's Gate, saga3's
  Gate on the mini): a change is weighed against each, and each is told of a new version. What one gate alone needs
  stays in that gate.
- A version is tagged once `make test` passes on Linux (lab) and `make mac`, the gate on the mini in a copy of the tree:
  `Programs.swift` has a branch for each system.
