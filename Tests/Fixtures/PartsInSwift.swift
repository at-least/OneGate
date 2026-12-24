package import OneGate

/// Parts and steps written in Swift, as only tests have them: each step is taken for one of `"run"`, where a test does not
/// say another. The gate's own are of a description, which gives each its kind.
extension Part {
  package init(
    _ name: String, on system: GateSystem? = nil,
    work: @escaping @Sendable (Steps) throws(PartStopped) -> Void
  ) {
    self.init(name, on: system, kinds: [.run], tools: [], work: work)
  }

  package init(
    _ name: String, kinds: Set<KindOfAStep>,
    work: @escaping @Sendable (Steps) throws(PartStopped) -> Void
  ) {
    self.init(name, kinds: kinds, tools: [], work: work)
  }
}

extension Steps {
  @discardableResult
  package func step<Made>(
    _ name: String, of kinds: Set<KindOfAStep>, reads: [String]? = nil, _ work: () throws -> Made
  ) throws(PartStopped) -> Made? {
    try step(name, of: kinds, with: [], reads: reads, work)
  }

  @discardableResult
  package func step<Made>(
    _ name: String, on system: GateSystem? = nil, reads: [String]? = nil, onlyInAll: Bool = false,
    ships: Shipped? = nil, saying says: String = "", _ work: () throws -> Made
  ) throws(PartStopped) -> Made? {
    try step(
      name, of: [.run], with: [], on: system, reads: reads, onlyInAll: onlyInAll, ships: ships,
      saying: says,
      work)
  }
}
