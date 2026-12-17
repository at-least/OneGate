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
    \t\t\trelativePath = "../../app/swift/Timeline Kit";
    \t\t};
    /* End XCLocalSwiftPackageReference section */
    \t\trelativePath = other;
    """
  #expect(
    try packagesFoundFrom("/r/e2e/ios", in: pbxproj)
      == pbxproj.replacingOccurrences(of: "relativePath = ../..;", with: "relativePath = \"/r\";")
      .replacingOccurrences(
        of: "relativePath = \"../../app/swift/Timeline Kit\";",
        with: "relativePath = \"/r/app/swift/Timeline Kit\";"))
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

/// A guarded setting given another setting's value (`$(STRICT)`) is decided by that setting, so a condition on it
/// takes the guarded one off the standard on the platforms it names, which `-showBuildSettings` does not resolve.
@Test func aGuardedSettingThatReadsAConditionedSettingIsRefused() {
  let text = """
    settings:
      base:
        STRICT: YES
        STRICT[sdk=iphonesimulator*]: NO
        SWIFT_TREAT_WARNINGS_AS_ERRORS: $(STRICT)
    """
  #expect(!xcodeSpecOffTheStandard(text).isEmpty)
}

/// YAML quotes a key in single quotes as it does in double ones, and the condition is the same.
@Test func aConditionedSettingInSingleQuotesIsRefused() {
  let text = """
    settings:
      base:
        'SWIFT_TREAT_WARNINGS_AS_ERRORS[sdk=iphonesimulator*]': NO
    """
  #expect(
    xcodeSpecOffTheStandard(text) == [
      "line 3 sets SWIFT_TREAT_WARNINGS_AS_ERRORS under a condition: set it once, unconditioned"
    ])
}

/// A quoted key is the same key to XcodeGen: an include or an xcconfig named so sets the settings elsewhere too.
@Test func anIncludeOrAnXcconfigUnderAQuotedKeyIsRefused() {
  let text = """
    name: App
    "include": [base.yml]
    targets:
      App:
        'configFiles':
          Release: loose.xcconfig
    """
  #expect(
    xcodeSpecOffTheStandard(text) == [
      "line 2 includes another spec: write its settings here",
      "line 5 names an xcconfig: write its settings here",
    ])
}

/// A YAML flow mapping writes the same settings on one line.
@Test func aConditionedSettingInAFlowMappingIsRefused() {
  let text = """
    settings:
      base: {"SWIFT_TREAT_WARNINGS_AS_ERRORS[sdk=iphonesimulator*]": NO}
    """
  #expect(!xcodeSpecOffTheStandard(text).isEmpty)
}

/// A # in quotes (a colour) starts no comment, so what follows it on the line is read.
@Test func aSettingAfterAQuotedHashOnItsLineIsRead() {
  let text = """
    settings:
      base: {ACCENT: "#fff", "SWIFT_TREAT_WARNINGS_AS_ERRORS[sdk=iphonesimulator*]": NO}
    """
  #expect(
    xcodeSpecOffTheStandard(text) == [
      "line 2 sets SWIFT_TREAT_WARNINGS_AS_ERRORS under a condition: set it once, unconditioned"
    ])
}

/// Another setting's value written under the key, as a list or on the next line, is read as on the key's line.
@Test(arguments: [
  "    OTHER_SWIFT_FLAGS:\n      - $(inherited)\n      - $(MY_FLAGS)\n    SWIFT_VERSION: \"6.0\"",
  "    SWIFT_TREAT_WARNINGS_AS_ERRORS:\n      $(STRICT)",
])
func anotherSettingsValueUnderTheKeyIsRefused(settings: String) {
  let said = xcodeSpecOffTheStandard("settings:\n  base:\n\(settings)\n")
  #expect(said.count == 1, "\(said)")
  #expect(said.first?.contains("another setting's value") == true, "\(said)")
}

/// Quotes are read as YAML reads them: an escaped \" in double quotes closes none, and a quote inside a plain value
/// (6.7", My '26) opens none, so a comment after it is a comment and what follows a quoted # is read.
@Test(arguments: [
  (
    "    base: {LABEL: \"\\\" #\", \"SWIFT_TREAT_WARNINGS_AS_ERRORS[sdk=iphonesimulator*]\": NO}", 1
  ),
  ("    base:\n      LABEL: \"say \\\"1\" # ${VAR}", 0),
  ("    base:\n      SCREEN: 6.7\" # see ${DOCS}", 0),
  ("    base:\n      APP: My '26 # see ${DOCS}", 0),
  ("    base:\n      APP: 'it''s' # see ${DOCS}", 0),
])
func quotesAreReadAsYAMLReadsThem(settings: String, refusals: Int) {
  let said = xcodeSpecOffTheStandard("settings:\n\(settings)\n")
  #expect(said.count == refusals, "\(said)")
}

/// Another setting's value under the key in any of YAML's forms: a list at the key's own indent, a block scalar, a
/// plain value that goes on to the next line, a flow list over lines.
@Test(arguments: [
  "    OTHER_SWIFT_FLAGS:\n    - $(inherited)\n    - $(MY_FLAGS)",
  "    SWIFT_TREAT_WARNINGS_AS_ERRORS: >\n      $(STRICT)",
  "    OTHER_SWIFT_FLAGS: $(inherited)\n      $(MY_FLAGS)",
  "    OTHER_SWIFT_FLAGS: [\n      $(inherited),\n      $(MY_FLAGS)\n    ]",
])
func anotherSettingsValueInAnyFormUnderTheKeyIsRefused(settings: String) {
  let said = xcodeSpecOffTheStandard("settings:\n  base:\n\(settings)\n")
  #expect(said.contains { $0.contains("another setting's value") }, "\(said)")
}

/// A list under the key that holds no other setting's value is taken.
@Test func aListOfFlagsUnderTheKeyIsTaken() {
  #expect(
    xcodeSpecOffTheStandard(
      "settings:\n  base:\n    OTHER_SWIFT_FLAGS:\n      - $(inherited)\n      - -DX\n")
      == [])
}

/// xcodebuild takes a conditioned setting on its words (`NAME[sdk=…]=value`) as it takes a plain one.
@Test func aConditionedSettingGivenToXcodebuildIsRefused() {
  #expect(
    xcodebuildRefusal(
      ["xcodebuild", "build", "SWIFT_TREAT_WARNINGS_AS_ERRORS[sdk=iphonesimulator*]=NO"],
      environment: [:]) != nil)
}

/// xcodebuild started by `env` or `xcrun` builds apart from the spec as xcodebuild started alone does; gradleRefusal
/// reads past `env` already.
@Test func xcodebuildStartedByEnvOrXcrunIsGivenNoSettingApartFromTheSpec() {
  #expect(
    xcodebuildRefusal(["env", "XCODE_XCCONFIG_FILE=/x", "xcodebuild", "build"], environment: [:])
      != nil)
  #expect(
    xcodebuildRefusal(
      ["xcrun", "xcodebuild", "build", "SWIFT_TREAT_WARNINGS_AS_ERRORS=NO"], environment: [:])
      != nil
  )
}

/// What `env` sets before a shell that runs its words (`exec "$@"`) is set for the xcodebuild those words start, and
/// so is what the shell's line sets itself.
@Test func xcodeXcconfigFileSetBeforeAShellThatRunsXcodebuildIsRefused() {
  #expect(
    xcodebuildRefusal(
      ["env", "XCODE_XCCONFIG_FILE=/x", "sh", "-c", "exec \"$@\"", "sh", "xcodebuild", "build"],
      environment: [:])?.contains("XCODE_XCCONFIG_FILE") == true)
  #expect(
    xcodebuildRefusal(
      ["sh", "-c", "export XCODE_XCCONFIG_FILE=/x; exec \"$@\"", "sh", "xcodebuild", "build"],
      environment: [:])?.contains("sets XCODE_XCCONFIG_FILE in a shell") == true)
  #expect(
    xcodebuildRefusal(["sh", "-c", "exec \"$@\"", "sh", "xcodebuild", "build"], environment: [:])
      == nil)
}

/// A lone `=` given to `env` names no variable; reading it stops no refusal.
@Test func aLoneEqualsSignGivenToEnvIsReadAsNoVariable() {
  #expect(started(["env", "=", "xcodebuild"]) == [.program("xcodebuild", [], setting: ["": ""])])
  #expect(
    started(["env", "=v", "A=", "xcodebuild"]) == [
      .program("xcodebuild", [], setting: ["": "v", "A": ""])
    ])
  #expect(
    xcodebuildRefusal(["env", "=", "XCODE_XCCONFIG_FILE=/x", "xcodebuild"], environment: [:]) != nil
  )
}

/// A tab separates two flags as a space does, so a flag after `-DDEBUG` and a tab is a flag of its own.
@Test func aFlagAfterATabInOtherSwiftFlagsIsRefused() {
  var settings = Dictionary(
    uniqueKeysWithValues: standardXcodeSettings.map { ($0.key, $0.value) })
  settings["OTHER_SWIFT_FLAGS"] = "-DDEBUG\t-suppress-warnings"
  #expect(
    !xcodeTargetsOffTheStandard([
      ResolvedXcodeTarget(target: "App", configuration: "Debug", settings: settings)
    ]).isEmpty)
}

/// xcodebuild in a shell's line is started by words OneGate does not read; xcrun asked where a tool is starts none.
@Test func xcodebuildInAShellIsStartedByItsOwnWords() {
  #expect(
    xcodebuildRefusal(["sh", "-c", "xcodebuild build | tee log"], environment: [:])?.contains(
      "start it by its own words") == true)
  #expect(xcodebuildRefusal(["xcrun", "--find", "xcodebuild"], environment: [:]) == nil)
  #expect(
    xcodebuildRefusal(["xcrun", "simctl", "list", "devices", "booted"], environment: [:]) == nil)
}

/// SWIFT_SUPPRESS_WARNINGS is off the standard in every spelling but Xcode's default NO.
@Test func aSuppressedWarningInAnySpellingIsRefused() {
  var settings = Dictionary(
    uniqueKeysWithValues: standardXcodeSettings.map { ($0.key, $0.value) })
  settings["SWIFT_SUPPRESS_WARNINGS"] = "NO"
  #expect(
    xcodeTargetsOffTheStandard([
      ResolvedXcodeTarget(target: "App", configuration: "Debug", settings: settings)
    ]).isEmpty)
  settings["SWIFT_SUPPRESS_WARNINGS"] = "yes"
  #expect(
    xcodeTargetsOffTheStandard([
      ResolvedXcodeTarget(target: "App", configuration: "Debug", settings: settings)
    ]) == ["target App (Debug) sets SWIFT_SUPPRESS_WARNINGS: delete it"])
}

/// A guarded setting that inherits (`$(inherited)`) takes no other setting's value, and a flow mapping of other keys
/// passes.
@Test func aSpecsInheritedFlagsAndFlowMappingsOfOtherKeysPass() {
  let text = """
    settings:
      base:
        OTHER_SWIFT_FLAGS: $(inherited) -DDEBUG
    targets:
      App:
        dependencies: [{target: Core}, {package: Kit}]
        settings: {base: {PRODUCT_NAME: $(TARGET_NAME)}}
        info: {properties: {SWIFT_VERSION: "6.0", PRODUCT_NAME: $(TARGET_NAME)}}
    """
  #expect(xcodeSpecOffTheStandard(text) == [])
}

/// A JSON-style flow key (`"KEY":value`, no blank) and a value in brackets are read as YAML reads them.
@Test func aJSONStyleKeyAndABracketedValueAreRead() {
  let text = """
    settings:
      base: {"SWIFT_TREAT_WARNINGS_AS_ERRORS[sdk=iphonesimulator*]":NO}
      configs:
        Debug:
          SWIFT_STRICT_MEMORY_SAFETY: [YES, $(STRICT)]
    """
  #expect(
    xcodeSpecOffTheStandard(text) == [
      "line 2 sets SWIFT_TREAT_WARNINGS_AS_ERRORS under a condition: set it once, unconditioned",
      "line 5 gives SWIFT_STRICT_MEMORY_SAFETY another setting's value ([YES, $(STRICT)]): write the value",
    ])
}

@Test func anXcodeTargetIsForTheLowestSystemsOrNewer() {
  func off(_ platforms: String, _ systems: [String: String]) -> [String] {
    let settings = meeting.merging(["SUPPORTED_PLATFORMS": platforms]) { $1 }
      .merging(systems) { $1 }
    return xcodeTargetsOffTheStandard([
      ResolvedXcodeTarget(target: "App", configuration: "Debug", settings: settings)
    ])
  }
  func fix(_ system: String) -> String {
    "delete it there, and write the version once, at the top of the project.yml, this one or newer:\n"
      + "options:\n  deploymentTarget:\n    \(system)"
  }
  // Xcode gives every target both settings, of which its platform's alone is its own
  let oldMac = ["MACOSX_DEPLOYMENT_TARGET": "14.0", "IPHONEOS_DEPLOYMENT_TARGET": "18.0"]
  #expect(off("iphoneos iphonesimulator", oldMac) == [])
  #expect(
    off("macosx", oldMac) == ["target App (Debug) is for macOS 14.0: \(fix("macOS: \"15.0\""))"])
  let oldPhone = ["MACOSX_DEPLOYMENT_TARGET": "15.0", "IPHONEOS_DEPLOYMENT_TARGET": "17.0"]
  #expect(off("macosx", oldPhone) == [])
  #expect(
    off("iphoneos iphonesimulator", oldPhone) == [
      "target App (Debug) is for iOS 17.0: \(fix("iOS: \"18.0\""))"
    ])
}

/// Read in the spec itself too, so that Linux, which resolves no target, refuses it as macOS does.
@Test func aSpecIsForTheLowestSystemsOrNewer() {
  let spec = """
    options:
      deploymentTarget:
        iOS: "17.0"
        macOS: &mac 14.0
    settings:
      IPHONEOS_DEPLOYMENT_TARGET: 17.5
    targets:
      iOS:
        platform: iOS
        deploymentTarget: "17.0"
      Flow: { platform: iOS, deploymentTarget: { iOS: 16.0 } }
    """
  #expect(
    xcodeSpecOffTheStandard(spec).map { $0.split(separator: ":")[0] } == [
      "line 3 is for iOS 17.0", "line 4 gives macOS no version on its line (&mac 14.0)",
      "line 6 is for iOS 17.5",
      "line 10 gives a target a deploymentTarget of its own, whose system it does not name",
      "line 11 is for iOS 16.0",
    ])
  #expect(
    xcodeSpecOffTheStandard(
      "options:\n  deploymentTarget:\n    iOS: \"18.0\" # the first with Mutex\n    macOS: 26.0\n")
      == [])
}

/// What the spec says a target is for is what is built: no word of xcodebuild's says otherwise.
@Test(arguments: [
  "IPHONEOS_DEPLOYMENT_TARGET=17.0", "MACOSX_DEPLOYMENT_TARGET[sdk=macosx*]=14.0",
])
func aLowestSystemGivenToXcodebuildIsRefused(word: String) {
  #expect(xcodebuildRefusal(["xcodebuild", "build", word], environment: [:]) != nil)
}
