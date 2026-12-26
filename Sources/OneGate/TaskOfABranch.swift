import Foundation

/// The most bytes that the task of a branch's review may hold.
let taskBound = 256_000

/// The bytes past which a text that is no task is counted no further, for the refusal that says how many it holds.
private let countedOfATask = 64 << 20

/// How long nothing comes of a task before it is said what is waited for, in seconds.
private let secondsOfSilence = 5

/// The text of the task that a branch was written for, read whole from `descriptor`, the standard input of the command: refused
/// where that is a terminal, as nobody types a task there, and where the text is empty or past `taskBound`. It is taken as the
/// bytes that it is, as nothing here reads it. A signal ends the wait for it.
func taskOfABranch(from descriptor: Int32, say: (Line) -> Void) throws -> Data {
  let how = "give the task that the branch was written for on standard input, as `< task.md` does"
  guard isatty(descriptor) == 0 else {
    throw Refused("standard input is a terminal, and no task is typed there: \(how)")
  }
  var task = Data()
  var count = 0
  var block = [UInt8](repeating: 0, count: bytesReadAtOnce)
  let began = ContinuousClock.now
  var isSaid = false
  while count <= countedOfATask {
    try refuseIfInterrupted()
    // for so long alone, as a signal may come between the look above and this wait
    let readiness = wait(for: .bytes, at: descriptor, upTo: .milliseconds(100))
    if case .refused(let error) = readiness {
      throw Refused("standard input cannot be read: \(systemsWords(of: error)): \(how)")
    }
    guard readiness == .ready else {
      if count == 0, !isSaid, ContinuousClock.now - began > .seconds(secondsOfSilence) {
        isSaid = true
        say(
          .passed(
            "one-gate review: waiting for the task on standard input, of which nothing came yet"))
      }
      continue
    }
    let read = unsafe read(descriptor, &block, block.count)
    if read < 0, errno == EINTR || errno == EAGAIN { continue }
    guard read >= 0 else {
      throw Refused("standard input cannot be read: \(systemsWords()): \(how)")
    }
    if read == 0 { break }
    count += read
    if count <= taskBound { task.append(contentsOf: block[..<read]) }
  }
  guard count <= taskBound else {
    let held = count > countedOfATask ? "more than \(countedOfATask)" : "\(count)"
    throw Refused(
      "the task on standard input holds \(held) bytes, and a review is given \(taskBound) at the most: give the text of the "
        + "task alone, without the files and logs that it names")
  }
  guard !String(decoding: task, as: UTF8.self).allSatisfy(\.isWhitespace) else {
    throw Refused(
      "the task on standard input is empty, and the commits are held against it: \(how)")
  }
  return task
}
