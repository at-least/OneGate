import Foundation

@Sendable public func say(_ line: Line) {
  switch line {
  case .passed(let text): FileHandle.standardOutput.write(Data("\(text)\n".utf8))
  case .failed(let text): FileHandle.standardError.write(Data("\(text)\n".utf8))
  }
}

public func exitOnError<Made>(_ work: () throws -> Made) -> Made {
  do {
    return try work()
  } catch {
    if let status = interruptedStatus { exit(status) }
    say(.failed("gate: \(error)"))
    exit(1)
  }
}
