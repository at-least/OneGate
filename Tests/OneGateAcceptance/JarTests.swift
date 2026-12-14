import Foundation
import OneGate
import Testing

/// A jar's file in `folder`/source, and its sha256.
private func source(in folder: String) throws -> (url: String, sha256: String) {
  try FileManager.default.createDirectory(
    atPath: "\(folder)/source", withIntermediateDirectories: true)
  let file = "\(folder)/source/tool-1.0.jar"
  try Data("the jar's bytes\n".utf8).write(to: URL(fileURLWithPath: file))
  return ("file://\(file)", String(try answer(["sha256sum", file]).prefix { $0 != " " }))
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
        == "\(url) is not the file its sha256 names, \(other), but \(sha256): give the Jar the sha256 of the file at that URL, from its release page"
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
