import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private let meeting = Dictionary(
  uniqueKeysWithValues: standardXcodeSettings.map { ($0.key, $0.value) })

/// Every target, in every configuration, resolves to the standard settings, and nothing in OTHER_SWIFT_FLAGS takes
/// them back; Xcode's own flags of a test bundle are left.
@Test func anXcodeTargetIsHeldToTheStandardSettingsInEveryConfiguration() {
  var loose = meeting
  loose["SWIFT_TREAT_WARNINGS_AS_ERRORS"] = "NO"
  loose["SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY"] = nil
  loose["SWIFT_VERSION"] = "5.0"
  var silenced = meeting
  silenced["SWIFT_SUPPRESS_WARNINGS"] = "YES"
  silenced["OTHER_SWIFT_FLAGS"] =
    " -plugin-path /Applications/Xcode.app/plugins/testing -suppress-warnings -Xfrontend -x -swift-version=5 -D DEBUG -DFAST $(inherited) "
    + "@flags.txt \"-Werror\""
  silenced["SWIFT_EXEC"] = "/tmp/swiftc"
  var tested = meeting
  tested["SWIFT_VERSION"] = "6"
  tested["OTHER_SWIFT_FLAGS"] = " -module-alias Testing=_Testing_Unavailable -plugin-path /x"
  #expect(
    xcodeTargetsOffTheStandard([
      ResolvedXcodeTarget(target: "App", configuration: "Debug", settings: meeting),
      ResolvedXcodeTarget(target: "AppTests", configuration: "Debug", settings: tested),
      ResolvedXcodeTarget(target: "App", configuration: "Release", settings: loose),
      ResolvedXcodeTarget(target: "AppUITests", configuration: "Release", settings: silenced),
    ]) == [
      "target App (Release) resolves SWIFT_VERSION to 5.0, not 6.0",
      "target App (Release) resolves SWIFT_TREAT_WARNINGS_AS_ERRORS to NO, not YES",
      "target App (Release) resolves SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY to nothing, not YES",
      "target AppUITests (Release) sets SWIFT_SUPPRESS_WARNINGS: delete it",
      "target AppUITests (Release) gives OTHER_SWIFT_FLAGS -suppress-warnings -Xfrontend -x -swift-version=5 "
        + "@flags.txt \"-Werror\": delete them, as it holds compilation conditions (-D NAME) alone",
      "target AppUITests (Release) compiles Swift by SWIFT_EXEC /tmp/swiftc: delete it",
    ])
}

/// The settings a refusal gives to paste, as a project.yml writes them.
@Test func theXcodeSettingsAreWrittenAsAProjectYmlWritesThem() {
  #expect(
    standardXcodeSettingsWritten == """
      settings:
        base:
          SWIFT_VERSION: "6.0"
          SWIFT_TREAT_WARNINGS_AS_ERRORS: YES
          SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY: YES
          SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY: YES
          SWIFT_UPCOMING_FEATURE_INTERNAL_IMPORTS_BY_DEFAULT: YES
          SWIFT_STRICT_MEMORY_SAFETY: YES
      """)
}

/// An Xcode project or workspace held by git is refused on every system, naming the bundle; SwiftPM's own workspace
/// in its hidden folder is no project of the repository's.
@Test func anXcodeProjectHeldButAsAProjectYmlIsRefused() throws {
  _ = try inRepository([
    "ios/App.xcodeproj/project.pbxproj": "{}\n",
    "ios/App.xcodeproj/project.xcworkspace/contents.xcworkspacedata": "x\n",
    "App.xcworkspace/contents.xcworkspacedata": "x\n",
    "testdata/T.xcodeproj/project.pbxproj": "{}\n",
    "docs/sample-project.pbxproj": "{}\n",
    ".swiftpm/xcode/package.xcworkspace/contents.xcworkspacedata": "x\n",
  ]) { folder in
    #expect {
      try refuseWhatIsNotTheStandard(repository: folder)
    } throws: {
      "\($0)".hasPrefix(
        "ios/App.xcodeproj App.xcworkspace: an Xcode project is written as XcodeGen's project.yml alone"
      )
    }
  }
}

/// xcodegen writes a local package's path as the spec gives it, so the project generated elsewhere finds it from the
/// spec's folder.
@Test func aLocalPackageIsFoundFromTheSpecsFolder() throws {
  let pbxproj = """
    /* Begin XCLocalSwiftPackageReference section */
    \t\tA /* XCLocalSwiftPackageReference "../.." */ = {
    \t\t\tisa = XCLocalSwiftPackageReference;
    \t\t\trelativePath = ../..;
    \t\t};
    \t\tB /* x */ = {
    \t\t\trelativePath = "../../muse/swift/Muse Timeline";
    \t\t};
    /* End XCLocalSwiftPackageReference section */
    \t\trelativePath = other;
    """
  #expect(
    try packagesFoundFrom("/r/e2e/ios", in: pbxproj)
      == pbxproj.replacingOccurrences(of: "relativePath = ../..;", with: "relativePath = \"/r\";")
      .replacingOccurrences(
        of: "relativePath = \"../../muse/swift/Muse Timeline\";",
        with: "relativePath = \"/r/muse/swift/Muse Timeline\";"))
}

