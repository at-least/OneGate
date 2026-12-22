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
          + ".product(name: \"Letters\", package: \"letters\") to its dependencies and .package(path: \"../letters\") to "
          + "the package's",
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

@Test func aDependencyUnderATraitThatIsOffIsOne() throws {
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      traits: [.trait(name: "Extra")], dependencies: [.package(path: "words")],
      targets: [
        .target(name: "Store"),
        .target(
          name: "Pages",
          dependencies: [
            .target(name: "Store", condition: .when(traits: ["Extra"])),
            .product(name: "Words", package: "words", condition: .when(traits: ["Extra"])),
          ]),
      ]
      """),
    "Sources/Store/a.swift": one,
    "Sources/Pages/a.swift": "#if Extra\n  import Store\n  import Nouns\n#endif\n",
    "words/Package.swift": manifest(
      "words",
      "products: [.library(name: \"Words\", targets: [\"Nouns\"])], targets: [.target(name: \"Nouns\")]"
    ),
    "words/Sources/Nouns/a.swift": one,
  ]) { folder in
    let found = try off(folder)
    #expect(found == [])
  }
}

@Test func aModuleOfCIsNamedByItsModuleMap() throws {
  let map =
    "// module of_no_use {\nmodule zipper [system] {\n  header \"a.h\"\n  module inner { export * }\n}\n"
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      dependencies: [.package(path: "words")],
      targets: [
        .target(name: "CNamed"), .target(name: "CElsewhere", publicHeadersPath: "public"),
        .systemLibrary(name: "CSystem"), .target(name: "CUser", dependencies: ["CNamed"]),
        .target(
          name: "ByTheMap",
          dependencies: ["CNamed", "CElsewhere", "CSystem", .product(name: "CWords", package: "words")]),
        .target(name: "Undeclared"),
        .target(name: "Unused", dependencies: ["CNamed", "CSystem"]),
      ]
      """),
    "Sources/CNamed/a.c": "int a = 1;\n",
    "Sources/CNamed/include/a.h": "extern int a;\n",
    "Sources/CNamed/include/module.modulemap": map,
    "Sources/CElsewhere/a.c": "int b = 1;\n",
    "Sources/CElsewhere/public/b.h": "extern int b;\n",
    "Sources/CElsewhere/public/module.modulemap":
      "framework module \"elsewhere\" { header \"b.h\" }\n",
    "Sources/CSystem/module.modulemap": "module SQLite3sys [system] {\n  link \"sqlite3\"\n}\n",
    // its files include what they need, and none of them is Swift
    "Sources/CUser/a.c": "#include \"a.h\"\n",
    "Sources/CUser/include/c.h": "extern int c;\n",
    "Sources/ByTheMap/a.swift":
      "import zipper\nimport elsewhere\nimport SQLite3sys\nimport words_of_c\n",
    "Sources/Undeclared/a.swift": "import SQLite3sys\nimport inner\n",
    "Sources/Unused/a.swift": one,
    "words/Package.swift": manifest(
      "words",
      "products: [.library(name: \"CWords\", targets: [\"CWords\"])], targets: [.target(name: \"CWords\")]"
    ),
    "words/Sources/CWords/a.c": "int d = 1;\n",
    "words/Sources/CWords/include/d.h": "extern int d;\n",
    "words/Sources/CWords/include/module.modulemap": "module words_of_c { header \"d.h\" }\n",
  ]) { folder in
    let found = try off(folder)
    #expect(
      found == [
        "target Undeclared imports SQLite3sys (Sources/Undeclared/a.swift:1) and does not depend on it: add \"CSystem\" "
          + "to its dependencies",
        "target Unused depends on the target CNamed, and none of its files imports zipper: delete \"CNamed\" from its "
          + "dependencies",
        "target Unused depends on the target CSystem, and none of its files imports SQLite3sys: delete \"CSystem\" from "
          + "its dependencies",
      ])
  }
}

