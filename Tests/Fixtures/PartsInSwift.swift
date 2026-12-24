package import OneGate

/// Parts and steps written in Swift, as only tests have them: each step is taken for one of `"run"`, where a test does not
/// say another. The gate's own are of a description, which gives each its kind.
extension Part {
  package init(
    _ name: String, on system: GateSystem? = nil,
    work: @escaping @Sendable (Steps) throws(PartStopped) -> Void
  ) {
    self.init(name, on: system, kinds: [.run], work: work)
  }
}

extension Steps {
  @discardableResult
  package func step<Made>(
    _ name: String, on system: GateSystem? = nil, reads: [String]? = nil, onlyInAll: Bool = false,
    ships: Shipped? = nil, saying says: String = "", _ work: () throws -> Made
  ) throws(PartStopped) -> Made? {
    try step(
      name, of: [.run], on: system, reads: reads, onlyInAll: onlyInAll, ships: ships, saying: says,
      work)
  }
}
