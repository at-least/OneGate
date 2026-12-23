import Foundation

/// A reader that is gone (`one-gate test | head`) ends the gate as a signal does, its cleanup done, so a line that finds
/// none is dropped.
@Sendable package func say(_ line: Line) {
  switch line {
  case .passed(let text):
    try? FileHandle.standardOutput.write(contentsOf: Data("\(text)\n".utf8))
  case .failed(let text):
    try? FileHandle.standardError.write(contentsOf: Data("\(text)\n".utf8))
  }
}
