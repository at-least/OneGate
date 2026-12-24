import Foundation

/// How much of what a program printed is held at once, beside the part that is asked for.
private let bytesReadAtOnce = 64 * 1024

/// What a program printed, or prints, read from its beginning to its end, `bytesReadAtOnce` in memory at once: past them the
/// next are read over them.
package struct BytesRead: ~Copyable {
  private let descriptor: Int32
  /// What is read, for a refusal.
  private let name: String
  private var block = [UInt8](repeating: 0, count: bytesReadAtOnce)
  private var rest = 0..<0

  /// The bytes ended before all that was asked for came.
  struct EndedEarly: Error, CustomStringConvertible {
    let description: String
  }

  /// Takes the descriptor, which it closes once it is let go of.
  init(from descriptor: Int32, named name: String) {
    (self.descriptor, self.name) = (descriptor, name)
  }

  package init(file path: String, printedBy words: [String]) throws {
    let descriptor = unsafe open(path, O_RDONLY | O_CLOEXEC)
    guard descriptor >= 0 else {
      throw Refused(
        unsafe "cannot open what \(named(words)) printed, \(path): \(String(cString: strerror(errno)))"
      )
    }
    self.init(from: descriptor, named: "what \(named(words)) printed, \(path)")
  }

  deinit { close(descriptor) }

  /// Whether there is a byte to take.
  private mutating func hasMore() throws -> Bool {
    if !rest.isEmpty { return true }
    // by the system's own call, as a FileHandle on macOS may keep each block until the caller's work is over
    var count = unsafe read(descriptor, &block, block.count)
    // a signal ends a read that waits: what is asked to end by it closes the pipe, which ends the next
    while count < 0, errno == EINTR { count = unsafe read(descriptor, &block, block.count) }
    guard count >= 0 else {
      throw Refused(unsafe "cannot read \(name): \(String(cString: strerror(errno)))")
    }
    rest = 0..<count
    return count > 0
  }

  /// The bytes up to the next `end`, without it, or those that are left where none comes; nil once all are taken.
  package mutating func part(endedBy end: UInt8) throws -> [UInt8]? {
    guard try hasMore() else { return nil }
    var part: [UInt8] = []
    while try hasMore() {
      let at = block[rest].firstIndex(of: end)
      part += block[rest.lowerBound..<(at ?? rest.upperBound)]
      rest = (at.map { $0 + 1 } ?? rest.upperBound)..<rest.upperBound
      if at != nil { break }
    }
    return part
  }

  /// Takes `count` bytes, and answers the first of them, `most` at the most.
  package mutating func take(_ count: Int, keeping most: Int) throws -> [UInt8] {
    var kept: [UInt8] = []
    var left = count
    while left > 0 {
      guard try hasMore() else {
        throw EndedEarly(description: "\(name) ended \(left) bytes before its end")
      }
      let start = rest.lowerBound
      let end = min(start + left, rest.upperBound)
      kept += block[start..<min(start + most - kept.count, end)]
      left -= end - start
      rest = end..<rest.upperBound
    }
    return kept
  }
}

/// Gives `read` what the program `words` prints as it prints it, so that its length is held neither in memory nor on the
/// disk, and answers what `read` made of it once the program ended with 0. It comes by a pipe that has a name, as a program
/// is given its output by a path. `read` is to take all of it: where it throws before, the program is ended by its next
/// write and that error is thrown. Nothing bounds the time but the program's own end, or a signal's to this process.
package func reading<Made>(
  whatIsPrintedBy words: [String], in folder: String, reading input: String = "/dev/null",
  _ read: (inout BytesRead) throws -> Made
) throws -> Made {
  try inFolder { scratch in
    let (pipe, errors) = ("\(scratch)/pipe", "\(scratch)/errors")
    // open for reading before the program opens it, as each waits for the other else, and so without a wait itself
    guard unsafe mkfifo(pipe, 0o600) == 0,
      case let descriptor = unsafe open(pipe, O_RDONLY | O_NONBLOCK | O_CLOEXEC), descriptor >= 0
    else {
      throw Refused(
        unsafe "cannot make the pipe \(pipe) for what \(named(words)) prints: \(String(cString: strerror(errno)))"
      )
    }
    let program: Running
    do {
      program = try Running(
        words, in: folder, input: input, output: .file(pipe), errors: .file(errors))
    } catch {
      close(descriptor)
      throw error
    }
    func made() -> Result<Made, any Error> {
      var bytes = BytesRead(from: descriptor, named: "what \(named(words)) prints")
      return Result {
        // the program has opened it by now, so from here on a read waits for what is not written yet
        guard fcntl(descriptor, F_SETFL, 0) == 0 else {
          throw Refused(
            unsafe "cannot wait for what \(named(words)) prints: \(String(cString: strerror(errno)))"
          )
        }
        return try read(&bytes)
      }
    }
    let result = made()
    let end = try program.wait()
    if case .failure(let error) = result, !(error is BytesRead.EndedEarly) { throw error }
    guard end == .exited(0) else {
      throw refusal(
        of: words, end, saying: try printed(by: words, to: errors, whichEndedWith: end), "")
    }
    return try result.get()
  }
}
