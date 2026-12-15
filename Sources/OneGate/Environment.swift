import Foundation

/// The environment the gate was started in, which every program it starts inherits.
var environmentOfTheGate: [String: String] { ProcessInfo.processInfo.environment }
