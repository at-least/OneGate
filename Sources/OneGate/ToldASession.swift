import Foundation

/// The status with which a program that tells a session says that it sent nothing.
let nothingWasSent: Int32 = 3

/// What is known of a message once the program that tells a session ended. A message that is told twice has the same work
/// done twice, so it is told again where nothing was sent, and there alone.
package enum ToldASession {
  /// The session has it.
  case taken
  /// Nothing was sent, or the program did not start.
  case notSent(why: String)
  /// The session may have it and may not.
  case notKnown(why: String)

  /// Runs the program `words`, which README's section on `one-gate test-main` says the statuses of. One that began and
  /// gave no status, as a signal or its bound ended it, may have sent the message before.
  package init(by words: [String], stoppingAfter seconds: Int) {
    var hasBegun = false
    var end: End?
    var why: String
    do {
      why = try inFolder { scratch in
        let output = "\(scratch)/output"
        let program = try Running(words, output: .file(output), errors: .file(output))
        hasBegun = true
        let itsEnd = try program.wait(stoppingAfter: seconds)
        end = itsEnd
        let said = try printed(by: words, to: output, whichEndedWith: itsEnd)
        return "\(words[0]) ended with \(itsEnd): \(OneGate.why(said))"
      }
    } catch { why = "\(error)" }
    self =
      switch end {
      case .exited(0): .taken
      case .exited(nothingWasSent): .notSent(why: why)
      default: hasBegun ? .notKnown(why: why) : .notSent(why: why)
      }
  }
}
