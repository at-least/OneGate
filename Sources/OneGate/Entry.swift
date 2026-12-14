import Foundation

// What a gate's main calls around its parts: how it says a line, and how a command other than the gate ends.

/// Writes `line` unbuffered, passed lines to standard output and failed ones to standard error: a line said is in the
/// log though the gate is killed after it (a second signal, a memory limit), where a buffered one would be lost.
@Sendable public func say(_ line: Line) {
  switch line {
  case .passed(let text): FileHandle.standardOutput.write(Data("\(text)\n".utf8))
  case .failed(let text): FileHandle.standardError.write(Data("\(text)\n".utf8))
  }
}

/// Answers what `work` made, for a gate's command other than the gate (format, a release's check). When it throws,
/// says `gate: <error>` and ends this process with 1, or, when a signal asked the process to end, with 128 and the
/// signal's number, as a shell says that signal's end, saying nothing of it.
public func exitOnError<Made>(_ work: () throws -> Made) -> Made {
  do {
    return try work()
  } catch {
    if let status = interruptedStatus { exit(status) }
    say(.failed("gate: \(error)"))
    exit(1)
  }
}
