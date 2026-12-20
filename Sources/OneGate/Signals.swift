import Foundation
import Synchronization

// MARK: The signal that came

/// Written by the signal handler and read between programs: the first signal, set once for good, and how many came.
private let interruption = Atomic<Int32>(0)
private let interruptions = Atomic<Int32>(0)

var isInterrupted: Bool { interruption.load(ordering: .sequentiallyConsistent) != 0 }

package var interruptedStatus: Int32? {
  isInterrupted ? 128 + interruption.load(ordering: .sequentiallyConsistent) : nil
}

var signalsSoFar: Int32 { interruptions.load(ordering: .sequentiallyConsistent) }

public func refuseIfInterrupted() throws {
  if isInterrupted { throw interruptedRefusal() }
}

func interruptedRefusal() -> Refused {
  Refused("ended by signal \(interruption.load(ordering: .sequentiallyConsistent))")
}

/// SIGPIPE too, as a gate whose reader is gone ends with its cleanup done.
private let signalsThatEnd = [SIGINT, SIGTERM, SIGHUP, SIGPIPE]

func signalsHandled() -> sigset_t {
  var set = sigset_t()
  unsafe sigemptyset(&set)
  for signal in signalsThatEnd {
    unsafe sigaddset(&set, signal)
  }
  return set
}

private func name(of signal: Int32) -> StaticString {
  switch signal {
  case SIGINT: "SIGINT"
  case SIGTERM: "SIGTERM"
  case SIGHUP: "SIGHUP"
  default: "SIGPIPE"
  }
}

/// The first signal is passed on to the programs and said at once, who sent it and where the gate was, as a second may
/// come before the cleanup is over; `saidWhenSignalled` says the rest. A second ends this process at once, its cleanup
/// undone, as it would with no handler: a test process that starts programs stops on it.
let handlersInstalled: Void = {
  // each made here, as making one in the handler would allocate or wait for the thread that makes it
  makeProgramSlots()
  _ = isInterrupted
  _ = signalsSoFar
  _ = placeNow()
  _ = placeAtTheSignal
  _ = firstLine
  _ = secondLine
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
      if isFirst { placeAtTheSignal.addPlace() }
      // put together before the signal is passed on, which ends a sender that the gate itself started
      let line = isFirst ? firstLine : secondLine
      line.add("gate: ")
      line.add(name(of: signal))
      if !isFirst { line.add(" after another signal") }
      unsafe line.addSender(info)
      line.add(placeAtTheSignal)
      signalPrograms(signal)
      if isFirst {
        interruptions.wrappingAdd(1, ordering: .sequentiallyConsistent)
        // no reader is left to tell of a SIGPIPE
        if signal == SIGPIPE { return }
        line.add(
          ": it is passed on to the programs that run, and what the gate made is deleted; a second signal ends the gate at once\n"
        )
        line.write()
        return
      }
      signalPrograms(SIGKILL)
      line.add(
        ": the programs are killed and the gate ends at once, its cleanup undone: what its steps made may be left\n"
      )
      line.write()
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
  // one at a time on a thread, as both write their lines
  action.sa_mask = signalsHandled()
  for signal in signalsThatEnd {
    unsafe sigaction(signal, &action, nil)
  }
}()

// MARK: Where the gate is

/// What the gate is doing, or did last, for the handler to read at any moment: never freed, as it may be reading it.
@safe private struct Place {
  let text: UnsafePointer<CChar>
  let since: Int64
  let isOver: Bool
  /// The file that a gate in a container writes its own place to.
  let inside: UnsafePointer<CChar>?

  var said: String { unsafe String(cString: text) }
}

/// The address of the newest.
private let place = Atomic<UInt>(
  unsafe kept(Place(text: copy("its start"), since: milliseconds(), isOver: true, inside: nil)))

private func kept(_ new: Place) -> UInt {
  let made = UnsafeMutablePointer<Place>.allocate(capacity: 1)
  unsafe made.initialize(to: new)
  return UInt(bitPattern: made)
}

private func placeNow() -> Place? {
  let address = place.load(ordering: .sequentiallyConsistent)
  return unsafe UnsafePointer<Place>(bitPattern: address)?.pointee
}

