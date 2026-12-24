import Foundation

extension Line {
  /// The line as `say` writes it: a key in it, as in a line of a file or a commit's subject that a check refuses or in what
  /// a program it quotes printed, is told by its kind. What gives `say` a line masks a key itself only
  /// where it cuts a text or joins its lines before (`cutWithoutKeys`, `onOneLineWithoutKeys`).
  package var asPrinted: String {
    switch self {
    case .passed(let text), .failed(let text): withoutKeys(text)
    }
  }
}

/// A reader that is gone (`one-gate test | head`) ends the gate as a signal does, its cleanup done, so a line that finds
/// none is dropped.
@Sendable package func say(_ line: Line) {
  let printed = Data("\(line.asPrinted)\n".utf8)
  switch line {
  case .passed: try? FileHandle.standardOutput.write(contentsOf: printed)
  case .failed: try? FileHandle.standardError.write(contentsOf: printed)
  }
}