/// A spec gives the settings itself: no other file, command, environment, build rule or condition decides them.
@Test func aSpecThatSetsTheSettingsAnywhereButInItselfIsRefused() {
  let text = """
    name: App
    include: [base.yml]
    options:
      preGenCommand: ./make.sh # a comment's ${HOME} and configFiles: are no code
    settings:
      base:
        SWIFT_TREAT_WARNINGS_AS_ERRORS[sdk=iphonesimulator*]: NO
        "OTHER_SWIFT_FLAGS[arch=arm64]": -suppress-warnings
        SWIFT_ACTIVE_COMPILATION_CONDITIONS[config=Debug]: DEBUG
    targets:
      App:
        configFiles:
          Release: loose.xcconfig
        buildRules:
          - filePattern: "*.swift"
        settings:
          base:
            SWIFT_VERSION: ${SWIFT}
    """
  #expect(
    xcodeSpecOffTheStandard(text) == [
      "line 2 includes another spec: write its settings here",
      "line 4 runs a command as the project is generated: delete it",
      "line 7 sets SWIFT_TREAT_WARNINGS_AS_ERRORS under a condition: set it once, unconditioned",
      "line 8 sets OTHER_SWIFT_FLAGS under a condition: set it once, unconditioned",
      "line 12 names an xcconfig: write its settings here",
      "line 14 gives a build rule: delete it",
      "line 18 reads the environment (${…}): write the value",
    ])
}

/// OneGate reads a spec by its name, so one named otherwise would go unread.
@Test func anXcodeSpecNamedOtherwiseIsRefused() throws {
  _ = try inRepository([
    "ios/App.yml": "name: App\ntargets:\n  App:\n    type: application\n",
    ".github/workflows/ci.yml": "name: ci\non: push\njobs: {}\n",
    "testdata/project.yaml": "name: T\ntargets: {}\n",
    "testdata/project.yml": "name: T\ninclude: [x.yml]\ntargets: {}\n",
  ]) { folder in
    #expect {
      try refuseWhatIsNotTheStandard(repository: folder)
    } throws: {
      "\($0)"
        == "ios/App.yml: an Xcode project's spec is named project.yml, the one name OneGate reads: rename it"
    }
  }
}

/// A local package's path is found from the spec's folder given from where the run is, as gate test gives ".", and
/// a path given whole stays.
@Test func aLocalPackageIsFoundFromASpecFolderGivenFromHere() throws {
  let pbxproj = """
    /* Begin XCLocalSwiftPackageReference section */
    \t\t\trelativePath = ..;
    \t\t\trelativePath = /abs/Lib;
    /* End XCLocalSwiftPackageReference section */
    """
  let here = FileManager.default.currentDirectoryPath
  #expect(
    try packagesFoundFrom("./app", in: pbxproj)
      == pbxproj.replacingOccurrences(of: "relativePath = ..;", with: "relativePath = \"\(here)\";")
      .replacingOccurrences(of: "relativePath = /abs/Lib;", with: "relativePath = \"/abs/Lib\";"))
}

/// An xcodebuild given a setting or an xcconfig would build apart from the spec the standard read.
@Test func xcodebuildIsGivenNoSettingApartFromTheSpec() {
  for words in [
    ["xcodebuild", "test", "-scheme", "App", "SWIFT_TREAT_WARNINGS_AS_ERRORS=NO"],
    ["/usr/bin/xcodebuild", "build", "OTHER_SWIFT_FLAGS=-suppress-warnings"],
    ["xcodebuild", "build", "-xcconfig", "loose.xcconfig"],
  ] {
    #expect(
      xcodebuildRefusal(words, environment: [:])?.contains("apart from the project.yml") == true,
      "\(words)")
    #expect(throws: Refused.self) { try attempt(words) }
  }
  #expect(
    xcodebuildRefusal(["xcodebuild", "build"], environment: ["XCODE_XCCONFIG_FILE": "/x"]) != nil)
  #expect(
    xcodebuildRefusal(["xcodebuild", "build", "CODE_SIGNING_ALLOWED=NO"], environment: [:]) == nil)
  #expect(xcodebuildRefusal(["echo", "SWIFT_EXEC=x"], environment: [:]) == nil)
}
