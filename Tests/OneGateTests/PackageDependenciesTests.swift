import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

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

/// `kept` is where what SwiftPM resolved is kept, a folder that is gone after this look where none is given, and `program`
/// the start of the hash of the program that looks.
private func off(
  _ folder: String, package manifest: String = "Package.swift", keptIn kept: String? = nil,
  by program: String = "0123456789ab"
) throws -> [String] {
  try inFolder { empty in
    try dependenciesOffTheImports(
      ofPackage: manifest, repository: folder, describedBy: PackagesDescribed(atMost: 2),
      keptIn: kept ?? "\(empty)/packages", by: .success(program))
  }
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

/// clang reads a comment as C's, and what stands in one or in the name of a file opens and closes nothing.
@Test func theCommentsOfAModuleMapNameNoModuleAndCloseNone() throws {
  let map = """
    /* once
    module old { */ module zipper [system] { /* } */
      header "}.h" // }
      module inner { export * } }
    /* { */ framework
    module "second" { header "b.h" }

    """
  try inRepository([
    "Package.swift": manifest(
      "P",
      """
      targets: [
        .target(name: "CNamed"), .target(name: "First", dependencies: ["CNamed"]),
        .target(name: "Second", dependencies: ["CNamed"]), .target(name: "Unused", dependencies: ["CNamed"]),
      ]
      """),
    "Sources/CNamed/a.c": "int a = 1;\n",
    "Sources/CNamed/include/}.h": "extern int a;\n",
    "Sources/CNamed/include/module.modulemap": map,
    "Sources/First/a.swift": "import zipper\n",
    "Sources/Second/a.swift": "import second\n",
    "Sources/Unused/a.swift": "import inner\nimport old\n",
  ]) { folder in
    let found = try off(folder)
    #expect(
      found == [
        "target Unused depends on the target CNamed, and none of its files imports second or zipper: delete \"CNamed\" "
          + "from its dependencies"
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

/// A package named `name` with one library, `product`, of one module.
private func package(_ name: String, product: String, module: String) -> [String: String] {
  [
    "\(name)/Package.swift": manifest(
      name,
      "products: [.library(name: \"\(product)\", targets: [\"\(module)\"])], targets: [.target(name: \"\(module)\")]"
    ),
    "\(name)/Sources/\(module)/a.swift": one,
  ]
}

/// SwiftPM builds a target whose one module of the name is renamed with the old name for the new, so the target imports
/// it by the old, and the compiler refuses the new. Where another of that name comes to the target, a product's or the
/// package's own, the old name is that one's and the renamed module has the new alone.
@Test func aRenamedModuleHasItsNewNameAloneWhereAnotherHasTheOldOne() throws {
  let renamed =
    ".product(name: \"Words\", package: \"words\", moduleAliases: [\"Nouns\": \"Names\"])"
  let other = ".product(name: \"Other\", package: \"other\")"
  let files = [
    "Package.swift": manifest(
      "P",
      """
      products: [.library(name: "All", targets: ["Alone", "AloneUnused", "Beside", "BesideUnused"])],
      dependencies: [.package(path: "words"), .package(path: "other")],
      targets: [
        .target(name: "Alone", dependencies: [\(renamed)]), .target(name: "AloneUnused", dependencies: [\(renamed)]),
        .target(name: "Beside", dependencies: [\(renamed), \(other)]),
        .target(name: "BesideUnused", dependencies: [\(renamed), \(other)]),
      ]
      """),
    "Sources/Alone/a.swift": "import Nouns\n",
    "Sources/AloneUnused/a.swift": one,
    "Sources/Beside/a.swift": "import Names\nimport Nouns\n",
    "Sources/BesideUnused/a.swift": "import Nouns\n",
  ].merging(package("words", product: "Words", module: "Nouns")) { $1 }
    .merging(package("other", product: "Other", module: "Nouns")) { $1 }
  func unused(_ target: String, _ module: String) -> String {
    "target \(target) depends on the product Words of the package words, and none of its files imports \(module): delete "
      + ".product(name: \"Words\", package: \"words\") from its dependencies"
  }
  try inRepository(files) { folder in
    let found = try off(folder)
    #expect(found == [unused("AloneUnused", "Nouns"), unused("BesideUnused", "Names")])
  }
  let ofItsOwn = [
    "Package.swift": manifest(
      "P",
      """
      products: [.library(name: "All", targets: ["Beside"])], dependencies: [.package(path: "words")],
      targets: [.target(name: "Nouns"), .target(name: "Beside", dependencies: ["Nouns", \(renamed)])]
      """),
    "Sources/Nouns/a.swift": one,
    "Sources/Beside/a.swift": "import Nouns\n",
  ].merging(package("words", product: "Words", module: "Nouns")) { $1 }
  try inRepository(ofItsOwn) { folder in
    let found = try off(folder)
    #expect(found == [unused("Beside", "Names")])
  }
}

/// Two packages have a product of one name, whose modules have one name too: what an entry renames is of its own package,
/// and each is told once.
@Test func theNewNamesOfAnEntryAreOfTheProductOfItsOwnPackage() throws {
  func renamed(_ package: String, _ name: String) -> String {
    ".product(name: \"Utils\", package: \"\(package)\", moduleAliases: [\"Nouns\": \"\(name)\"])"
  }
  let files = [
    "Package.swift": manifest(
      "P",
      """
      products: [.library(name: "All", targets: ["Pages"])],
      dependencies: [.package(path: "words"), .package(path: "Verbs")],
      targets: [
        .target(name: "Pages", dependencies: [\(renamed("words", "Names")), \(renamed("Verbs", "Moods"))])
      ]
      """),
    "Sources/Pages/a.swift": "import Names\n",
  ].merging(package("words", product: "Utils", module: "Nouns")) { $1 }
    .merging(package("Verbs", product: "Utils", module: "Nouns")) { $1 }
  try inRepository(files) { folder in
    let found = try off(folder)
    #expect(
      found == [
        "target Pages depends on the product Utils of the package verbs, and none of its files imports Moods: delete "
          + ".product(name: \"Utils\", package: \"verbs\") from its dependencies"
      ])
    // each has its new name alone, and which of them is meant is not known
    try write(["Sources/Pages/a.swift": "import Nouns\n"], in: folder)
    let byTheOldName = try off(folder)
    #expect(
      byTheOldName == [
        "target Pages imports Nouns (Sources/Pages/a.swift:1), and its dependencies give each module of that name another: "
          + "import Names, the one of .product(name: \"Utils\", package: \"words\"), or Moods, the one of "
          + ".product(name: \"Utils\", package: \"verbs\")"
      ])
  }
}

/// A product has the name of the package's own target or of a module of the toolchain, and holds neither: the import of
/// that name is none of the product.
@Test func aProductNamedAsAnotherModuleIsNotImportedByThatName() throws {
  let files = [
    "Package.swift": manifest(
      "P",
      """
      dependencies: [.package(path: "words"), .package(path: "tests")],
      targets: [
        .target(name: "Letters"), .target(name: "ByOwn", dependencies: [.product(name: "Letters", package: "words")]),
        .target(name: "ByToolchain", dependencies: [.product(name: "Testing", package: "tests")]),
      ]
      """),
    "Sources/Letters/a.swift": one,
    "Sources/ByOwn/a.swift": "import Letters\n",
    "Sources/ByToolchain/a.swift": "import Testing\n",
  ].merging(package("words", product: "Letters", module: "Nouns")) { $1 }
    .merging(package("tests", product: "Testing", module: "Moods")) { $1 }
  let told = [
    "target ByOwn imports Letters (Sources/ByOwn/a.swift:1) and does not depend on it: add \"Letters\" to its "
      + "dependencies",
    "target ByOwn depends on the product Letters of the package words, and none of its files imports Nouns: delete "
      + ".product(name: \"Letters\", package: \"words\") from its dependencies",
    "target ByToolchain depends on the product Testing of the package tests, and none of its files imports Moods: "
      + "delete .product(name: \"Testing\", package: \"tests\") from its dependencies",
  ]
  try inRepository(files) { folder in
    let found = try off(folder)
    #expect(found == told)
  }
  // nor is it for that name that another package's module of it is the one to import
  let another = files.merging(package("more", product: "More", module: "Testing")) { $1 }.mapValues
  {
    $0.replacingOccurrences(
      of: ".package(path: \"tests\")]", with: ".package(path: \"tests\"), .package(path: \"more\")]"
    )
  }
  try inRepository(another) { folder in
    let found = try off(folder)
    #expect(found == told)
  }
}

/// It is then the one to add to each other target that imports the module.
@Test func aProductThatHoldsTheModuleOfTheToolchainsNameIsImportedByIt() throws {
  let files = [
    "Package.swift": manifest(
      "P",
      """
      dependencies: [.package(path: "tests")],
      targets: [
        .target(name: "Declared", dependencies: [.product(name: "Testing", package: "tests")]),
        .target(name: "Undeclared"),
      ]
      """),
    "Sources/Declared/a.swift": "import Testing\n",
    "Sources/Undeclared/a.swift": "import Testing\n",
  ].merging(package("tests", product: "Testing", module: "Testing")) { $1 }
  try inRepository(files) { folder in
    let found = try off(folder)
    #expect(
      found == [
        "target Undeclared imports Testing (Sources/Undeclared/a.swift:1) and does not depend on it: add "
          + ".product(name: \"Testing\", package: \"tests\") to its dependencies"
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

/// The files of a package, `app`, that takes `words`, and those of `letters`, which `words` alone takes; each product is
/// imported by its own name by the target that depends on it.
private func filesOfThreePackages(importing imports: String) -> [String: String] {
  [
    "app/Package.swift": manifest(
      "app",
      """
      dependencies: [.package(path: "../words")],
      targets: [
        .target(name: "Pages", dependencies: [.product(name: "Words", package: "words")]),
      ]
      """),
    "app/Sources/Pages/a.swift": "import Words\n\(imports)",
    "words/Package.swift": manifest(
      "words",
      """
      products: [
        .library(name: "Words", targets: ["Words"]), .library(name: "Signals", targets: ["Signals"]),
      ],
      dependencies: [.package(path: "../letters")],
      targets: [
        .target(name: "Words", dependencies: ["Signals", .product(name: "Letters", package: "letters")]),
        .target(name: "Signals"),
      ]
      """),
    "words/Sources/Words/a.swift": "import Letters\nimport Signals\n",
    "words/Sources/Signals/a.swift": one,
    "letters/Package.swift": manifest(
      "letters",
      """
      products: [
        .library(name: "Letters", targets: ["Letters"]), .library(name: "Testing", targets: ["Testing"]),
      ],
      targets: [.target(name: "Letters"), .target(name: "Testing")]
      """),
    "letters/Sources/Letters/a.swift": one,
    "letters/Sources/Testing/a.swift": one,
  ]
}

/// The build finds it where another product's build made its module, and nothing else says that the target takes it.
@Test func aProductNoTargetNamesIsAnImportToDeclare() throws {
  try inRepository(filesOfThreePackages(importing: "import Foundation\nimport Signals\n")) {
    folder in
    let found = try off(folder, package: "app/Package.swift")
    #expect(
      found == [
        "target Pages imports Signals (app/Sources/Pages/a.swift:3) and does not depend on it: add "
          + ".product(name: \"Signals\", package: \"words\") to its dependencies"
      ])
  }
}

@Test func aPackageTheManifestLacksIsToldWithItsEntry() throws {
  try inRepository(filesOfThreePackages(importing: "import Letters\n")) { folder in
    let found = try off(folder, package: "app/Package.swift")
    #expect(
      found == [
        "target Pages imports Letters (app/Sources/Pages/a.swift:2) and does not depend on it: add "
          + ".product(name: \"Letters\", package: \"letters\") to its dependencies and .package(path: \"../letters\") to "
          + "the package's"
      ])
  }
}

/// `letters` has a product Testing, and so has the toolchain, whose module a test means where no target of its package
/// takes the other. What no package holds is the system's, and no finding.
@Test func aModuleOfTheToolchainIsNoPackages() throws {
  try inRepository(filesOfThreePackages(importing: "import NoPackages\nimport Testing\n")) {
    folder in
    let found = try off(folder, package: "app/Package.swift")
    #expect(found == [])
  }
}

@Test func aPackageToAddIsWrittenWithWhereItIsAndItsVersion() {
  let tagged = entry(
    ofPackageAt: .url("https://example.com/a.git"), version: "1.2.3", takenBy: "b")
  #expect(tagged == ".package(url: \"https://example.com/a.git\", from: \"1.2.3\")")
  let ofABranch = entry(
    ofPackageAt: .url("https://example.com/a.git"), version: "unspecified", takenBy: "b")
  #expect(
    ofABranch
      == ".package(url: \"https://example.com/a.git\", …), with the requirement that the manifest of the package b gives it,"
  )
  let inside = way(from: "/r/app", to: "/r/app/a")
  #expect(inside == "a")
  let beside = way(from: "/r/app/y", to: "/r/x/a")
  #expect(beside == "../../x/a")
  let inAFolder = entry(ofPackageAt: .folder(beside), version: "unspecified", takenBy: "b")
  #expect(inAFolder == ".package(path: \"../../x/a\")")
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

/// Else each new state of a server's files would wait for every package it takes, and a clone never built would fetch
/// them all.
@Test func whatWasResolvedIsNotResolvedAgainForTheSamePins() throws {
  try inARepositoryThatFetches([:]) { folder, words in
    let kept = "\(folder)/.git/kept"
    _ = try answer(["swift", "package", "resolve"], in: folder)
    let first = try off(folder, keptIn: kept)
    #expect(first == [])
    // neither the build folder nor the remote has the version now
    try FileManager.default.removeItem(atPath: "\(folder)/.build")
    try FileManager.default.removeItem(atPath: "\(words)/.git")
    try git(["init", "--quiet"], in: words)
    try commit("another", in: words)
    try write(["Sources/Pages/a.swift": "import Foundation\n"], in: folder)
    let again = try off(folder, keptIn: kept)
    #expect(
      again == [
        "target Pages depends on the product Words of the package \((words as NSString).lastPathComponent.lowercased()), "
          + "and none of its files imports Nouns: delete .product(name: \"Words\", package: "
          + "\"\((words as NSString).lastPathComponent.lowercased())\") from its dependencies"
      ])
    // another manifest may take another version
    let another = try manifestText(in: folder)
      .replacingOccurrences(of: "from: \"1.0.0\"", with: "exact: \"1.0.0\"")
    try write(["Package.swift": another], in: folder)
    #expect(throws: Refused.self) { try off(folder, keptIn: kept) }
  }
}

/// Longer than a look takes on a busy machine, and short beside the time that what was resolved is kept.
private let aWhile: TimeInterval = 600

/// The file as one written so long ago that `seconds` are left of its time.
private func setKept(_ file: String, secondsFromItsEnd seconds: TimeInterval) throws {
  try FileManager.default.setAttributes(
    [.modificationDate: Date(timeIntervalSinceNow: seconds - PackagesKept.secondsKept)],
    ofItemAtPath: file)
}

/// Many a library has git ignore its Package.resolved, and SwiftPM adds the package of a trait that is off to one that
/// lacks it: each would be resolved at every look.
@Test(arguments: [[:], ["Package.resolved": "{\"pins\": [], \"version\": 2}\n"]])
func whatSwiftPMAddedNoPinForIsKeptForItsTimeAndNoLonger(_ pins: [String: String]) throws {
  try inARepositoryThatFetches(pins) { folder, words in
    let kept = "\(folder)/.git/kept"
    let first = try off(folder, keptIn: kept)
    #expect(first == [])
    // the remote has the version no more
    try FileManager.default.removeItem(atPath: "\(words)/.git")
    try git(["init", "--quiet"], in: words)
    try commit("another", in: words)
    let file = try #require(
      try FileManager.default.contentsOfDirectory(atPath: kept).sorted().first)
    try setKept("\(kept)/\(file)", secondsFromItsEnd: aWhile)
    let again = try off(folder, keptIn: kept)
    #expect(again == [])

    // a version published since is met then
    try setKept("\(kept)/\(file)", secondsFromItsEnd: -aWhile)
    #expect(throws: Refused.self) { try off(folder, keptIn: kept) }
  }
}

/// Each manifest and each set of pins leaves a file of its own, which nothing else would delete.
@Test func whatWasKeptForItsTimeIsDeletedAsAnotherIsKept() throws {
  try inRepository(filesOfThreePackages(importing: "import Letters\n")) { folder in
    let kept = "\(folder)/.git/kept"
    try write(["old.json": "", "new.json": ""], in: kept)
    try setKept("\(kept)/old.json", secondsFromItsEnd: -aWhile)
    try setKept("\(kept)/new.json", secondsFromItsEnd: aWhile)
    _ = try off(folder, package: "app/Package.swift", keptIn: kept)
    let left = try FileManager.default.contentsOfDirectory(atPath: kept)
    #expect(!left.contains("old.json"), "\(left)")
    #expect(left.contains("new.json"), "\(left)")
  }
}

/// Another build of OneGate, of the same version too, may read a package otherwise or write what it kept another way.
@Test func whatWasKeptIsOfTheProgramThatReadIt() throws {
  try inRepository(filesOfThreePackages(importing: "import Letters\n")) { folder in
    let kept = "\(folder)/.git/kept"
    func filesKept(by program: String) throws -> Set<String> {
      _ = try off(folder, package: "app/Package.swift", keptIn: kept, by: program)
      return Set(try FileManager.default.contentsOfDirectory(atPath: kept))
    }
    let first = try filesKept(by: "aaaaaaaaaaaa")
    #expect(first.count == 1)
    #expect(try filesKept(by: "aaaaaaaaaaaa") == first)
    let both = try filesKept(by: "bbbbbbbbbbbb")
    #expect(both.count == 2, "\(both)")
    #expect(both.isSuperset(of: first))
  }
}

/// Another gate deletes a file that is over its time at any moment, between the look for it and its reading too.
@Test func whatWasKeptAndIsGoneAsItIsReadIsNotThere() throws {
  try inFolder { (folder) throws in
    #expect(try PackagesKept.reading("\(folder)/gone.json") == nil)
    #expect(try PackagesKept.isOver("\(folder)/gone.json"))
  }
}

@Test func whatWasKeptAndCannotBeReadIsRefusedWithTheFileToDelete() throws {
  try inRepository(filesOfThreePackages(importing: "import Letters\n")) { folder in
    let kept = "\(folder)/.git/kept"
    _ = try off(folder, package: "app/Package.swift", keptIn: kept)
    let file = try #require(
      try FileManager.default.contentsOfDirectory(atPath: kept).sorted().first)
    try write([file: "{"], in: kept)
    let refused = #expect(throws: Refused.self) {
      try off(folder, package: "app/Package.swift", keptIn: kept)
    }
    #expect(refused?.description.contains("rm \(kept)/\(file)") == true, "\(refused as Any)")
  }
}