private func copy(_ text: String) -> UnsafePointer<CChar> {
  let bytes = onOneLine(text).utf8CString
  let made = UnsafeMutablePointer<CChar>.allocate(capacity: bytes.count)
  for (at, byte) in bytes.enumerated() { unsafe made[at] = byte }
  return unsafe UnsafePointer(made)
}

/// Runs the work as `what` ("the step app/ui"), which a signal's lines name. What runs inside another names both. After
/// a signal nothing changes it: the cleanup is no place of its own.
func during<Made, Failure: Error>(
  _ what: String, inside file: String? = nil, _ work: () throws(Failure) -> Made
) throws(Failure) -> Made {
  if isInterrupted { return try work() }
  let now = placeNow()
  let outer = now?.isOver == true ? nil : now
  let text = outer.map { "\(what) in \($0.said)" } ?? what
  unsafe stand(
    at: Place(
      text: copy(text), since: milliseconds(), isOver: false, inside: file.map { unsafe copy($0) }))
  defer {
    if !isInterrupted {
      unsafe stand(
        at: outer ?? Place(text: copy(text), since: milliseconds(), isOver: true, inside: nil))
    }
  }
  return try work()
}

/// The variable that names the file a gate in a container says its place in, for the gate outside to read: a signal's
/// lines of the one inside may never come out.
let placeVariable = "ONEGATE_PLACE"

private func stand(at new: Place) {
  place.store(kept(new), ordering: .sequentiallyConsistent)
  if let file = environmentOfTheGate[placeVariable] {
    try? Data("\(new.isOver ? "after" : "in") \(new.said)".utf8).write(
      to: URL(fileURLWithPath: file), options: .atomic)
  }
}

private func milliseconds() -> Int64 {
  var now = timespec()
  unsafe clock_gettime(CLOCK_MONOTONIC, &now)
  return Int64(now.tv_sec) * 1000 + Int64(now.tv_nsec) / 1_000_000
}

// MARK: A line put together in the handler

/// Where the gate was when the first signal came, as each line of its end says it: the file it may be read of is gone
/// by the last.
private let placeAtTheSignal = RawLine()
private let firstLine = RawLine()
private let secondLine = RawLine()

/// Put together and written by calls to the system alone: the handler may have interrupted the very thread that holds
/// the lock of an allocation or of the output.
@safe private final class RawLine: Sendable {
  private static let capacity = 3000
  /// Of a command's words, as a compiler's fill pages.
  private static let longestCommand = 300

  /// With room behind the line for what a file holds, which is read there.
  private nonisolated(unsafe) let bytes: UnsafeMutablePointer<UInt8> = .allocate(
    capacity: capacity + longestCommand + 8)
  private nonisolated(unsafe) let count: UnsafeMutablePointer<Int> = .allocate(capacity: 1)
  #if canImport(Darwin)
    /// All the words of a process, which the system gives whole or not at all.
    private static let longestWords = 1 << 20
    private nonisolated(unsafe) let words: UnsafeMutablePointer<UInt8> = .allocate(
      capacity: longestWords)
  #endif

  init() { unsafe count.initialize(to: 0) }

  var text: String {
    unsafe String(decoding: UnsafeBufferPointer(start: bytes, count: count.pointee), as: UTF8.self)
  }

  private func add(byte: UInt8) {
    guard unsafe count.pointee < Self.capacity else { return }
    unsafe bytes[count.pointee] = byte
    unsafe count.pointee += 1
  }

  func add(_ text: StaticString) {
    for at in 0..<text.utf8CodeUnitCount { unsafe add(byte: text.utf8Start[at]) }
  }

  func add(_ number: Int64) {
    var divisor: Int64 = 1
    while number / divisor >= 10 { divisor *= 10 }
    while divisor > 0 {
      add(byte: UInt8(ascii: "0") + UInt8(number / divisor % 10))
      divisor /= 10
    }
  }

  func add(_ other: RawLine) {
    for at in 0..<(unsafe other.count.pointee) { unsafe add(byte: other.bytes[at]) }
  }

