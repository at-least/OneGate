import Foundation
import OneGateFixtures
import Testing

@testable import OneGateSteps

@Test func theNamesInAFolderAreThoseOfAllThatStandsInIt() throws {
  try inFolder { folder in
    try write(["a": "", ".hidden": "", "with a space/below": ""], in: folder)
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/to-none", withDestinationPath: "nowhere")
    #expect(
      try namesIfThere(inFolder: folder)?.sorted() == [".hidden", "a", "to-none", "with a space"])
    try FileManager.default.createDirectory(
      atPath: "\(folder)/empty", withIntermediateDirectories: false)
    #expect(try namesIfThere(inFolder: "\(folder)/empty") == [])
  }
}

/// The system answers ENOENT for the first two and ENOTDIR for the others. On macOS Foundation gives neither of a folder
/// that is not there.
@Test(arguments: ["none", "none/below", "file/below", "file"])
func whereNoFolderStandsThereAreNoNames(path: String) throws {
  try inFolder { folder in
    try write(["file": ""], in: folder)
    #expect(try namesIfThere(inFolder: "\(folder)/\(path)") == nil)
  }
}

@Test(
  .enabled(
    if: geteuid() != 0,
    "root may read a folder whatever its rights, so none is refused: run this test as another user")
)
func aFolderThatMayNotBeReadIsRefusedWithTheSystemsWords() throws {
  try inFolder { folder in
    try write(["closed/a": ""], in: folder)
    let closed = "\(folder)/closed"
    // what is in it may be looked at by its name, and the names may not be read
    try FileManager.default.setAttributes([.posixPermissions: 0o300], ofItemAtPath: closed)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed)
    }
    let refused = #expect(throws: NotRead.self) { try namesIfThere(inFolder: closed) }
    #expect(refused?.path == closed)
    #expect(refused?.why == "Permission denied")
    #expect(refused?.isGone == false)
  }
}

/// The names come from the system some at a time. Here a file takes the folder's place under the descriptor after the first
/// name, so the system refuses the next read: the folder holds more names than one read gives.
@Test func aListingThatBreaksOffIsAnErrorAndNoShortList() throws {
  try inFolder { folder in
    let count = 2000
    let long = String(repeating: "n", count: 200)
    try write(["file": ""], in: folder)
    try write(
      Dictionary(uniqueKeysWithValues: (0..<count).map { ("many/\(long)\($0)", "") }), in: folder)
    #expect(try namesIfThere(inFolder: "\(folder)/many")?.count == count)
    let file = unsafe open("\(folder)/file", O_RDONLY | O_CLOEXEC)
    try #require(file >= 0)
    defer { close(file) }
    let many = unsafe open("\(folder)/many", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
    try #require(many >= 0)
    var read = 0
    let refused = #expect(throws: Refused.self) {
      try eachName(closing: many) { _ in
        if read == 0 { dup2(file, many) }
        read += 1
        return true
      }
    }
    #expect((1..<count).contains(read), "\(read)")
    #expect(
      refused?.description.hasPrefix("it cannot be listed to its end: ") == true,
      "\(String(describing: refused))")
  }
}