/// The bytes of a manifest are the same whatever it reads: its folder here, a variable of the environment elsewhere.
@Test func whatWasResolvedIsOfWhatTheManifestGivesAndNotOfItsBytes() throws {
  var files = filesOfThreePackages(importing: "import Signals\n")
  let app = try #require(files["app/Package.swift"]).replacingOccurrences(
    of: "path: \"../words\"",
    with:
      "path: Context.packageDirectory.hasSuffix(\"/second\") ? \"../other/words\" : \"../words\"")
  files["app/Package.swift"] = app
  files["second/Package.swift"] = app
  files["second/Sources/Pages/a.swift"] = files["app/Sources/Pages/a.swift"]
  files["other/words/Package.swift"] = files["words/Package.swift"]?
    .replacingOccurrences(of: "../letters", with: "../../letters")
    .replacingOccurrences(of: "name: \"Signals\", targets", with: "name: \"Alone\", targets")
  files["other/words/Sources/Words/a.swift"] = files["words/Sources/Words/a.swift"]
  files["other/words/Sources/Signals/a.swift"] = one
  try inRepository(files) { folder in
    func mend(_ package: String) throws -> String {
      try off(folder, package: "\(package)/Package.swift", keptIn: "\(folder)/.git/kept").joined()
    }
    let first = try mend("app")
    #expect(first.contains("add .product(name: \"Signals\", package: \"words\")"), "\(first)")
    let second = try mend("second")
    #expect(second.contains("add .product(name: \"Alone\", package: \"words\")"), "\(second)")
  }
}

