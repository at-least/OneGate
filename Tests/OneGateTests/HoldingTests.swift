import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// The other lets go once it has been said a second time that this one still waits.
@Test func whatWaitsForAFileSaysSoEachWhileAndThatItHasIt() throws {
  try inFolder { folder in
    // its name has the form of a wait too, as a folder's random name may, and is said as it is
    let path = "\(folder)/9s"
    let other = unsafe open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
    defer { close(other) }
    #expect(flock(other, LOCK_EX | LOCK_NB) == 0)
    var said: [String] = []
    var openForTheWork = 0
    let answer = try whileHolding(path, what: "the kite", sayingEach: .milliseconds(1)) { line in
      if case .passed(let text) = line { said.append(text) }
      if said.count == 3 { flock(other, LOCK_UN) }
    } _: {
      said.append("worked")
      openForTheWork = try descriptorsOfThisProcess(onTheFileOf: other)
      return flock(other, LOCK_EX | LOCK_NB)
    }
    #expect(answer != 0, "the file was not held for the work")
    #expect(
      said.map { $0.replacing(/\ [0-9]+s\ /, with: " 0s ") } == [
        "one-gate: waiting for the other process that holds the kite (\(path))",
        "one-gate: still waiting, for 0s now, for the other process that holds the kite",
        "one-gate: still waiting, for 0s now, for the other process that holds the kite",
        "one-gate: waited 0s for the kite, and holds it now", "worked",
      ])
    // whether another could take it now is not asked, as a program that another test starts has the file held too until
    // it runs
    #expect(openForTheWork == 2, "this one's and the test's own")
    #expect(try descriptorsOfThisProcess(onTheFileOf: other) == 1, "the test's own alone")
  }
}

/// Another run that looks for what a killed one left holds the folder alone for that time, which a clone with many folders
/// makes long.
@Test func whatWaitsForTheFolderThatFormatWritesInSaysSo() throws {
  try inFolder { temporary in
    // its name has the form of a wait, as a folder's random name may, and is said as it is
    let folder = "\(temporary)/9s"
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
    let other = unsafe open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    defer { close(other) }
    #expect(flock(other, LOCK_EX | LOCK_NB) == 0)
    var said: [String] = []
    try whileWriting(in: folder, sayingEach: .milliseconds(1)) { line in
      if case .passed(let text) = line { said.append(text) }
      if said.count == 3 { flock(other, LOCK_UN) }
    } first: { alone in
      said.append("\(alone)")
    } work: {
      said.append("worked")
    }
    let what = "the folder one-gate format writes in"
    #expect(
      said.map { $0.replacing(/\ [0-9]+s\ /, with: " 0s ") } == [
        "one-gate: waiting for the other process that holds \(what) (\(folder))",
        "one-gate: still waiting, for 0s now, for the other process that holds \(what)",
        "one-gate: still waiting, for 0s now, for the other process that holds \(what)",
        "one-gate: waited 0s for \(what), and holds it now",
        "\(FolderHeld.withOthers)", "worked",
      ])
  }
}

private func descriptorsOfThisProcess(onTheFileOf descriptor: Int32) throws -> Int {
  /// Nil where the descriptor is closed, as another test may close one of its own meanwhile.
  func file(of descriptor: Int32) throws -> stat? {
    var read = stat()
    if unsafe fstat(descriptor, &read) == 0 { return read }
    let error = errno
    if error == EBADF { return nil }
    throw Refused(
      unsafe "cannot read the file of the descriptor \(descriptor): \(String(cString: strerror(error)))"
    )
  }
  guard let wanted = try file(of: descriptor) else {
    throw Refused("the descriptor \(descriptor), whose file's descriptors are counted, is closed")
  }
  return try FileManager.default.contentsOfDirectory(atPath: "/dev/fd")
    .compactMap { Int32($0) }.compactMap(file).count {
      $0.st_dev == wanted.st_dev && $0.st_ino == wanted.st_ino
    }
}
