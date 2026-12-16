import Foundation
import OneGate
import OneGateFixtures
import Testing

@Test func theFilesListedAreGitsUnderTheFoldersGivenAndNoneItIgnores() throws {
  try inRepository([
    ".gitignore": ".build/\n", "Sources/A.swift": "", "Sources/B.kt": "",
    "Sources/.build/C.swift": "",
    "Tests/D.swift": "", "Other/E.swift": "", "Gone.swift": "",
  ]) { repository in
    try write(["Sources/New.swift": "", "One.swift": ""], in: repository)
    try FileManager.default.removeItem(atPath: "\(repository)/Gone.swift")
    #expect(
      try files(
        under: ["Sources", "Tests", "One.swift"], endingIn: ".swift", repository: repository)
        == ["One.swift", "Sources/A.swift", "Sources/New.swift", "Tests/D.swift"])
    let everywhere = try files(under: ["."], endingIn: ".swift", repository: repository)
    #expect(everywhere.contains("Other/E.swift"))
    #expect(!everywhere.contains("Gone.swift"))
  }
}

@Test func aFolderThatIsNotThereIsRefused() throws {
  try inRepository(["a": "a"]) { repository in
    let refused = #expect(throws: Refused.self) {
      try files(under: ["Moved"], endingIn: ".swift", repository: repository)
    }
    #expect(
      refused?.description == "Moved is not in \(repository): give the gate the path it moved to")
  }
}

@Test func theFilesOfARepositoryInAFolderOfAGitRepositoryAreItsOwnPaths() throws {
  try inRepository(["server/Sources/A.swift": "", "Other.swift": ""]) { repository in
    let listed = try files(under: ["."], endingIn: ".swift", repository: "\(repository)/server")
    #expect(listed == ["Sources/A.swift"])
  }
}

@Test func noFoldersListsNoFiles() throws {
  try inRepository(["Sources/A.swift": ""]) { repository in
    let listed = try files(under: [], endingIn: ".swift", repository: repository)
    #expect(listed == [])
  }
}
