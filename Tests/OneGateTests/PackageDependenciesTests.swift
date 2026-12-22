import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// A manifest whose package is named `name`, by the arguments after its platforms.
private func manifest(_ name: String, _ arguments: String) -> String {
  """
  // swift-tools-version: 6.2
  import CompilerPluginSupport
  import PackageDescription

  let package = Package(
    name: "\(name)", platforms: [.macOS(.v26)],
    \(arguments))

  """
}

private func off(_ folder: String, package manifest: String = "Package.swift") throws -> [String] {
  try dependenciesOffTheImports(ofPackage: manifest, repository: folder)
}

private let one = "public let one = 1\n"

/// SwiftPM builds the imported module first only where a dependency names it, and says nothing of one no file imports.
@Test func aTargetsDependenciesAreWhatItsFilesImport() throws {
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      targets: [
        .target(name: "Store"), .target(name: "Journal"), .target(name: "CZip"),
        .macro(name: "Macros"), .executableTarget(name: "a-tool"),
        .target(name: "Pages", dependencies: ["Journal", "CZip"]),
        .testTarget(
          name: "PagesTests", dependencies: ["Pages", "a-tool", "Macros", "CZip"], exclude: ["left-out"]),
        .testTarget(name: "ToolTests"),
      ]
      """),
    "Sources/Store/a.swift": one,
    "Sources/Journal/a.swift": one,
    "Sources/CZip/a.c": "int a = 1;\n",
    "Sources/CZip/include/a.h": "extern int a;\n",
    "Sources/Macros/a.swift": one,
    "Sources/a-tool/main.swift": "print(1)\n",
    // each import counts, whichever clause is built, and what a text holds is none
    "Sources/Pages/a.swift":
      "import Foundation\n#if os(Windows)\n  internal import struct Journal.Entry\n#else\n  import Store\n#endif\n",
    "Sources/Pages/b.swift": "import Store\nlet text = \"\"\"\n  import CZip\n  \"\"\"\n",
    // the test starts a-tool, and imports nothing of it
    "Tests/PagesTests/a.swift": "@testable import Pages\n// import CZip\nimport Testing\n",
    "Tests/PagesTests/left-out/a.swift": "import CZip\nimport Store\n",
    "Tests/ToolTests/a.swift": "@testable import a_tool\n",
  ]) { folder in
    let found = try off(folder)
    #expect(
      found == [
        "target Pages imports Store (Sources/Pages/a.swift:5) and does not depend on it: add \"Store\" to its "
          + "dependencies",
        "target Pages depends on the target CZip, and none of its files imports CZip: delete \"CZip\" from its "
          + "dependencies",
        "target PagesTests depends on the target CZip, and none of its files imports CZip: delete \"CZip\" from its "
          + "dependencies",
        "target ToolTests imports a_tool (Tests/ToolTests/a.swift:1) and does not depend on it: add \"a-tool\" to its "
          + "dependencies",
      ])
  }
}

/// A product is one name for modules that have their own, which may be another product's name.
@Test func aProductIsKnownByTheModulesItHolds() throws {
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      dependencies: [.package(path: "words")],
      targets: [
        .target(name: "ByItsName", dependencies: [.product(name: "a-word", package: "words")]),
        .target(name: "ByAModule", dependencies: [.product(name: "Words", package: "words")]),
        .target(name: "ByVerbs", dependencies: [.product(name: "Words", package: "words")]),
        .target(name: "ByNouns", dependencies: [.product(name: "Nouns", package: "words")]),
        .target(name: "ByAdverbs", dependencies: [.product(name: "Verbs", package: "words")]),
        .target(name: "Undeclared"),
        .target(name: "Unused", dependencies: [.product(name: "Words", package: "words")]),
        .target(name: "Within", dependencies: [.product(name: "a-word", package: "words")]),
        .testTarget(name: "Starts", dependencies: [.product(name: "speak", package: "words")]),
      ]
      """),
    "Sources/ByItsName/a.swift": "import a_word\n",
    "Sources/ByAModule/a.swift": "import Nouns\n",
    "Sources/ByVerbs/a.swift": "import Verbs\n",
    "Sources/ByNouns/a.swift": "import Nouns\n",
    "Sources/ByAdverbs/a.swift": "import Adverbs\n",
    "Sources/Undeclared/a.swift": "import Adverbs\nimport Nouns\nimport a_word\n",
    "Sources/Unused/a.swift": "import Foundation\n",
    // it is of no product, and reaches the target by a-word alone
    "Sources/Within/a.swift": "import Syllables\n",
    "Tests/Starts/a.swift": "import Testing\n",
    "words/Package.swift": manifest(
      "words",
      """
      products: [
        .library(name: "Words", targets: ["Nouns", "Verbs"]), .library(name: "Nouns", targets: ["Nouns"]),
        // the name of a module it does not hold
        .library(name: "Verbs", targets: ["Adverbs"]), .library(name: "a-word", targets: ["a-word"]),
        .executable(name: "speak", targets: ["speak"]),
      ],
      targets: [
        .target(name: "Nouns"), .target(name: "Verbs"), .target(name: "Adverbs"), .target(name: "Syllables"),
        .target(name: "a-word", dependencies: ["Syllables"]),
        .executableTarget(name: "speak"),
      ]
      """),
    "words/Sources/Nouns/a.swift": one,
    "words/Sources/Verbs/a.swift": one,
    "words/Sources/Adverbs/a.swift": one,
    "words/Sources/a-word/a.swift": "import Syllables\n",
    "words/Sources/Syllables/a.swift": one,
    "words/Sources/speak/main.swift": "print(1)\n",
  ]) { folder in
    let found = try off(folder)
    #expect(
      found == [
        "target Undeclared imports Adverbs (Sources/Undeclared/a.swift:1) and does not depend on it: add "
          + ".product(name: \"Verbs\", package: \"words\") to its dependencies",
        "target Undeclared imports Nouns (Sources/Undeclared/a.swift:2) and does not depend on it: add "
          + ".product(name: \"Nouns\", package: \"words\") to its dependencies",
        "target Undeclared imports a_word (Sources/Undeclared/a.swift:3) and does not depend on it: add "
          + ".product(name: \"a-word\", package: \"words\") to its dependencies",
        "target Unused depends on the product Words of the package words, and none of its files imports Nouns or Verbs: "
          + "delete .product(name: \"Words\", package: \"words\") from its dependencies",
      ])
  }
}

