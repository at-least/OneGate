import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

// The README says a value once by naming the code that holds it, as `name` in Sources/…/File.swift; what it must show
// (a pin, a block to paste) these tests hold to the code.

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(
  path: "../..")

private func readme() throws -> String {
  try String(contentsOf: root.appending(path: "README.md"), encoding: .utf8)
}

/// Each "`name` in <path>" the README writes, with the line it starts on: across a line's end too, and each of the
/// names a list gives one place ("`a` or `b` in <path>").
func pointers(in text: String) -> [(name: String, path: String, line: Int)] {
  let name = #"`[A-Za-z_][A-Za-z0-9_]*(?:\([^`]*\))?`"#
  let place = try? Regex(
    #"((?:"# + name + #"(?:,\s+|\s+or\s+|\s+and\s+))*"# + name
      + #")\s+in\s+((?:Sources|Tests|bin)/[A-Za-z0-9_/.-]*[A-Za-z0-9_])"#)
  guard let place else { return [] }
  return text.matches(of: place).flatMap { found in
    let line = text[..<found.range.lowerBound].count { $0 == "\n" } + 1
    let names = String(found.output[1].substring ?? "").matches(of: /`([A-Za-z_][A-Za-z0-9_]*)/)
    let path = String(found.output[2].substring ?? "")
    return names.map { (String($0.output.1), path, line) }
  }
}

/// The pointers whose file is not there or declares no such name, each as what the README is to be mended by.
func pointersAstray(in text: String, root: URL) -> [String] {
  pointers(in: text).compactMap { name, path, line in
    guard let file = try? String(contentsOf: root.appending(path: path), encoding: .utf8) else {
      return "README.md:\(line) names \(path), which is no file: name the file that holds `\(name)`"
    }
    let declaration = try? Regex(
      #"\b(let|var|func|enum|struct|class|actor|protocol|case)\s+"# + name + #"\b"#)
    let declared =
      path.hasSuffix(".swift")
      ? declaration.map { file.contains($0) } ?? false : file.contains(name)
    return declared
      ? nil
      : "README.md:\(line) names `\(name)` in \(path), which declares none: name where it is declared"
  }
}

@Test func everyPlaceTheREADMENamesHoldsTheName() throws {
  let text = try readme()
  #expect(pointers(in: text).count >= 20)
  #expect(pointersAstray(in: text, root: root) == [])
}

/// A name moved or renamed leaves the README's pointer naming nothing, which is told with its line.
@Test func aPointerToANameNoLongerThereIsTold() {
  let text =
    "a line\nas many as `slowestKept` in Sources/OneGate/Times.swift, and `gone` in Sources/OneGate/Times.swift\n"
    + "`x` in Sources/OneGate/Nowhere.swift, `slowestKept` or `away` in\n  Sources/OneGate/Times.swift\n"
  #expect(
    pointersAstray(in: text, root: root) == [
      "README.md:2 names `gone` in Sources/OneGate/Times.swift, which declares none: name where it is declared",
      "README.md:3 names Sources/OneGate/Nowhere.swift, which is no file: name the file that holds `x`",
      "README.md:3 names `away` in Sources/OneGate/Times.swift, which declares none: name where it is declared",
    ])
}

/// Each version of OneGate the README shows (a pin, a tag to fetch, a folder) is this one.
@Test func everyVersionOfOneGateTheREADMEShowsIsThisOne() throws {
  let versions = try readme().matches(of: /(?:^|[^0-9.])(0\.[0-9]+\.[0-9]+)/).map {
    String($0.output.1)
  }
  #expect(versions.count >= 5)
  #expect(versions.filter { $0 != oneGateVersion } == [])
}

/// A path OneGate's programs share is written in one line of its sources, the constant the others take it from.
@Test func eachSharedPathIsWrittenOnceInTheSources() throws {
  let sources = try FileManager.default.subpathsOfDirectory(
    atPath: root.appending(path: "Sources").path
  )
  .filter { $0.hasSuffix(".swift") }
  let lines = try sources.flatMap { file in
    try String(contentsOf: root.appending(path: "Sources/\(file)"), encoding: .utf8)
      .split(separator: "\n").map { "\(file): \($0)" }
  }
  for path in [
    ".github/workflows/gate.yml", ".cache/onegate/background", "debug/gate",
    "refs/onegate/background",
  ] {
    let writing = lines.filter { $0.contains(path) && !$0.contains("///") }
    #expect(writing.count == 1, "\(path):\n\(writing.joined(separator: "\n"))")
  }
}

/// The Package.swift the README shows has every target built as the standard asks.
@Test func theREADMEsPackageMeetsTheStandard() throws {
  let blocks = try readme().components(separatedBy: "```swift\n").dropFirst().compactMap {
    $0.components(separatedBy: "```").first
  }
  let manifest = try #require(blocks.first { $0.contains("import PackageDescription") })
  let off = try inRepository([
    "Package.swift": manifest, "Sources/ServerGate/a.swift": "let a = 1\n",
    "Sources/gate/main.swift": "print(1)\n",
    "Tests/ServerGateTests/a.swift": "let b = 1\n",
  ]) { folder in
    try swiftTargetsOffTheStandard(package: folder)
  }
  #expect(off == [])
}

/// The README shows the settings a project.yml writes, as the refusal prints them.
@Test func theREADMEHoldsTheXcodeSettingsOfTheStandard() throws {
  let indented = standardXcodeSettingsWritten.split(separator: "\n").map { "  \($0)" }.joined(
    separator: "\n")
  #expect(try readme().contains("```yaml\n\(indented)\n  ```"))
}

/// The README's list of OneGate's own rules on Swift's syntax is the list the rules hold.
@Test func theREADMENamesEachRuleOnSwiftsSyntax() throws {
  let said = try readme().matches(of: /\n  - `([a-z-]+)`(?:,|:)/).map { String($0.output.1) }
  #expect(said == SwiftRule.allCases.map(\.rawValue))
}

/// GitHub's workflow tries the push of a note again on the status a pass whose note was not pushed ends with.
@Test func theWorkflowTriesAgainOnTheStatusOfANoteNotPushed() throws {
  let workflow = try String(
    contentsOf: root.appending(path: ".github/workflows/gate-on-github.yml"), encoding: .utf8)
  #expect(workflow.contains("if ((status != \(passedWithNoNote))); then break; fi"))
}

/// GitHub's Mac lets the run hold as many open files as the container does.
@Test func theWorkflowGivesTheOpenFilesOfARun() throws {
  let workflow = try String(
    contentsOf: root.appending(path: ".github/workflows/gate-on-github.yml"), encoding: .utf8)
  #expect(workflow.contains("ulimit -n \(openFilesOfARun)\n"))
}
