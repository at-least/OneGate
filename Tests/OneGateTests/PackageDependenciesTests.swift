import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private let manifest = """
  // swift-tools-version: 6.2
  import CompilerPluginSupport
  import PackageDescription


  """

/// SwiftPM builds the imported module first only where a dependency names it, and says nothing of one no file imports.
@Test func aTargetsDependenciesAreWhatItsFilesImport() throws {
  try inRepository([
    "Package.swift": manifest + """
      let package = Package(
        name: "P", platforms: [.macOS(.v26)],
        targets: [
          .target(name: "Store"), .target(name: "Journal"), .target(name: "CZip"),
          .macro(name: "Macros"), .executableTarget(name: "a-tool"),
          .target(name: "Pages", dependencies: ["Journal", "CZip"]),
          .testTarget(
            name: "PagesTests", dependencies: ["Pages", "a-tool", "Macros", "CZip"], exclude: ["left-out"]),
          .testTarget(name: "ToolTests"),
        ])
      """,
    "Sources/Store/a.swift": "public let a = 1\n",
    "Sources/Journal/a.swift": "public let a = 1\n",
    "Sources/CZip/a.c": "int a = 1;\n",
    "Sources/CZip/include/a.h": "extern int a;\n",
    "Sources/Macros/a.swift": "let a = 1\n",
    "Sources/a-tool/main.swift": "print(1)\n",
    // each import counts, whichever clause is built, and what a text holds is none
    "Sources/Pages/a.swift":
      "import Foundation\n#if os(Windows)\n  internal import struct `Journal`.Entry\n#else\n  import Store\n#endif\n",
    "Sources/Pages/b.swift": "import Store\nlet text = \"\"\"\n  import CZip\n  \"\"\"\n",
    // the test starts a-tool, and imports nothing of it
    "Tests/PagesTests/a.swift": "@testable import Pages\n// import CZip\nimport Testing\n",
    "Tests/PagesTests/left-out/a.swift": "import CZip\nimport Store\n",
    "Tests/ToolTests/a.swift": "@testable import a_tool\n",
  ]) { folder in
    let off = try dependenciesOffTheImports(package: folder)
    #expect(
      off == [
        "target Pages imports Store (Sources/Pages/a.swift:5) and does not depend on it: add \"Store\" to its "
          + "dependencies",
        "target Pages depends on CZip, which none of its files imports: delete it from its dependencies",
        "target PagesTests depends on CZip, which none of its files imports: delete it from its dependencies",
        "target ToolTests imports a_tool (Tests/ToolTests/a.swift:1) and does not depend on it: add \"a-tool\" to its "
          + "dependencies",
      ])
  }
}

/// A product is one name for modules that have their own.
@Test func aProductIsImportedByAModuleItHolds() throws {
  try inRepository([
    "Package.swift": manifest + """
      let package = Package(
        name: "P", platforms: [.macOS(.v26)], dependencies: [.package(path: "words")],
        targets: [
          .target(name: "ByItsName", dependencies: [.product(name: "a-word", package: "words")]),
          .target(name: "ByAModule", dependencies: [.product(name: "Words", package: "words")]),
          .target(name: "Unused", dependencies: [.product(name: "Words", package: "words")]),
          .target(name: "Undeclared"),
          .testTarget(name: "Starts", dependencies: [.product(name: "speak", package: "words")]),
        ])
      """,
    "Sources/ByItsName/a.swift": "import a_word\n",
    "Sources/ByAModule/a.swift": "import Nouns\n",
    "Sources/Unused/a.swift": "import Foundation\n",
    "Sources/Undeclared/a.swift": "import a_word\n",
    "Tests/Starts/a.swift": "import Testing\n",
    "words/Package.swift": manifest + """
      let package = Package(
        name: "words", platforms: [.macOS(.v26)],
        products: [
          .library(name: "Words", targets: ["Nouns", "Verbs"]), .library(name: "a-word", targets: ["a-word"]),
          .executable(name: "speak", targets: ["speak"]),
        ],
        targets: [
          .target(name: "Nouns"), .target(name: "Verbs"), .target(name: "a-word"), .executableTarget(name: "speak"),
        ])
      """,
    "words/Sources/Nouns/a.swift": "public let a = 1\n",
    "words/Sources/Verbs/a.swift": "public let a = 1\n",
    "words/Sources/a-word/a.swift": "public let a = 1\n",
    "words/Sources/speak/main.swift": "print(1)\n",
  ]) { folder in
    let off = try dependenciesOffTheImports(package: folder)
    #expect(
      off == [
        "target Undeclared imports a_word (Sources/Undeclared/a.swift:1) and does not depend on it: add the product "
          + "a-word to its dependencies, as target ByItsName has it",
        "target Unused depends on Words, which none of its files imports: delete it from its dependencies",
      ])
  }
}

@Test func theStandardRefusesADependencyNoFileImports() throws {
  try inRepository([
    "server/Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    \(standardSwiftSettingsWritten)

    let package = Package(
      name: "P", platforms: [.macOS(.v26)],
      targets: [
        .target(name: "A", dependencies: ["B"], swiftSettings: strict), .target(name: "B", swiftSettings: strict),
      ])

    """,
    "server/Sources/A/a.swift": "let a = 1\n",
    "server/Sources/B/b.swift": "let b = 1\n",
  ]) { folder in
    #expect {
      try refuseDependenciesOffTheImports(["server/Package.swift"], repository: folder)
    } throws: {
      "\($0)".hasPrefix(
        "server/Package.swift: target A depends on B, which none of its files imports: delete it from its "
          + "dependencies\na target's dependencies are what its files import, no more and no less. "
      )
    }
    #expect {
      try refuseWhatIsNotTheStandard(repository: folder)
    } throws: {
      "\($0)".contains("server/Package.swift: target A depends on B, which none of its files")
    }
  }
}
