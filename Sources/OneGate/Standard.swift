import Foundation

/// swift-format's configuration of every repository, the /style skill's: no layout option, so swift-format's defaults,
/// and every rule on but the two that ask a doc comment for a human reader's shape. Written whole, as a `rules` object
/// that names some rules turns the rest off. A test holds it to every rule the installed swift-format has.
let swiftFormatConfiguration = """
  {
    "rules": {
      "AllPublicDeclarationsHaveDocumentation": false,
      "AlwaysUseLiteralForEmptyCollectionInit": true,
      "AlwaysUseLowerCamelCase": true,
      "AmbiguousTrailingClosureOverload": true,
      "AvoidRetroactiveConformances": true,
      "BeginDocumentationCommentWithOneLineSummary": false,
      "DoNotUseSemicolons": true,
      "DontRepeatTypeInStaticProperties": true,
      "FileScopedDeclarationPrivacy": true,
      "FullyIndirectEnum": true,
      "GroupNumericLiterals": true,
      "IdentifiersMustBeASCII": true,
      "NeverForceUnwrap": true,
      "NeverUseForceTry": true,
      "NeverUseImplicitlyUnwrappedOptionals": true,
      "NoAccessLevelOnExtensionDeclaration": true,
      "NoAssignmentInExpressions": true,
      "NoBlockComments": true,
      "NoCasesWithOnlyFallthrough": true,
      "NoEmptyLinesOpeningClosingBraces": true,
      "NoEmptyTrailingClosureParentheses": true,
      "NoLabelsInCasePatterns": true,
      "NoLeadingUnderscores": true,
      "NoParensAroundConditions": true,
      "NoPlaygroundLiterals": true,
      "NoVoidReturnOnFunctionSignature": true,
      "OmitExplicitReturns": true,
      "OneCasePerLine": true,
      "OneVariableDeclarationPerLine": true,
      "OnlyOneTrailingClosureArgument": true,
      "OrderedImports": true,
      "ReplaceForEachWithForLoop": true,
      "ReturnVoidInsteadOfEmptyTuple": true,
      "TypeNamesShouldBeCapitalized": true,
      "UseEarlyExits": true,
      "UseExplicitNilCheckInConditions": true,
      "UseLetInEveryBoundCaseVariable": true,
      "UseShorthandTypeNames": true,
      "UseSingleLinePropertyGetter": true,
      "UseSynthesizedInitializer": true,
      "UseTripleSlashForDocumentationComments": true,
      "UseWhereClausesInForLoops": true,
      "ValidateDocumentationComments": true
    },
    "version": 1
  }
  """

/// What every Swift target of every package is built with, as `swift package dump-package` writes each setting: every
/// check the compiler has that no target needs to be without.
let standardSwiftSettings = [
  #"{"treatAllWarnings":{"_0":"error"}}"#, #"{"enableUpcomingFeature":{"_0":"ExistentialAny"}}"#,
  #"{"enableUpcomingFeature":{"_0":"MemberImportVisibility"}}"#,
  #"{"enableUpcomingFeature":{"_0":"InternalImportsByDefault"}}"#, #"{"strictMemorySafety":{}}"#,
]

/// How a manifest writes each setting the standard names or takes, for a refusal in the manifest's own words.
private let manifestSpelling = [
  #"{"treatAllWarnings":{"_0":"error"}}"#: ".treatAllWarnings(as: .error)",
  #"{"enableUpcomingFeature":{"_0":"ExistentialAny"}}"#:
    #".enableUpcomingFeature("ExistentialAny")"#,
  #"{"enableUpcomingFeature":{"_0":"MemberImportVisibility"}}"#:
    #".enableUpcomingFeature("MemberImportVisibility")"#,
  #"{"enableUpcomingFeature":{"_0":"InternalImportsByDefault"}}"#:
    #".enableUpcomingFeature("InternalImportsByDefault")"#,
  #"{"strictMemorySafety":{}}"#: ".strictMemorySafety()",
  #"{"unsafeFlags":{"_0":["-O"]}}"#: #".unsafeFlags(["-O"])"#,
]

private func spelled(_ settings: [String]) -> String {
  settings.map { manifestSpelling[$0] ?? $0 }.joined(separator: ", ")
}

/// What a manifest writes for them, for the refusal's fix.
let standardSwiftSettingsWritten = """
  let strict: [SwiftSetting] = [
    .treatAllWarnings(as: .error), .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .strictMemorySafety(),
  ]
  """