  private func add(from text: UnsafePointer<CChar>) {
    var at = 0
    while unsafe text[at] != 0 {
      unsafe add(byte: UInt8(bitPattern: text[at]))
      at += 1
    }
  }

  /// Each byte no line can hold, and the NUL between two words, as a space.
  private func add(_ from: UnsafePointer<UInt8>, upTo length: Int) {
    var length = length
    while length > 0, unsafe from[length - 1] <= 32 { length -= 1 }
    let isCut = length > Self.longestCommand
    if isCut {
      length = Self.longestCommand
      // not in the middle of a character
      while length > 0, unsafe from[length] & 0xC0 == 0x80 { length -= 1 }
    }
    for at in 0..<length { unsafe add(byte: from[at] < 32 || from[at] == 127 ? 32 : from[at]) }
    if isCut { add(" …") }
  }

  func addSender(_ info: UnsafeMutablePointer<siginfo_t>?) {
    guard let info = unsafe info else { return }
    #if canImport(Darwin)
      let sender = unsafe info.pointee.si_pid
      let user = unsafe info.pointee.si_uid
    #else
      // of the kernel's own, as a terminal's key, the fields hold no process
      let isAProcess = unsafe info.pointee.si_code <= 0
      let sender = unsafe isAProcess ? info.pointee._sifields._kill.si_pid : 0
      let user = unsafe info.pointee._sifields._kill.si_uid
    #endif
    if sender == getpid() {
      add(", which this gate sent itself")
      return
    }
    guard sender > 0 else {
      add(", whose sender the system does not name, as of a key of the terminal")
      return
    }
    add(", sent by process ")
    add(Int64(sender))
    add(" (")
    let before = unsafe count.pointee
    addCommand(of: sender)
    if unsafe count.pointee == before {
      let isGone = kill(sender, 0) == -1 && errno == ESRCH
      add(
        isGone
          ? "gone before its command could be read" : "whose command the system does not give")
    }
    if user != getuid() {
      add(", of the user ")
      add(Int64(user))
    }
    add(")")
  }

  #if canImport(Darwin)
    private func addCommand(of pid: pid_t) {
      var name = (CTL_KERN, KERN_PROCARGS2, pid)
      var size = Self.longestWords
      let isRead = withUnsafeMutablePointer(to: &name) { name in
        unsafe name.withMemoryRebound(to: Int32.self, capacity: 3) { name in
          unsafe sysctl(name, 3, words, &size, nil, 0) == 0
        }
      }
      if isRead, size > 4 {
        // how many words there are, the program's path, NULs, and the words, a NUL after each
        var left = unsafe UnsafeRawPointer(words).loadUnaligned(as: Int32.self)
        var at = 4
        while at < size, unsafe words[at] != 0 { at += 1 }
        while at < size, unsafe words[at] == 0 { at += 1 }
        let from = at
        while at < size, left > 0 {
          if unsafe words[at] == 0 { left -= 1 }
          at += 1
        }
        unsafe add(words + from, upTo: at - from)
        return
      }
      // of another user's the system gives the name alone
      let length = unsafe proc_name(pid, words, 256)
      unsafe add(words, upTo: Int(max(length, 0)))
    }
  #else
    private func addCommand(of pid: pid_t) {
      let before = unsafe count.pointee
      addFile("/cmdline", of: pid)
      // one that has ended and is not yet waited for has its name alone
      if unsafe count.pointee == before { addFile("/comm", of: pid) }
    }

    private func addFile(_ file: StaticString, of pid: pid_t) {
      // the path is put together where the line goes on, and what the file holds is written over it
      let start = unsafe count.pointee
      add("/proc/")
      add(Int64(pid))
      add(file)
      add(byte: 0)
      let path = unsafe bytes + start
      let descriptor = unsafe path.withMemoryRebound(to: CChar.self, capacity: 1) {
        unsafe open($0, O_RDONLY | O_CLOEXEC)
      }
      unsafe count.pointee = start
      guard descriptor >= 0 else { return }
      defer { close(descriptor) }
      let length = unsafe read(descriptor, path, Self.longestCommand + 8)
      unsafe add(path, upTo: max(length, 0))
    }
  #endif