@Test func whatIsNotThereToBeImportedMayBeDependedOn() throws {
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      targets: [
        .binaryTarget(name: "Built", path: "Built.artifactbundle"),
        .plugin(name: "Writes", capability: .buildTool()),
        .target(name: "Pages", dependencies: ["Built"], plugins: ["Writes"]),
        .target(name: "Store"),
      ]
      """),
    "Built.artifactbundle/info.json": "{\"schemaVersion\": \"1.0\", \"artifacts\": {}}\n",
    "Plugins/Writes/a.swift": "import PackagePlugin\n",
    "Sources/Pages/a.swift": one,
    "Sources/Store/a.swift": one,
    // SwiftPM has it depend on Pages and Store
    "Snippets/Shown.swift": "import Pages\n",
  ]) { folder in
    let found = try off(folder)
    #expect(found == [])
  }
}

/// Read on this system, the manifest does not hold what it gives to another.
@Test func aDependencyUnderAnIfOfTheManifestIsToldHowToBeWritten() throws {
  func files(_ dependency: String) -> [String: String] {
    [
      "Package.swift": manifest(
        "P",
        "targets: [.target(name: \"Windows\"), .target(name: \"Pages\", dependencies: dependencies)]"
      )
      .replacingOccurrences(of: "let package", with: "\(dependency)\nlet package"),
      "Sources/Windows/a.swift": one,
      "Sources/Pages/a.swift": "#if os(Windows)\n  import Windows\n#endif\n",
    ]
  }
  try inRepository(
    files(
      """
      #if os(Windows)
        let dependencies: [Target.Dependency] = ["Windows"]
      #else
        let dependencies: [Target.Dependency] = []
      #endif
      """)
  ) { folder in
    let found = try off(folder)
    #expect(
      found == [
        "target Pages imports Windows (Sources/Pages/a.swift:2) and does not depend on it: add \"Windows\" to its "
          + "dependencies; where an #if of the manifest gives it to another system alone, write "
          + ".target(name: \"Windows\", condition: .when(platforms: [.macOS])) there, with the systems it is for and in "
          + "no #if, so that each system reads it"
      ])
  }
  try inRepository(
    files(
      "let dependencies: [Target.Dependency] = [.target(name: \"Windows\", condition: .when(platforms: [.windows]))]"
    )
  ) { folder in
    let found = try off(folder)
    #expect(found == [])
  }
}

@Test func aTestTargetIsDependedOnToBeImported() throws {
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      targets: [
        .testTarget(name: "HelpTests"), .testTarget(name: "NamedTests", dependencies: ["HelpTests"]),
        .testTarget(name: "NotNamedTests"), .testTarget(name: "UnusedTests", dependencies: ["HelpTests"]),
      ]
      """),
    "Tests/HelpTests/a.swift": one,
    "Tests/NamedTests/a.swift": "import HelpTests\n",
    "Tests/NotNamedTests/a.swift": "import HelpTests\n",
    "Tests/UnusedTests/a.swift": one,
  ]) { folder in
    let found = try off(folder)
    #expect(
      found == [
        "target NotNamedTests imports HelpTests (Tests/NotNamedTests/a.swift:1) and does not depend on it: add "
          + "\"HelpTests\" to its dependencies",
        "target UnusedTests depends on the target HelpTests, and none of its files imports HelpTests: delete "
          + "\"HelpTests\" from its dependencies",
      ])
  }
}

@Test func anImportIsKnownByItsNameWithoutBackticks() throws {
  try inRepository([
    "Package.swift": manifest(
      "P",
      "targets: [.target(name: \"Store\"), .target(name: \"Pages\", dependencies: [\"Store\"])]"),
    "Sources/Store/a.swift": one,
    // the compiler warns of the second, which no dependency could mend
    "Sources/Pages/a.swift": "import `Store`\nimport Pages\n",
  ]) { folder in
    let found = try off(folder)
    #expect(found == [])
  }
}