/// A target may be brought a module by a dependency it does not import, so that the build fails once that is deleted.
@Test func whatADependencyToDeleteBroughtIsToldBesideIt() throws {
  try inRepository([
    // in a folder of its own, as the packages it takes stand beside it
    "app/Package.swift": manifest(
      "app",
      """
      dependencies: [.package(path: "../words")],
      targets: [
        .target(name: "ByAProduct", dependencies: [.product(name: "Umbrella", package: "words")]),
      ]
      """),
    "app/Sources/ByAProduct/a.swift": "import DequeModule\nimport Foundation\nimport Letters\n",
    "words/Package.swift": manifest(
      "words",
      """
      products: [
        .library(name: "Umbrella", targets: ["Umbrella"]), .library(name: "All", targets: ["DequeModule", "Umbrella"]),
        .library(name: "Deque", targets: ["DequeModule"]),
      ],
      dependencies: [.package(path: "../letters")],
      targets: [
        .target(name: "DequeModule"),
        .target(name: "Umbrella", dependencies: ["DequeModule", .product(name: "Letters", package: "letters")]),
      ]
      """),
    "words/Sources/DequeModule/a.swift": one,
    "words/Sources/Umbrella/a.swift": "import DequeModule\nimport Letters\n",
    "letters/Package.swift": manifest(
      "letters",
      "products: [.library(name: \"Letters\", targets: [\"Letters\"])], targets: [.target(name: \"Letters\")]"
    ),
    "letters/Sources/Letters/a.swift": one,
  ]) { folder in
    let found = try off(folder, package: "app/Package.swift")
    #expect(
      found == [
        "target ByAProduct imports DequeModule (app/Sources/ByAProduct/a.swift:1) and does not depend on it: add "
          + ".product(name: \"Deque\", package: \"words\") to its dependencies",
        "target ByAProduct imports Letters (app/Sources/ByAProduct/a.swift:3) and does not depend on it: add "
          + ".product(name: \"Letters\", package: \"letters\") to its dependencies and the package letters "
          + "(\(folder)/letters) to the package's, as the package words has it in its own",
        "target ByAProduct depends on the product Umbrella of the package words, and none of its files imports Umbrella: "
          + "delete .product(name: \"Umbrella\", package: \"words\") from its dependencies",
      ])
  }
}

