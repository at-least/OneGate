import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Gives `work` the two ends of a pipe with a name, and closes the one it reads from once it is done.
private func withANamedPipe(_ work: (_ reader: Int32, _ writer: FileHandle) throws -> Void) throws {
  try inFolder { folder in
    let path = "\(folder)/pipe"
    try #require(unsafe mkfifo(path, 0o600) == 0)
    // without a wait for the writer, which is opened after it
    let reader = unsafe open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
    try #require(reader >= 0)
    defer { close(reader) }
    let writer = unsafe open(path, O_WRONLY | O_CLOEXEC)
    try #require(writer >= 0)
    try work(reader, FileHandle(fileDescriptor: writer, closeOnDealloc: true))
  }
}

/// macOS's poll tells nothing of the end of such a pipe, so the command waited for ever for a task that had come whole. One
/// that waits again hangs the run, which the step's own bound ends and names.
@Test func aTaskFromAPipeWithANameIsReadToItsEnd() throws {
  try withANamedPipe { reader, writer in
    try writer.write(contentsOf: Data("Add a kite.\n".utf8))
    try writer.close()
    let task = try taskOfABranch(from: reader) { Issue.record("\($0)") }
    #expect(task == Data("Add a kite.\n".utf8))
  }
}

@Test func aPipeWithANameThatIsClosedWithNoByteIsAnEmptyTask() throws {
  try withANamedPipe { reader, writer in
    try writer.close()
    let refused = #expect(throws: Refused.self) {
      try taskOfABranch(from: reader) { Issue.record("\($0)") }
    }
    #expect(refused?.description.hasPrefix("the task on standard input is empty") == true)
  }
}

/// The writer writes and closes only once that was said, so the end comes while it is waited for.
@Test func whatIsWaitedForIsSaidOnceWhereNothingComesAndTheTaskIsTakenThen() throws {
  try withANamedPipe { reader, writer in
    var said: [Line] = []
    let task = try taskOfABranch(from: reader) { line in
      said.append(line)
      do {
        try writer.write(contentsOf: Data("Add a kite.\n".utf8))
        try writer.close()
      } catch { Issue.record("\(error)") }
    }
    #expect(task == Data("Add a kite.\n".utf8))
    #expect(
      said == [
        .passed(
          "one-gate review: waiting for the task on standard input, of which nothing came yet")
      ])
  }
}
