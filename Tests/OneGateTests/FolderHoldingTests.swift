import Testing

@testable import OneGate
@testable import OneGateSteps

/// As NSString's deletingLastPathComponent answers, where that does not end the process and no slashes stand side by side.
@Test(arguments: [
  ("a", ""), ("é", ""), ("字", ""), ("a/", ""), (".", ""), ("./", ""), ("", ""), ("ab", ""),
  ("a/b", "a"), ("a/b/", "a"), ("a//b", "a"), ("a/b/c.swift", "a/b"), ("./a", "."), ("../a", ".."),
  ("/", "/"), ("/a", "/"), ("/a/", "/"), ("/a/b", "/a"),
  ("a//b/c", "a//b"), ("//a/b", "//a"), ("..", ""), ("//", "/"),
  // the slash and the mark after it are one Character
  ("a/\u{301}b", "a"),
])
func theFolderHoldingAPathIsFound(path: String, folder: String) {
  #expect(folderHolding(path) == folder)
}
