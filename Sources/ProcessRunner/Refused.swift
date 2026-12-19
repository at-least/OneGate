/// Why something was not done, in the words its reader acts on.
public struct Refused: Error, CustomStringConvertible, Sendable {
  public let description: String
  /// Where a program's end is the cause.
  public let end: End?
  /// Where no folder of the PATH holds the program is the cause, for a caller that knows how it is installed there.
  public let notOnThePath: NotOnThePath?

  public struct NotOnThePath: Equatable, Sendable {
    public let program: String
    /// The PATH it was looked for on.
    public let path: String
  }

  public init(_ description: String) { self.init(description, end: nil) }

  public init(_ description: String, end: End?) {
    self.init(description, end: end, notOnThePath: nil)
  }

  init(_ description: String, end: End? = nil, notOnThePath: NotOnThePath?) {
    self.description = description
    self.end = end
    self.notOnThePath = notOnThePath
  }
}

/// How a program ended. A signal's number is never read as an exit status.
public enum End: Equatable, Sendable, CustomStringConvertible {
  case exited(Int32)
  case signaled(Int32)
  /// Run past its bound, and ended with every process of its group.
  case stopped(after: Int)

  public var description: String {
    switch self {
    case .exited(let status): "exit status \(status)"
    case .signaled(let signal): "signal \(signal)"
    case .stopped(let seconds):
      "its stop past its bound of \(seconds) s, with its group: end what it waited for (a test that hangs, a lock "
        + "another process holds), or give it longer"
    }
  }

  /// For one whose bound is the argument of a call.
  var saidToTheCaller: String {
    if case .stopped = self { "\(self) (stoppingAfter:)" } else { "\(self)" }
  }
}