/// SwiftPM makes such a URL a path in the copy it resolves, which is gone when the mend is read.
@Test func aPackageAnotherTakesByAURLOfAFolderIsToldByItsWay() throws {
  var files = filesOfThreePackages(importing: "import Letters\n")
  files["words/Package.swift"] = files["words/Package.swift"]?
    .replacingOccurrences(
      of: ".package(path: \"../letters\")", with: ".package(url: \"../letters\", from: \"1.0.0\")")
  try inRepository(files) { folder in
    let letters = "\(folder)/letters"
    try git(["init", "--quiet"], in: letters)
    try commit("first", in: letters)
    try git(["tag", "1.0.0"], in: letters)
    let found = try off(folder, package: "app/Package.swift")
    #expect(
      found.joined().contains(
        "and .package(url: \"../letters\", from: \"1.0.0\") to the package's"), "\(found)")
  }
}

/// The copy that SwiftPM resolves stands in another folder, from which the way to one named from the root is another. The
/// package judged takes `words` so, and that one `letters`; what was kept is of the same folders.
@Test func aPackageTakenByAnAbsolutePathIsToldByThatPath() throws {
  try inRepository(filesOfThreePackages(importing: "import Letters\n")) { folder in
    // as SwiftPM names it, where the temporary folder has two paths
    let root = try realPath(folder)
    for (package, other) in [("app", "words"), ("words", "letters")] {
      let text = try String(contentsOfFile: "\(folder)/\(package)/Package.swift", encoding: .utf8)
      try write(
        [
          "\(package)/Package.swift": text.replacingOccurrences(
            of: "path: \"../\(other)\"", with: "path: \"\(root)/\(other)\"")
        ], in: folder)
    }
    let kept = "\(folder)/.git/kept"
    for _ in 1...2 {
      let found = try off(folder, package: "app/Package.swift", keptIn: kept)
      #expect(
        found == [
          "target Pages imports Letters (app/Sources/Pages/a.swift:2) and does not depend on it: add "
            + ".product(name: \"Letters\", package: \"letters\") to its dependencies and .package(path: "
            + "\"\(root)/letters\") to the package's"
        ])
      #expect(try FileManager.default.contentsOfDirectory(atPath: kept).count == 1)
    }
  }
}