/// Whatever it imports is not known, and the rules on Swift's syntax refuse it.
@Test func nothingIsUnusedByATargetWithAFileThatIsNotUTF8() throws {
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      targets: [
        .target(name: "Store"), .target(name: "Journal"), .target(name: "Pages", dependencies: ["Store"]),
      ]
      """),
    "Sources/Store/a.swift": one,
    "Sources/Journal/a.swift": one,
    "Sources/Pages/a.swift": "import Journal\n",
  ]) { folder in
    try Data([0x2f, 0x2f, 0xe9, 0x0a]).write(
      to: URL(fileURLWithPath: "\(folder)/Sources/Pages/b.swift"))
    let found = try off(folder)
    #expect(
      found == [
        "target Pages imports Journal (Sources/Pages/a.swift:1) and does not depend on it: add \"Journal\" to its "
          + "dependencies"
      ])
  }
}

/// The map that names a target of C is the one in the folder of its public headers.
@Test func aModuleMapElsewhereInATargetNamesNothing() throws {
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      targets: [
        .target(name: "CLib", exclude: ["vendor"]), .target(name: "CLinked"),
        .target(name: "Pages", dependencies: ["CLib", "CLinked"]),
      ]
      """),
    "Sources/CLib/a.c": "int a = 1;\n",
    "Sources/CLib/include/a.h": "extern int a;\n",
    "Sources/CLib/vendor/module.modulemap": "module vendored { header \"v.h\" }\n",
    "Sources/CLinked/a.c": "int b = 1;\n",
    "upstream/include/b.h": "extern int b;\n",
    "Sources/Pages/a.swift": "import CLib\nimport zipper\n",
  ]) { folder in
    // a comment in Latin-1, which clang reads
    try (Data([0x2f, 0x2f, 0xe9, 0x0a]) + Data("module zipper { header \"b.h\" }\n".utf8)).write(
      to: URL(fileURLWithPath: "\(folder)/upstream/include/module.modulemap"))
    try FileManager.default.createSymbolicLink(
      atPath: "\(folder)/Sources/CLinked/include", withDestinationPath: "../../upstream/include")
    let found = try off(folder)
    #expect(found == [])
  }
}

/// Two packages may have a product of one name, and a module of one name where the manifest gives it another.
@Test func aProductIsOneOfThePackageItsEntryNames() throws {
  func package(_ name: String, module: String) -> String {
    manifest(
      name,
      "products: [.library(name: \"Utils\", targets: [\"\(module)\"])], targets: [.target(name: \"\(module)\")]"
    )
  }
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      dependencies: [.package(path: "words"), .package(path: "Verbs")],
      targets: [
        .target(name: "Pages", dependencies: [.product(name: "Utils", package: "words")]),
        .target(name: "Unused", dependencies: [.product(name: "Utils", package: "Verbs")]),
        .target(
          name: "Aliased",
          dependencies: [.product(name: "Utils", package: "words", moduleAliases: ["Nouns": "Names"])]),
      ]
      """),
    "Sources/Pages/a.swift": "import Nouns\n",
    "Sources/Unused/a.swift": one,
    "Sources/Aliased/a.swift": "import Names\n",
    "words/Package.swift": package("words", module: "Nouns"),
    "words/Sources/Nouns/a.swift": one,
    "Verbs/Package.swift": package("Verbs", module: "Moods"),
    "Verbs/Sources/Moods/a.swift": one,
  ]) { folder in
    let found = try off(folder)
    #expect(
      found == [
        "target Unused depends on the product Utils of the package verbs, and none of its files imports Moods: delete "
          + ".product(name: \"Utils\", package: \"verbs\") from its dependencies"
      ])
  }
}

/// A module its package holds in no product is brought by the product whose targets need it, and by no other of the
/// package. What one target is told to delete may be what brought another its module.
@Test func whatADeletionTakesFromAnotherTargetIsToldToo() throws {
  try inRepository([
    "app/Package.swift": manifest(
      "app",
      """
      dependencies: [.package(path: "../words")],
      targets: [
        .target(
          name: "Between",
          dependencies: [
            .product(name: "Words", package: "words"), .product(name: "Unneeded", package: "words"),
          ]),
        .target(name: "Pages", dependencies: ["Between"]),
      ]
      """),
    "app/Sources/Between/a.swift": "import Syllables\n",
    "app/Sources/Pages/a.swift": "import Between\nimport Letters\nimport Syllables\n",
    "words/Package.swift": manifest(
      "words",
      """
      products: [
        .library(name: "Words", targets: ["Words"]), .library(name: "Unneeded", targets: ["Unneeded"]),
      ],
      dependencies: [.package(path: "../letters")],
      targets: [
        .target(name: "Syllables", dependencies: [.product(name: "Letters", package: "letters")]),
        .target(name: "Words", dependencies: ["Syllables"]), .target(name: "Unneeded"),
      ]
      """),
    "words/Sources/Syllables/a.swift": "import Letters\n",
    "words/Sources/Words/a.swift": "import Syllables\n",
    "words/Sources/Unneeded/a.swift": one,
    "letters/Package.swift": manifest(
      "letters",
      "products: [.library(name: \"Letters\", targets: [\"Letters\"])], targets: [.target(name: \"Letters\")]"
    ),
    "letters/Sources/Letters/a.swift": one,
  ]) { folder in
    let found = try off(folder, package: "app/Package.swift")
    #expect(
      found == [
        "target Between depends on the product Unneeded of the package words, and none of its files imports Unneeded: "
          + "delete .product(name: \"Unneeded\", package: \"words\") from its dependencies",
        "target Pages imports Letters (app/Sources/Pages/a.swift:2) and does not depend on it: add "
          + ".product(name: \"Letters\", package: \"letters\") to its dependencies and .package(path: \"../letters\") to "
          + "the package's",
        "target Pages imports Syllables (app/Sources/Pages/a.swift:3) and does not depend on it: add "
          + ".product(name: \"Words\", package: \"words\") to its dependencies",
      ])
  }
}

@Test func aBinaryAnotherTargetDependsOnIsAnImportToDeclare() throws {
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      dependencies: [.package(path: "kit")],
      targets: [
        .target(name: "Pages", dependencies: [.product(name: "Kit", package: "kit")]), .target(name: "Undeclared"),
        // the module of a binary may have any name
        .target(name: "Named", dependencies: [.product(name: "Kit", package: "kit")]),
      ]
      """),
    "Sources/Pages/a.swift": "import Kit\n",
    "Sources/Undeclared/a.swift": "import Kit\n",
    "Sources/Named/a.swift": "import AnotherName\n",
    "kit/Package.swift": manifest(
      "kit",
      """
      products: [.library(name: "Kit", targets: ["KitBinary"])],
      targets: [.binaryTarget(name: "KitBinary", path: "Kit.artifactbundle")]
      """),
    "kit/Kit.artifactbundle/info.json": "{\"schemaVersion\": \"1.0\", \"artifacts\": {}}\n",
  ]) { folder in
    let found = try off(folder)
    #expect(
      found == [
        "target Undeclared imports Kit (Sources/Undeclared/a.swift:1) and does not depend on it: add "
          + ".product(name: \"Kit\", package: \"kit\") to its dependencies"
      ])
  }
}

