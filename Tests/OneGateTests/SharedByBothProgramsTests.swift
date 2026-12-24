import Foundation
import Testing

@testable import OneGate
@testable import OneGateSteps

/// By another file no gate would wait for the other program's, and by another name each would keep a settled simulator of
/// its own. The name is put together here, so that a replacement of the one word by the other in every file fails here.
@Test func whatBothProgramsShareIsWhereTheFormerOneHasIt() {
  let former = "one" + "gate"
  #expect(locksFolderInHome == ".cache/\(former)/locks")
  #expect(settledSimulatorPrefix == "\(former)-settled-")
  let places = SimulatorPlaces.ofThisMachine
  #expect(places.turn == "\(NSHomeDirectory())/.cache/\(former)/locks/one simulator.lock")
  #expect(places.holds == "\(NSHomeDirectory())/.cache/\(former)/simulators")
  #expect(places.settledHolds == "\(NSHomeDirectory())/.cache/\(former)/simulators-settled")
}