/// The settings a target may add to the standard: each adds to what the compiler does and takes no check away. `-O`
/// builds a target optimized in every configuration, for code whose depth fits the stack only optimized.
let settingsBeyondTheStandard = [#"{"unsafeFlags":{"_0":["-O"]}}"#]

/// A configuration a repository would keep beside OneGate's, which is the one.
private let configurationsOfTheStandard = [".swift-format", ".swiftformat", ".swiftlint.yml"]

/// The files a repository's writers write in a language, every one git lists whose name ends in a suffix given, but
/// those no one writes by hand: one whose first line says so (`// Code generated … DO NOT EDIT.`, or `// DO NOT EDIT.` alone), one in a
/// hidden folder (a worktree, a tool's state) and one in a `testdata` folder (data a test reads as it is).
func filesWrittenByHand(endingIn suffixes: [String], repository: String) throws -> [String] {
  try suffixes.flatMap { try files(under: ["."], endingIn: $0, repository: repository) }
    .filter { path in
      let folders = path.split(separator: "/").dropLast()
      return !folders.contains { $0.hasPrefix(".") || $0 == "testdata" }
        && !isGenerated("\(repository)/\(path)")
    }
    .sorted()
}

private func isGenerated(_ file: String) -> Bool {
  guard let handle = FileHandle(forReadingAtPath: file) else { return false }
  defer { try? handle.close() }
  let start = String(decoding: (try? handle.read(upToCount: 512)) ?? Data(), as: UTF8.self)
  let first = start.prefix { $0 != "\n" }
  // the Go convention's `// Code generated … DO NOT EDIT.`, and protoc-gen-swift's line alone; a comment that only
  // speaks of not editing (`// DO NOT EDIT. the order below …`) is a writer's, and checked
  return first == "// DO NOT EDIT."
    || (first.hasPrefix("// Code generated ") && first.hasSuffix(" DO NOT EDIT."))
}

/// Refuses what is not the standard every gate holds a repository to, in `gate test`: a configuration of its own, Swift
/// or Kotlin whose layout swift-format or ktfmt would change, and a Swift target built without the standard settings.
package func refuseWhatIsNotTheStandard(repository: String) throws {
  let own = try configurationsOfTheStandard.flatMap { name in
    try files(under: ["."], endingIn: "/\(name)", repository: repository)
      + (FileManager.default.fileExists(atPath: "\(repository)/\(name)") ? [name] : [])
  }
  if !own.isEmpty {
    throw Refused(
      "\(Set(own).sorted().joined(separator: " ")): OneGate holds the one configuration of every repository, and "
        + "gate test and gate format use it: delete these")
  }
  let swift = try filesWrittenByHand(endingIn: [".swift"], repository: repository)
  let ignoring = try swift.flatMap { file in
    try String(contentsOfFile: "\(repository)/\(file)", encoding: .utf8)
      .split(separator: "\n", omittingEmptySubsequences: false).enumerated()
      .filter {
        // the directive swift-format obeys, a line comment of its own
        $0.element.trimmingCharacters(in: .whitespaces).hasPrefix("// swift-format-ignore")
      }.map { "\(file):\($0.offset + 1)" }
  }
  if !ignoring.isEmpty {
    throw Refused(
      "\(ignoring.joined(separator: "\n"))\nthe standard takes no exception written in a file: delete each "
        + "swift-format-ignore and mend what swift-format then reports")
  }
  try withConfiguration { configuration in
    if !swift.isEmpty {
      let (end, output) = try attempt(
        ["swift", "format", "lint", "--strict", "--parallel", "--configuration", configuration]
          + swift,
        in: repository)
      guard end == .exited(0), output.isEmpty else {
        throw Refused(
          "\(output)\nthe files above are not as swift-format's standard has them: gate format rewrites the layout, "
            + "and a finding it leaves, its rule in brackets, is mended by hand as the rule asks")
      }
    }
  }
  let kotlin = try kotlinWrittenByHand(repository: repository)
  if !kotlin.isEmpty {
    let words = try ktfmtWords(kotlin, options: ["--dry-run", "--set-exit-if-changed"])
    if let changed = try ktfmtChanged(attempt(words, in: repository), files: kotlin) {
      throw Refused("\(changed)\nktfmt would change the files above: gate format rewrites them")
    }
  }
  let off = try filesWrittenByHand(endingIn: ["Package.swift"], repository: repository)
    .filter { ($0 as NSString).lastPathComponent == "Package.swift" }
    .flatMap { manifest in
      try swiftTargetsOffTheStandard(
        package: "\(repository)/\((manifest as NSString).deletingLastPathComponent)"
      )
      .map { "\(manifest): \($0)" }
    }
  if !off.isEmpty {
    throw Refused(
      "\(off.joined(separator: "\n"))\nevery Swift target is built with the standard settings alone, "
        + "unconditioned, in Swift 6, written once:\n\(standardSwiftSettingsWritten)")
  }
}

/// `gate format`: the Swift and the Kotlin written by hand laid out by swift-format and ktfmt, as the standard has them.
package func rewriteToTheStandard(repository: String) throws {
  try withConfiguration { configuration in
    let swift = try filesWrittenByHand(endingIn: [".swift"], repository: repository)
    if !swift.isEmpty {
      try passing(
        ["swift", "format", "format", "--in-place", "--parallel", "--configuration", configuration]
          + swift,
        in: repository, fix: "mend what swift-format says above")
    }
  }
  let kotlin = try kotlinWrittenByHand(repository: repository)
  if !kotlin.isEmpty {
    let words = try ktfmtWords(kotlin, options: ["--set-exit-if-changed"])
    try rewriteUntilUnchanged(by: "ktfmt") {
      try ktfmtChanged(attempt(words, in: repository), files: kotlin)
    }
  }
}

/// Kotlin is laid out on Linux alone, where Java and Android's builds run; on macOS it is none.
private func kotlinWrittenByHand(repository: String) throws -> [String] {
  #if os(Linux)
    try filesWrittenByHand(endingIn: [".kt", ".kts"], repository: repository)
  #else
    []
  #endif
}

private func withConfiguration(_ work: (String) throws -> Void) throws {
  try inFolder { folder in
    let configuration = "\(folder)/.swift-format"
    try Data(swiftFormatConfiguration.utf8).write(to: URL(fileURLWithPath: configuration))
    try work(configuration)
  }
}

/// The jars a gate fetches, kept in the home folder, as a cleaner of the temporary folder deletes old files.
private var jarFolder: String { "\(NSHomeDirectory())/.cache/onegate/jars" }

private func ktfmtWords(_ files: [String], options: [String]) throws -> [String] {
  ["java", "-jar", try Jar.ktfmt.fetched(into: jarFolder), "--kotlinlang-style"] + options + files
}

/// Each Swift target of the package in `package` built with other settings than the standard's, as why: one missing,
/// one under a condition, or one beyond them and not in `settingsBeyondTheStandard`. A target of C alone (no Swift file
/// in its folder) takes no Swift setting, nor does a plugin, which SwiftPM gives none.
func swiftTargetsOffTheStandard(package: String) throws -> [String] {
  let dump = try answer(["swift", "package", "dump-package"], in: package)
  guard let described = try JSONSerialization.jsonObject(with: Data(dump.utf8)) as? [String: Any],
    let targets = described["targets"] as? [[String: Any]]
  else {
    throw Refused(
      "swift package dump-package in \(package) printed no targets: \(dump.prefix(200))")
  }
  var off: [String] = []
  if let modes = described["swiftLanguageVersions"] as? [String], modes != ["6"] {
    off.append(
      "the package sets swiftLanguageModes [\(modes.joined(separator: ", "))]: delete it, as a tools 6 package "
        + "builds in Swift 6")
  }
  return try off
    + targets.compactMap { target -> String? in
      let name = target["name"] as? String ?? "?"
      let type = target["type"] as? String ?? ""
      guard ["regular", "executable", "test", "macro"].contains(type) else { return nil }
      guard
        try holdsSwift(target: name, of: type, path: target["path"] as? String, package: package)
      else {
        return nil
      }
      let given = (target["settings"] as? [[String: Any]] ?? []).filter {
        $0["tool"] as? String == "swift"
      }
      let written = try given.map { setting in
        String(
          decoding: try JSONSerialization.data(
            withJSONObject: setting["kind"] ?? [:], options: [.sortedKeys, .withoutEscapingSlashes]),
          as: UTF8.self)
      }
      var why: [String] = []
      let missing = standardSwiftSettings.filter { !written.contains($0) }
      if !missing.isEmpty {
        why.append("lacks \(spelled(missing)): give it swiftSettings: strict")
      }
      let beyond = written.filter {
        !standardSwiftSettings.contains($0) && !settingsBeyondTheStandard.contains($0)
      }
      if !beyond.isEmpty {
        why.append(
          "adds \(spelled(beyond)): delete it, as \(spelled(settingsBeyondTheStandard)) alone may be added"
        )
      }
      if given.contains(where: { $0["condition"] != nil }) {
        why.append("gives a setting under .when(…): drop the condition")
      }
      return why.isEmpty ? nil : "target \(name) \(why.joined(separator: "; "))"
    }
}

/// Whether the target's folder holds Swift: its `path`, else the first of the folders SwiftPM looks in that exists. A
/// target in no folder is refused, as reading it as one of C would let it pass unchecked.
private func holdsSwift(target name: String, of type: String, path: String?, package: String) throws
  -> Bool
{
  let roots =
    type == "test"
    ? ["Tests", "Sources", "Source", "src", "srcs"] : ["Sources", "Source", "src", "srcs"]
  let candidates = path.map { [$0] } ?? roots.map { "\($0)/\(name)" }
  guard let folder = candidates.map({ "\(package)/\($0)" }).first(where: isFolder) else {
    throw Refused(
      "target \(name) of \(package)/Package.swift is in none of \(candidates.joined(separator: ", ")): give it the "
        + "path its files are in")
  }
  let walk = FileManager.default.enumerator(atPath: folder)
  while let file = walk?.nextObject() as? String {
    if file.hasSuffix(".swift") { return true }
  }
  return false
}

private func isFolder(_ path: String) -> Bool {
  var folder: ObjCBool = false
  return unsafe FileManager.default.fileExists(atPath: path, isDirectory: &folder)
    && folder.boolValue
}

/// This version, which the standard's record names, as a later one may hold the files to more. A test holds the
/// README's pin to it.
let oneGateVersion = "0.12.1"