@Test func whatATargetToDeleteBroughtIsToldBesideIt() throws {
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      dependencies: [.package(path: "words")],
      targets: [
        .target(name: "Between", dependencies: [.product(name: "Umbrella", package: "words")]),
        .target(name: "Pages", dependencies: ["Between"]),
      ]
      """),
    // each product is imported by its own name, so the target to delete alone has the packages resolved
    "Sources/Between/a.swift": "import Umbrella\n",
    "Sources/Pages/a.swift": "import DequeModule\n",
    "words/Package.swift": manifest(
      "words",
      """
      products: [
        .library(name: "Umbrella", targets: ["Umbrella"]), .library(name: "Deque", targets: ["DequeModule"]),
      ],
      targets: [.target(name: "DequeModule"), .target(name: "Umbrella", dependencies: ["DequeModule"])]
      """),
    "words/Sources/DequeModule/a.swift": one,
    "words/Sources/Umbrella/a.swift": "import DequeModule\n",
  ]) { folder in
    let found = try off(folder)
    #expect(
      found == [
        "target Pages imports DequeModule (Sources/Pages/a.swift:1) and does not depend on it: add "
          + ".product(name: \"Deque\", package: \"words\") to its dependencies",
        "target Pages depends on the target Between, and none of its files imports Between: delete \"Between\" from its "
          + "dependencies",
      ])
  }
}

/// A raised requirement would otherwise change the Package.resolved git holds, and the first run would add one.
@Test func thePackageJudgedIsLeftAsItWas() throws {
  try inFolder { words in
    try write(
      [
        "Package.swift": manifest(
          "words",
          "products: [.library(name: \"Words\", targets: [\"Nouns\"])], targets: [.target(name: \"Nouns\")]"
        ),
        "Sources/Nouns/a.swift": one,
      ], in: words)
    try git(["init", "--quiet"], in: words)
    try commit("first", in: words)
    try git(["tag", "1.0.0"], in: words)
    try inRepository([
      "Package.swift": manifest(
        "P",
        """
        dependencies: [.package(url: "\(words)", from: "1.0.0")],
        targets: [
          .target(
            name: "Pages",
            dependencies: [.product(name: "Words", package: "\((words as NSString).lastPathComponent)")]),
        ]
        """),
      "Sources/Pages/a.swift": "import Nouns\n",
      // it lacks words, which SwiftPM would add
      "Package.resolved": "{\"pins\": [], \"version\": 2}\n",
    ]) { folder in
      // git tells of it once it holds a file
      try FileManager.default.createDirectory(
        atPath: "\(folder)/.build", withIntermediateDirectories: false)
      let found = try off(folder)
      #expect(found == [])
      let changed = try gitAnswer(["status", "--porcelain", "--ignored"], in: folder)
      #expect(changed == "")
    }
  }
}

@Test func aPackageThatIsNotResolvedIsRefusedBesideTheOthers() throws {
  try inRepository([
    "app/Package.swift": manifest(
      "app",
      """
      dependencies: [.package(path: "../gone")],
      targets: [.target(name: "Pages", dependencies: [.product(name: "Words", package: "gone")])]
      """),
    "app/Sources/Pages/a.swift": one,
    "broken/Package.swift": "// swift-tools-version: 6.2\nimport NoSuchModule\n",
    "server/Package.swift": manifest(
      "server",
      "targets: [.target(name: \"A\"), .target(name: \"B\")]"),
    "server/Sources/A/a.swift": "import B\n",
    "server/Sources/B/b.swift": one,
  ]) { folder in
    let refused = try #require(throws: Refused.self) {
      try refuseDependenciesOffTheImports(
        ["app/Package.swift", "broken/Package.swift", "server/Package.swift"], repository: folder)
    }
    let parts = refused.description.components(separatedBy: "\n\n")
    #expect(
      parts.first?.hasPrefix(
        "server/Package.swift: target A imports B (server/Sources/A/a.swift:1) and does not depend on it: add \"B\" to "
          + "its dependencies\na target's dependencies are what its files import, no more and no less. "
      ) == true)
    #expect(
      parts.dropFirst().first?.hasPrefix(
        "app/Package.swift: what its targets depend on is not judged, as SwiftPM did not answer: target Pages depends on "
          + "the product Words and imports no module of that name, so SwiftPM was asked to resolve the packages it takes, "
          + "which tells the modules of their products: error: the package at '\(folder)/gone' cannot be accessed"
      ) == true)
    #expect(
      refused.description.contains(
        "\n\nbroken/Package.swift: what its targets depend on is not judged, as SwiftPM did not answer: "
      ))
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
    let refused = try #require(throws: Refused.self) {
      try refuseWhatIsNotTheStandard(repository: folder)
    }
    #expect(
      refused.description.contains(
        "server/Package.swift: target A depends on the target B, and none of its files imports B: ")
    )
  }
}