@Test func aPackageToAddIsWrittenWithWhereItIsAndItsVersion() {
  let tagged = entry(
    ofPackageAt: "https://example.com/a.git", in: "/c/checkouts/a", version: "1.2.3", takenBy: "b",
    from: "/c")
  #expect(tagged == ".package(url: \"https://example.com/a.git\", from: \"1.2.3\")")
  let ofABranch = entry(
    ofPackageAt: "https://example.com/a.git", in: "/c/checkouts/a", version: "unspecified",
    takenBy: "b", from: "/c")
  #expect(
    ofABranch
      == ".package(url: \"https://example.com/a.git\", …), with the requirement that the manifest of the package b gives it,"
  )
  let inside = entry(
    ofPackageAt: "/r/app/a", in: "/r/app/a", version: "unspecified", takenBy: "b", from: "/r/app")
  #expect(inside == ".package(path: \"a\")")
  let beside = entry(
    ofPackageAt: "/r/x/a", in: "/r/x/a", version: "unspecified", takenBy: "b", from: "/r/app/y")
  #expect(beside == ".package(path: \"../../x/a\")")
}

/// A repository that takes a product of another, `words`, by its first version, and imports the product's module.
private func inARepositoryThatFetches(
  _ files: [String: String], _ work: (_ folder: String, _ words: String) throws -> Void
) throws {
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
    let own = [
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
    ]
    try inRepository(own.merging(files) { $1 }) { try work($0, words) }
  }
}

/// A raised requirement would otherwise change the Package.resolved git holds, and the first run would add one.
@Test func thePackageJudgedIsLeftAsItWas() throws {
  // it lacks words, which SwiftPM would add
  try inARepositoryThatFetches(["Package.resolved": "{\"pins\": [], \"version\": 2}\n"]) {
    folder, _ in
    // git tells of it once it holds a file
    try FileManager.default.createDirectory(
      atPath: "\(folder)/.build", withIntermediateDirectories: false)
    let found = try off(folder)
    #expect(found == [])
    let changed = try gitAnswer(["status", "--porcelain", "--ignored"], in: folder)
    #expect(changed == "")
  }
}

/// Every run would otherwise wait for each remote, and fail with no network.
@Test func whatTheBuildFolderHoldsIsNotFetchedAgain() throws {
  try inARepositoryThatFetches([:]) { folder, words in
    _ = try answer(["swift", "package", "resolve"], in: folder)
    // it has the version no more, so asked again it would not give it
    try FileManager.default.removeItem(atPath: "\(words)/.git")
    try git(["init", "--quiet"], in: words)
    try commit("another", in: words)
    let found = try off(folder)
    #expect(found == [])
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