private func manifestText(in folder: String) throws -> String {
  try String(contentsOfFile: "\(folder)/Package.swift", encoding: .utf8)
}

/// A package in a folder changes with no version, and may come to take another package.
@Test func aPackageInAFolderWhoseManifestChangedIsResolvedAgain() throws {
  let files = filesOfThreePackages(importing: "import Letters\n")
  let takesNone = [
    "words/Package.swift": manifest(
      "words",
      "products: [.library(name: \"Words\", targets: [\"Words\"])], targets: [.target(name: \"Words\")]"
    ),
    "words/Sources/Words/a.swift": one,
  ]
  try inRepository(files.merging(takesNone) { $1 }) { folder in
    let kept = "\(folder)/.git/kept"
    func off() throws -> [String] {
      try OneGateTests.off(folder, package: "app/Package.swift", keptIn: kept)
    }
    let before = try off()
    // no package it is resolved with holds the module
    #expect(before == [])
    #expect(try FileManager.default.contentsOfDirectory(atPath: kept).count == 1)

    try write(files.filter { $0.key.hasPrefix("words/") }, in: folder)
    let told = [
      "target Pages imports Letters (app/Sources/Pages/a.swift:2) and does not depend on it: add "
        + ".product(name: \"Letters\", package: \"letters\") to its dependencies and .package(path: \"../letters\") to "
        + "the package's"
    ]
    let after = try off()
    #expect(after == told)
    // by what was kept, which holds no product of a package in a folder
    let again = try off()
    #expect(again == told)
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
        ["app/Package.swift", "broken/Package.swift", "server/Package.swift"], repository: folder,
        describedBy: PackagesDescribed(atMost: 2))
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

/// A package takes another by a way from its own folder, and the repository holds that one too.
@Test func aPackageTakenByItsFolderIsAskedOfOnce() throws {
  try inRepository(filesOfThreePackages(importing: "import Letters\n")) { folder in
    try inFolder { empty in
      let packages = PackagesDescribed(atMost: 2)
      _ = try dependenciesOffTheImports(
        ofPackage: "app/Package.swift", repository: folder, describedBy: packages, keptIn: empty)
      let known = packages.answers.keys.sorted()
      try #require(known.count == 3, "\(known)")
      packages.ask(of: ["app", "words", "letters"].map { "\(folder)/\($0)" })
      #expect(packages.answers.keys.sorted() == known)
    }
  }
}

@Test func aPackageThatSwiftPMDoesNotReadHidesNothingOfTheOthers() throws {
  try inRepository([
    "broken/Package.swift": "// swift-tools-version: 6.2\nimport NoSuchModule\n",
    "server/Package.swift": manifest(
      "server", "targets: [.target(name: \"A\"), .target(name: \"B\")]"),
    "server/Sources/A/a.swift": "import B\n", "server/Sources/B/b.swift": one,
  ]) { folder in
    let refused = try #require(throws: Refused.self) {
      try refuseWhatIsNotTheStandard(repository: folder)
    }.description
    #expect(refused.components(separatedBy: "Invalid manifest").count == 2, "\(refused)")
    #expect(refused.contains("server/Package.swift: target A lacks"), "\(refused)")
    #expect(refused.contains("server/Package.swift: target A imports B"), "\(refused)")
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
