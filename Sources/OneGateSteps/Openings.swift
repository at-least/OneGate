package import Foundation

// The one way that OneGate opens a file: a check of one-gate.json refuses the system's calls, and Foundation's that read a
// file by its path, anywhere else. A signal that a handler without SA_RESTART takes, as that of ProcessRunner is, ends
// `open` and `openat` with EINTR, and Foundation gives that as its error, so a sound file would be told as one that cannot
// be read.

/// `open`, called again for as long as a signal interrupts it. As that, it answers the descriptor, or -1 with `errno`.
///
/// One that may wait for another program, as that of a pipe with a name does, is not called again once a signal asks this
/// run to end, and then answers EINTR: else no signal would end that wait.
package func openUninterrupted(
  _ path: UnsafePointer<CChar>, _ flags: Int32, _ mode: mode_t = 0
) -> Int32 {
  while true {
    let descriptor = unsafe open(path, flags, mode)
    if descriptor >= 0 || errno != EINTR || endsAtASignal(flags) { return descriptor }
  }
}

/// `openat`, as `openUninterrupted`: of `name` in the folder that `folder` is a descriptor of.
func openatUninterrupted(
  _ folder: Int32, _ name: UnsafePointer<CChar>, _ flags: Int32, _ mode: mode_t = 0
) -> Int32 {
  while true {
    let descriptor = unsafe openat(folder, name, flags, mode)
    if descriptor >= 0 || errno != EINTR || endsAtASignal(flags) { return descriptor }
  }
}

/// Whether an opening that a signal interrupted is given up. One of a folder, or that does not block, waits for no program,
/// and what a run removes as it ends is opened so.
private func endsAtASignal(_ flags: Int32) -> Bool {
  flags & (O_DIRECTORY | O_NONBLOCK) == 0 && isInterrupted
}

/// `read` of a file, called again for as long as a signal interrupts it, which took nothing then. What may wait for its
/// bytes, as a pipe, is read where the wait is seen (`BytesRead`, `passingOn`).
func readUninterrupted(
  _ descriptor: Int32, _ bytes: UnsafeMutableRawPointer, _ count: Int
) -> Int {
  while true {
    let length = unsafe read(descriptor, bytes, count)
    if length >= 0 || errno != EINTR { return length }
  }
}

/// `write` to a file, called again for as long as a signal interrupts it, which wrote nothing then: so all of it is in one
/// write still, as what several programs add to one file has to be.
func writeUninterrupted(_ descriptor: Int32, _ bytes: UnsafeRawPointer, _ count: Int) -> Int {
  while true {
    let length = unsafe write(descriptor, bytes, count)
    if length >= 0 || errno != EINTR { return length }
  }
}

/// The file open to be read, by a handle that closes it as it is let go of.
package func fileHandle(toRead path: String) throws(NotRead) -> FileHandle {
  let descriptor = unsafe openUninterrupted(path, O_RDONLY | O_CLOEXEC)
  guard descriptor >= 0 else { throw NotRead(path: path, answering: errno) }
  return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
}