  func addPlace() {
    guard let place = placeNow() else { return }
    add(", ")
    add(max(0, milliseconds() - place.since) / 1000)
    add(place.isOver ? " s after " : " s into ")
    unsafe add(from: place.text)
    guard let file = unsafe place.inside else { return }
    let descriptor = unsafe open(file, O_RDONLY | O_CLOEXEC)
    guard descriptor >= 0 else { return }
    defer { close(descriptor) }
    add(" (which was ")
    let length = unsafe read(descriptor, bytes + count.pointee, Self.longestCommand)
    unsafe add(bytes + count.pointee, upTo: max(length, 0))
    add(")")
  }

  /// To the errors, and not waited for longer than a second, as a reader that reads no more would hold the cleanup.
  func write() {
    var ready = pollfd(fd: STDERR_FILENO, events: Int16(POLLOUT), revents: 0)
    guard unsafe poll(&ready, 1, 1000) == 1 else { return }
    #if canImport(Darwin)
      _ = unsafe Darwin.write(STDERR_FILENO, bytes, count.pointee)
    #else
      _ = unsafe Glibc.write(STDERR_FILENO, bytes, count.pointee)
    #endif
  }
}

// MARK: How it ended

/// What the last line of a gate that a signal ends says it did.
private struct Told {
  var ended: [String] = []
  var deleted: [String] = []
  var left: [String] = []
  /// Steps and parts.
  var recorded: [String] = []
  /// The standard and the gate's own tests, which every run holds first.
  var recordedOfTheGateItself: [String] = []
}

private let told = Mutex(Told())

/// Noted by what ends, deletes or leaves something, and said only when a signal ended the gate.
func tellOfTheEnd(ended: String? = nil, deleted: String? = nil, left: String? = nil) {
  guard isInterrupted else { return }
  told.withLock {
    if let ended { $0.ended.append(onOneLine(ended)) }
    if let deleted { $0.deleted.append(deleted) }
    if let left { $0.left.append(onOneLine(left)) }
  }
}

/// A script among a program's words, or an error, has lines of its own, and may fill pages.
private func onOneLine(_ text: String) -> String {
  let longest = 600
  let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
  return line.count > longest ? "\(line.prefix(longest)) …" : line
}

/// A pass written down, noted before a signal too: it stands though a signal ends the run after it.
func tellOfTheRecord(_ what: String, isOfTheGateItself: Bool = false) {
  told.withLock {
    if isOfTheGateItself {
      $0.recordedOfTheGateItself.append(what)
    } else {
      $0.recorded.append(what)
    }
  }
}

/// Runs a gate's work, which answers its exit status. When a signal ended it, says so last, once all is cleaned up, and
/// answers the status a shell gives that signal's end.
package func saidWhenSignalled(say: (Line) -> Void = say, _ work: () -> Int32) -> Int32 {
  _ = handlersInstalled
  let status = work()
  // a reader that went once it had what it wanted (gate times | head -1) ends no work that was done
  guard let signalled = interruptedStatus, signalled == status || signalled != 128 + SIGPIPE else {
    return status
  }
  sayHowASignalEndedIt(say: say)
  return signalled
}

func sayHowASignalEndedIt(say: (Line) -> Void = say) {
  guard let status = interruptedStatus else { return }
  let all = told.withLock { $0 }
  func list(_ these: [String], none: String) -> String {
    these.isEmpty ? none : these.joined(separator: "; ")
  }
  let itself = all.recordedOfTheGateItself.joined(separator: " and ")
  let recorded =
    list(all.recorded, none: "no step and no part")
    + (itself.isEmpty ? "" : "\(all.recorded.isEmpty ? ", but" : ";") before the signal \(itself)")
  say(
    .failed(
      "gate: ended by \(name(of: status - 128)), exit status \(status)\(placeAtTheSignal.text). "
        + "Ended: \(list(all.ended, none: "no program, as none ran")). "
        + "Deleted: \(list(all.deleted, none: "no simulator, container, part's folder or package half installed")). "
        + "Left: \(list(all.left, none: "nothing it knows of")). "
        + "Recorded as passed: \(recorded)."))
}
