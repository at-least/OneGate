import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

@Test func aGitCallThatFailsIsNamedByItsCommand() throws {
  try inRepository(["a/x": "1"]) { folder in
    let repository = try Repository(holding: folder)
    #expect {
      try repository.changed(from: "nothing", to: "HEAD")
    } throws: {
      "\($0)".hasPrefix("git diff-tree -r --name-only -z --no-renames nothing HEAD failed in ")
    }
  }
}

@Test func aFileWhoseNameBeginsWithACombiningMarkIsInsideItsFolder() {
  #expect(isInside("a/\u{301}x", folder: "a"))
  #expect(!isInside("ab/x", folder: "a"))
  #expect(isInside("a", folder: "a/"))
}
