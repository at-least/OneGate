public import Foundation
import Synchronization

/// Written by the signal handler and read between programs: the first signal, set once for good, and how many came.
private let interruption = Atomic<Int32>(0)
private let interruptions = Atomic<Int32>(0)

public var isInterrupted: Bool { interruptingSignal != nil }

/// The first signal that asked this process to end.
public var interruptingSignal: Int32? {
  let signal = interruption.load(ordering: .sequentiallyConsistent)
  return signal == 0 ? nil : signal
}

var signalsSoFar: Int32 { interruptions.load(ordering: .sequentiallyConsistent) }

/// For work between programs: a wait for a program refuses by itself once a signal came.
public func refuseIfInterrupted() throws(Refused) {
  if isInterrupted { throw refusalOfTheSignal() }
}

func refusalOfTheSignal() -> Refused {
  Refused("ended by signal \(interruption.load(ordering: .sequentiallyConsistent))")
}

/// SIGPIPE too, as a process whose reader is gone ends with its cleanup done.
private let signalsThatEnd = [SIGINT, SIGTERM, SIGHUP, SIGPIPE]

func signalsHandled() -> sigset_t {
  var set = sigset_t()
  unsafe sigemptyset(&set)
  for signal in signalsThatEnd {
    unsafe sigaddset(&set, signal)
  }
  return set
}

/// A program that ran as a signal came, and that was ended for it.
public struct EndedProgram: Sendable {
  /// As `Running.named` gives them.
  public let words: String
  public let pid: Int32
  /// As it still ran `seconds` after it was asked to end.
  public let isKilled: Bool
  /// A process of its group ran on `seconds` after it was killed.
  public let stillRuns: Bool
  public let seconds: Int
}

/// What a process says of a signal. The first two are called in the signal handler, which may have interrupted any
/// thread at any place: they call the system alone, and neither allocate nor take a lock.
@safe public struct SignalReport: Sendable {
  public typealias Came =
    @convention(c) (
      _ signal: Int32, _ isFirst: Bool, _ info: UnsafeMutablePointer<siginfo_t>?
    ) -> Void
  public typealias PassedOn = @convention(c) (_ signal: Int32, _ isFirst: Bool) -> Void

  fileprivate let came: Came
  fileprivate let passedOn: PassedOn
  fileprivate let ended: @Sendable (EndedProgram) -> Void

  /// - Parameters:
  ///   - came: before the signal is passed on to the programs, which ends a sender that this process itself started. A
  ///     SIGPIPE after another signal is told by neither, as each line written after the reader is gone raises one.
  ///   - passedOn: after the programs were sent it and, at a second signal, killed.
  ///   - ended: later, in no handler, for each program the signal ended.
  public init(
    came: @escaping Came, passedOn: @escaping PassedOn,
    ended: @escaping @Sendable (EndedProgram) -> Void
  ) {
    unsafe self.came = unsafe came
    self.passedOn = passedOn
    self.ended = ended
  }
}

/// The address of the report, 0 for none: never freed, as the handler may be reading it.
private let report = Atomic<UInt>(0)

private func reportNow() -> UnsafeMutablePointer<SignalReport>? {
  unsafe UnsafeMutablePointer(bitPattern: report.load(ordering: .sequentiallyConsistent))
}

/// Gives what is said of each signal from now on, in place of any given before.
public func setSignalReport(_ new: SignalReport) {
  let made = UnsafeMutablePointer<SignalReport>.allocate(capacity: 1)
  unsafe made.initialize(to: new)
  report.store(UInt(bitPattern: made), ordering: .sequentiallyConsistent)
}

func tell(of program: EndedProgram) {
  unsafe reportNow()?.pointee.ended(program)
}

/// Takes SIGINT, SIGTERM, SIGHUP and SIGPIPE for this process from now on; the first start of a program does it too.
///
/// The first signal is passed on to the programs that run, and each wait under way ends its program and throws. It ends
/// this process no more than that: work between programs asks `refuseIfInterrupted()`, and a program started after the
/// signal, by a cleanup, runs to its end. A second signal kills the programs and ends this process at once, with its
/// cleanup undone, but for a SIGPIPE, which is passed on alone: each line written after the reader is gone raises one.
public func handleSignals() { _ = handlersInstalled }

private let handlersInstalled: Void = {
  // each made here, as making one in the handler would allocate or wait for the thread that makes it
  makeProgramSlots()
  _ = isInterrupted
  _ = signalsSoFar
  _ = unsafe reportNow()
  var action = sigaction()
  let handler:
    @convention(c) (Int32, UnsafeMutablePointer<siginfo_t>?, UnsafeMutableRawPointer?) -> Void = {
      signal, info, _ in
      let errorBefore = errno
      defer { errno = errorBefore }
      let (isFirst, _) = interruption.compareExchange(
        expected: 0, desired: signal, ordering: .sequentiallyConsistent)
      // each line the cleanup says after its reader is gone raises one more, which asks for nothing new
      if !isFirst, signal == SIGPIPE {
        signalPrograms(signal)
        return
      }
      let report = unsafe reportNow()
      unsafe report?.pointee.came(signal, isFirst, info)
      signalPrograms(signal)
      if isFirst {
        interruptions.wrappingAdd(1, ordering: .sequentiallyConsistent)
        unsafe report?.pointee.passedOn(signal, true)
        return
      }
      signalPrograms(SIGKILL)
      unsafe report?.pointee.passedOn(signal, false)
      var none = sigaction()
      unsafe sigaction(signal, &none, nil)
      raise(signal)
    }
  #if canImport(Darwin)
    unsafe action.__sigaction_u.__sa_sigaction = handler
  #else
    unsafe action.__sigaction_handler.sa_sigaction = handler
  #endif
  // without SA_RESTART: a wait under way ends with EINTR
  action.sa_flags = Int32(SA_SIGINFO)
  // one at a time on a thread, as both tell of theirs
  action.sa_mask = signalsHandled()
  for signal in signalsThatEnd {
    unsafe sigaction(signal, &action, nil)
  }
}()
