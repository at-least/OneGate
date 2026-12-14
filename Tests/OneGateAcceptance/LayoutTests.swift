import Foundation
import OneGate
import Testing

@Test func aRewriteRunsAgainUntilAPassChangesNothing() throws {
  var passes = 0
  try rewriteUntilUnchanged(by: "ktfmt") {
    passes += 1
    return passes == 2 ? nil : "Done formatting A.kt"
  }
  #expect(passes == 2)
}

@Test func aRewriteThatStillChangesOnItsFourthPassIsRefused() {
  var passes = 0
  #expect {
    try rewriteUntilUnchanged(by: "ktfmt") {
      passes += 1
      return "Done formatting A.kt"
    }
  } throws: {
    "\($0)"
      == "Done formatting A.kt\nktfmt still changed a file on its fourth pass: git diff shows what that pass changed; write it in a "
      + "shape ktfmt leaves as it is"
  }
  #expect(passes == 4)
}

@Test func swiftFormatRefusesALayoutOtherThanItsAndRewritesIt() throws {
  try inFolder { folder in
    let file = "\(folder)/A.swift"
    try Data("let  a =  1\n".utf8).write(to: URL(fileURLWithPath: file))
    #expect {
      try refuseFilesSwiftFormatWouldChange([file], fix: "make format rewrites them")
    } throws: {
      "\($0)".hasPrefix("\(file):1:")
    }
    #expect {
      try refuseFilesSwiftFormatWouldChange([file], fix: "make format rewrites them")
    } throws: {
      "\($0)".hasSuffix(
        "the layout of the files above is not swift-format's: make format rewrites them")
    }
    try rewriteBySwiftFormat([file])
    #expect(try String(contentsOfFile: file, encoding: .utf8) == "let a = 1\n")
    try refuseFilesSwiftFormatWouldChange([file], fix: "make format rewrites them")
  }
}

@Test func aLayoutCheckOrRewriteOfNoFileIsRefused() {
  let refusals: [(String, () throws -> Void)] = [
    ("swift-format", { try refuseFilesSwiftFormatWouldChange([], fix: "") }),
    ("swift-format", { try rewriteBySwiftFormat([]) }),
    // refused before java or the jar is reached, so no network and no java
    ("ktfmt", { try refuseFilesKtfmtWouldChange([], jarFolder: "/nonexistent", fix: "") }),
    ("ktfmt", { try rewriteByKtfmt([], jarFolder: "/nonexistent") }),
  ]
  for (tool, refusal) in refusals {
    #expect {
      try refusal()
    } throws: {
      "\($0)" == "\(tool) was given no file: the list of the files to lay out came out empty"
    }
  }
}
