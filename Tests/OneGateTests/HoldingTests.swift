import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// The other lets go once it has been said a second time that this one still waits.
@Test func whatWaitsForAFileSaysSoEachWhileAndThatItHasIt() throws {
  try inFolder { folder in
    let path = "\(folder)/file"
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
      openForTheWork = descriptorsOfThisProcess(onTheFileOf: other)
      return flock(other, LOCK_EX | LOCK_NB)
    }
    #expect(answer != 0, "the file was not held for the work")
    #expect(
      said.map { $0.replacing(/[0-9]+s/, with: "0s") } == [
        "onegate: waiting for the other process that holds the kite (\(path))",
        "onegate: still waiting, for 0s now, for the other process that holds the kite",
        "onegate: still waiting, for 0s now, for the other process that holds the kite",
        "onegate: waited 0s for the kite, and holds it now", "worked",
      ])
    // whether another could take it now is not asked, as a program that another test starts has the file held too until
    // it runs
    #expect(openForTheWork == 2, "this one's and the test's own")
    #expect(descriptorsOfThisProcess(onTheFileOf: other) == 1, "the test's own alone")
  }
}

private func descriptorsOfThisProcess(onTheFileOf descriptor: Int32) -> Int {
  func file(of descriptor: Int32) -> stat? {
    var read = stat()
    return unsafe fstat(descriptor, &read) == 0 ? read : nil
  }
  guard let wanted = file(of: descriptor) else { return 0 }
  let open = (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd")) ?? []
  return open.compactMap { Int32($0) }.compactMap(file).count {
    $0.st_dev == wanted.st_dev && $0.st_ino == wanted.st_ino
  }
}
