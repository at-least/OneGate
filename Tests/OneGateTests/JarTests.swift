import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func source(in folder: String) throws -> (url: String, sha256: String) {
  try FileManager.default.createDirectory(
    atPath: "\(folder)/source", withIntermediateDirectories: true)
  let file = "\(folder)/source/tool-1.0.jar"
  try Data("the jar's bytes\n".utf8).write(to: URL(fileURLWithPath: file))
  return ("file://\(file)", try sha256(of: file))
}

@Test func aJarIsFetchedOnceAndKeptUnderItsURLsLastPart() throws {
  try inFolder { folder in
    let (url, sha256) = try source(in: folder)
    let jar = Jar(url: url, sha256: sha256)
    let kept = try jar.fetched(into: "\(folder)/jars")
    #expect(kept == "\(folder)/jars/tool-1.0.jar")
    #expect(try String(contentsOfFile: kept, encoding: .utf8) == "the jar's bytes\n")

    try FileManager.default.removeItem(atPath: "\(folder)/source")
    #expect(try jar.fetched(into: "\(folder)/jars") == kept, "a kept jar is not fetched again")
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: "\(folder)/jars") == ["tool-1.0.jar"])
  }
}

@Test func aJarOfAnotherSumIsRefusedAndNotKept() throws {
  try inFolder { folder in
    let (url, sha256) = try source(in: folder)
    let other = String(repeating: "0", count: 64)
    #expect {
      try Jar(url: url, sha256: other).fetched(into: "\(folder)/jars")
    } throws: {
      "\($0)"
        == "\(url) is not the file its sha256 names, \(other), but \(sha256): "
        + "a jar of one-gate.json has the one its release page gives as its \"sha256\"; any other file is "
        + "one this version of OneGate names, so what was fetched is not it: run it again, and if it stays so, "
        + "tell OneGate's repository"
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: "\(folder)/jars") == [])
  }
}

@Test func aJarThatCannotBeFetchedIsRefusedWithWhereToPutIt() throws {
  try inFolder { folder in
    let url = "file://\(folder)/none/tool-1.0.jar"
    #expect {
      try Jar(url: url, sha256: "").fetched(into: "\(folder)/jars")
    } throws: {
      "\($0)".hasSuffix(
        "\(url) was not fetched into \(folder)/jars: the first run needs the network, or put the file there"
      )
    }
  }
}

/// Each lock is installed in a folder of its own: a lock made anew for the same Stylelint is installed, where the
/// folder an older lock filled would be taken as it is on every machine that ran once.
@Test func stylelintIsKeptInAFolderOfItsLock() throws {
  try inFolder { folder in
    #expect(try stylelintHome(in: folder, lock: "a") != stylelintHome(in: folder, lock: "b"))
    #expect(try stylelintHome(in: folder, lock: "a") == stylelintHome(in: folder, lock: "a"))
    #expect(try stylelintHome(in: folder, package: "a") != stylelintHome(in: folder, package: "b"))
    let kept = "\(try stylelintHome(in: folder))/unpacked/node_modules/stylelint/bin/stylelint.mjs"
    try FileManager.default.createDirectory(
      atPath: (kept as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try Data().write(to: URL(fileURLWithPath: kept))
    #expect(try stylelintFetched(into: folder) == kept)
  }
}

/// Told that the folder lacks the program, its reader would delete what is there and meet the same again.
@Test(
  .enabled(
    if: geteuid() != 0,
    "root may write a folder whatever its rights, so nothing is refused: run this test as another user"
  )
)
func whatIsUnpackedAndCannotTakeItsPlaceIsToldInTheSystemsWords() throws {
  try inFolder { folder in
    let home = "\(folder)/home"
    func give(_ rights: Int) throws {
      try FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: home)
    }
    let refused = #expect(throws: Refused.self) {
      try kept("tool", in: home) { unpacking in
        try write(["tool": ""], in: unpacking)
        try give(0o500)
      }
    }
    try give(0o700)
    #expect(
      refused?.description
        == "\(home)/unpacked, which is to hold tool, cannot be made of what was unpacked beside it: Permission denied: mend "
        + "that, as the rights to \(home), and run again")
    let made = try kept("tool", in: home) { try write(["tool": ""], in: $0) }
    #expect(made == "\(home)/unpacked/tool")
    // another run filled it meanwhile
    try FileManager.default.removeItem(atPath: "\(home)/unpacked")
    let others = try kept("tool", in: home) { unpacking in
      try write(["tool": "mine"], in: unpacking)
      try write(["tool": "another's"], in: "\(home)/unpacked")
    }
    #expect(try String(contentsOfFile: others, encoding: .utf8) == "another's")
  }
}
