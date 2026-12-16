import Foundation

/// A reader that is gone (`gate test | head`) ends the gate as a signal does, its cleanup done, so a line that finds
/// none is dropped.
@Sendable public func say(_ line: Line) {
  switch line {
  case .passed(let text):
    try? FileHandle.standardOutput.write(contentsOf: Data("\(text)\n".utf8))
  case .failed(let text):
    try? FileHandle.standardError.write(contentsOf: Data("\(text)\n".utf8))
  }
}

public func exitOnError<Made>(_ work: () throws -> Made) -> Made {
  do {
    return try work()
  } catch {
    if let status = interruptedStatus {
      sayHowASignalEndedIt()
      exit(status)
    }
    say(.failed("gate: \(error)"))
    exit(1)
  }
}
