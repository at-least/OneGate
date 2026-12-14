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

@Test func aFileRewrittenInTheSecondTheIndexWasWrittenMakesAnotherTree() throws {
  for _ in 0..<10 {
    let same = try inRepository(["a/x": "1"]) { folder -> Bool in
      let tree = try gitAnswer(["rev-parse", "HEAD^{tree}"], in: folder)
      // the same size, in place, in the second git wrote its index
      try write(["a/x": "2"], in: folder)
      let index = try FileManager.default.attributesOfItem(atPath: "\(folder)/.git/index")
      let file = try FileManager.default.attributesOfItem(atPath: "\(folder)/a/x")
      let seconds = { (attributes: [FileAttributeKey: Any]) in
        Int((attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
      }
      guard seconds(index) == seconds(file) else { return false }
      usleep(1_100_000)
      #expect(try Repository(holding: folder).tree().id != tree)
      return true
    }
    if same { return }
  }
  Issue.record("the file was never rewritten in the second its index was written")
}
