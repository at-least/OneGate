import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// A `one-gate.json` whose steps test these schemes of app/Kite.xcodeproj.
private func steps(_ schemes: [String]) -> String {
  let steps = schemes.enumerated().map { number, scheme in
    """
    {"step": "s\(number)", "always-runs": true, "xcodebuild-test": {
      "project": "app/Kite.xcodeproj", "scheme": "\(scheme)", "destination": "platform=macOS", "derived-data": "dd"}}
    """
  }
  return
    #"{"systems": ["macOS"], "parts": [{"part": "p", "steps": [\#(steps.joined(separator: ", "))]}]}"#
}

/// What the rule finds where these schemes are tested, each finding without its fix, and by itself its fix.
private func found(
  in files: [String: String], testing schemes: [String] = ["Kite"], frozen: Set<String> = []
) throws -> (places: [String], fixes: [String]) {
  try inRepository(files.merging(["one-gate.json": steps(schemes)]) { $1 }) { folder in
    let found = try whatTheSchemeRulesFind(
      [.testsRunTogether], repository: folder, frozen: frozen
    ).map { $0.split(separator: "\n  fix: ").map(String.init) }
    return (found.map { $0[0] }, found.map { $0[1] })
  }
}

private let targets = """
  targets:
    Kite: {type: framework, platform: macOS}
    KiteTests: {type: bundle.unit-test, platform: macOS}
    MoreTests: {type: bundle.unit-test, platform: macOS}
    KiteUITests: {type: bundle.ui-testing, platform: macOS}

  """

/// A project.yml whose scheme Kite has these lines as its test targets, the first of them its line 11.
private func spec(_ testTargets: String) -> [String: String] {
  [
    "app/project.yml": "name: Kite\n\(targets)schemes:\n  Kite:\n    test:\n      targets:\n"
      + testTargets
  ]
}

private let saysNothing =
  "the scheme Kite says nothing of parallelizable for its test target KiteTests, so xcodegen writes NO and Xcode runs these "
  + "tests one after another, by which a fault that shows only as they run side by side is never met [tests-run-together]"

private let noReason =
  "the scheme Kite has the tests of KiteTests run one after another and gives no reason, by which a fault that shows only as "
  + "they run side by side is never met [tests-run-together]"

/// xcodegen writes NO for each of these, and nobody said so.
@Test(arguments: [
  ("        - KiteTests\n", 11), ("        - name: KiteTests\n", 11),
  ("        - target: {local: KiteTests}\n", 11),
  ("        - {local: KiteTests, skipped: false}\n", 11),
  ("        - KiteUITests\n        - KiteTests # the unit tests\n", 12),
])
func aTestTargetThatSaysNothingOfHowItsTestsRunIsFound(lines: String, line: Int) throws {
  #expect(try found(in: spec(lines)).places == ["app/project.yml:\(line): \(saysNothing)"])
}

/// xcodegen takes a boolean of YAML 1.1 alone, and any other word for none.
@Test(arguments: [
  ("\"true\"", "the text \"true\""), ("'false'", "the text \"false\""), ("1", "1"),
  ("y", "the text \"y\""), ("", "nothing"),
])
func aWordThatXcodegenReadsAsNoneIsFoundAsThat(word: String, said: String) throws {
  let places = try found(
    in: spec("        - name: KiteTests\n          parallelizable: \(word)\n")
  ).places
  #expect(places.count == 1)
  #expect(
    places.first?.hasPrefix(
      "app/project.yml:12: the scheme Kite gives parallelizable of KiteTests as \(said), which xcodegen reads as no word of "
        + "it, so xcodegen writes NO") == true, "\(places)")
}

@Test(arguments: [
  "        - {name: KiteTests, parallelizable: false} # they share a Keychain service\n",
  "        - name: KiteTests\n          parallelizable: no # they share a Keychain service\n",
  "        - name: KiteTests\n          # they share a Keychain service\n          parallelizable: Off\n",
  "        # they share a Keychain service\n        - name: KiteTests\n          parallelizable: FALSE\n",
  "        - {name: KiteTests, parallelizable: false, location: \"a #b\"} # one server\n",
  "        - {name: KiteTests, parallelizable: true}\n",
  "        - {name: KiteTests, parallelizable: yes}\n",
  "        - KiteUITests\n        - {name: KiteUITests, parallelizable: false}\n",
  "        - {name: KiteTests, skipped: true}\n",
])
func aTestTargetThatSaysHowItsTestsRunAndWhyPasses(lines: String) throws {
  #expect(try found(in: spec(lines)).places == [])
}

@Test(arguments: [
  ("        - {name: KiteTests, parallelizable: false}\n", 11),
  ("        - {name: KiteTests, parallelizable: false, location: \"a #b\"}\n", 11),
  ("        - name: KiteTests\n          parallelizable: off #\n", 12),
  ("        # - MoreTests\n\n        - {name: KiteTests, parallelizable: no}\n", 13),
])
func testsKeptInARowWithNoReasonAreFound(lines: String, line: Int) throws {
  #expect(try found(in: spec(lines)).places == ["app/project.yml:\(line): \(noReason)"])
}

/// A line ends in YAML at a CRLF too, which is one Character to Swift, and at others by which a mark counts it.
@Test(arguments: ["\r\n", "\r", "\u{85}", "\u{2028}"])
func aLineOfTheSpecIsCountedAsItsMarksCountIt(end: String) throws {
  func places(_ lines: String) throws -> [String] {
    let files = spec(lines).mapValues {
      end == "\u{85}" || end == "\u{2028}"
        ? "# one\(end)# two\n\($0)" : $0.replacing("\n", with: end)
    }
    return try found(in: files).places
  }
  let kept = "        - name: KiteTests\n          parallelizable: false"
  #expect(try places("\(kept) # they share a server\n") == [])
  #expect(try places("\(kept)\n").count == 1)
}

/// The words of the fix, put where it says, leave nothing to find, in each way an entry is written.
@Test func theEntryThatTheFixGivesIsFoundNoMore() throws {
  let reason = "        # they share a server.\n"
  let ofAName = try found(in: spec("        - KiteTests\n")).fixes
  #expect(
    ofAName.first?.contains(
      "write { name: KiteTests, parallelizable: false } in place of KiteTests, and the reason on a line of its own above the "
        + "entry: # they share <what>.") == true, "\(ofAName)")
  let written = "\(reason)        - { name: KiteTests, parallelizable: false }\n"
  #expect(try found(in: spec(written)).places == [])
  let ofAnEntry = try found(in: spec("        - {name: KiteTests}\n")).fixes
  #expect(
    ofAnEntry.first?.contains(
      "write parallelizable: false in its entry, and the reason on a line of its own above the entry: # they share <what>."
    ) == true, "\(ofAnEntry)")
  let within = "\(reason)        - {name: KiteTests, parallelizable: false}\n"
  #expect(try found(in: spec(within)).places == [])
}

/// xcodegen takes a target's type in full too, as Xcode names it.
@Test func aTargetOfUITestsIsKnownByItsTypeInFull() throws {
  let files = spec("        - KiteUITests\n").mapValues {
    $0.replacing("bundle.ui-testing", with: "com.apple.product-type.bundle.ui-testing")
  }
  #expect(try found(in: files).places == [])
}

/// A scheme no step tests is not the gate's, nor is a file that `frozen` holds.
@Test func theSchemesThatStepsTestAreLookedAtAlone() throws {
  let files = spec("        - KiteTests\n")
  #expect(try found(in: files, testing: ["Other"]).places == [])
  #expect(try found(in: files, testing: ["Kite", "Kite"]).places.count == 1)
  #expect(try found(in: files, frozen: ["app/project.yml"]).places == [])
  let elsewhere = ["other/project.yml": files["app/project.yml"] ?? ""]
  #expect(try found(in: elsewhere).places == [])
  let none = try inRepository(files) {
    try whatTheSchemeRulesFind([.testsRunTogether], repository: $0, frozen: [])
  }
  #expect(none == [])
}

/// A target's own scheme has its test targets under another key, and a name for each of its variants and platforms.
@Test func aTargetsOwnSchemeIsReadByTheNamesXcodegenGivesIt() throws {
  func places(_ target: String, testing scheme: String) throws -> [String] {
    try found(
      in: [
        "app/project.yml":
          "name: Kite\ntargets:\n  KiteTests: {type: bundle.unit-test, platform: macOS}\n  Kite:\n\(target)"
      ], testing: [scheme]
    ).places.map { $0.split(separator: " ").prefix(4).joined(separator: " ") }
  }
  let own = "    platform: macOS\n    scheme:\n      testTargets:\n        - KiteTests\n"
  #expect(try places(own, testing: "Kite") == ["app/project.yml:8: the scheme Kite"])
  let variants = own + "      configVariants: [Beta]\n"
  #expect(try places(variants, testing: "Kite") == [])
  #expect(try places(variants, testing: "Kite Beta").count == 1)
  let both = own.replacing("macOS", with: "[macOS, iOS]")
  #expect(try places(both, testing: "Kite") == [])
  #expect(try places(both, testing: "Kite_iOS").count == 1)
  #expect(try places(both + "    platformSuffix: X\n", testing: "KiteX").count == 1)
}

/// xcodegen lays a template beneath what names it, and joins their lists; the type of a target may be a template's too.
@Test func whatATemplateGivesATargetOrASchemeIsRead() throws {
  let files = [
    "app/project.yml": """
    name: Kite
    targetTemplates:
      Tested:
        templates: [Deep]
      Deep:
        scheme:
          testTargets: [KiteTests]
      UI:
        type: bundle.ui-testing
    schemeTemplates:
      T:
        test: {targets: [{name: MoreTests}]}
    targets:
      Kite:
        templates: [Tested]
        platform: macOS
        scheme:
          testTargets: [KiteUITests]
      KiteTests: {type: bundle.unit-test, platform: macOS}
      MoreTests: {type: bundle.unit-test, platform: macOS}
      KiteUITests: {templates: [UI], platform: macOS}
    schemes:
      Templated:
        templates: [T]
        test: {targets: [KiteUITests]}
      Replaced:
        templates: [T]
        test: {"targets:REPLACE": [KiteUITests]}
    """
  ]
  let places = try found(in: files, testing: ["Kite", "Templated", "Replaced"]).places
  #expect(places.count == 2, "\(places)")
  #expect(places.first?.hasPrefix("app/project.yml:7: the scheme Kite says nothing") == true)
  #expect(
    places.last?.hasPrefix(
      "app/project.yml:12: the scheme Templated says nothing of parallelizable for its test target MoreTests"
    )
      == true, "\(places)")
}

/// The JSON of a plan as Xcode writes one, `more` standing in the entry of KiteTests.
private func plan(_ more: String = "") -> String {
  """
  {
    "configurations" : [ { "id" : "5F0C1A52-7C4E-4E0B-9C5D-6B1B7D1E2A30", "name" : "All", "options" : { } } ],
    "defaultOptions" : { },
    "testTargets" : [
      {
        \(more)
        "target" : { "containerPath" : "container:Kite.xcodeproj", "identifier" : "A1", "name" : "KiteTests" }
      },
      { "parallelizable" : false, "target" : { "containerPath" : "container:Kite.xcodeproj", "name" : "KiteUITests" } }
    ],
    "version" : 1
  }

  """
}

/// By a plan that leaves the word out the tests run together, whatever the scheme's own targets say, as Xcode reads the
/// plan alone. Its JSON holds no comment, so the reason stands where it is named.
@Test func aTestPlanIsReadInPlaceOfTheSchemesTargets() throws {
  func places(_ plans: String, _ text: String) throws -> (places: [String], fixes: [String]) {
    let written = spec("        - KiteTests\n").mapValues { $0 + "      testPlans:\n\(plans)" }
    return try found(in: written.merging(["app/plans/Kite.xctestplan": text]) { $1 })
  }
  let named = "        - path: plans/Kite.xctestplan\n"
  #expect(try places(named, plan()).places == [])
  #expect(try places(named, plan("\"parallelizable\" : true,")).places == [])
  let inARow = plan("\"parallelizable\" : false,")
  let refused = try places(named, inARow)
  #expect(
    refused.places == [
      "app/plans/Kite.xctestplan:6: the test plan has the tests of KiteTests run one after another and gives no reason, by "
        + "which a fault that shows only as they run side by side is never met [tests-run-together]"
    ])
  #expect(
    refused.fixes.first?.contains(
      "write the reason, with the target's name, in a comment beside the plan's path in app/project.yml, as the plan's JSON "
        + "holds none: # KiteTests shares <what> ") == true, "\(refused.fixes)")
  let withItsReason = "        - path: plans/Kite.xctestplan # KiteTests share a Keychain service\n"
  #expect(try places(withItsReason, inARow).places == [])
  // a reason of another target is none for this one, and the name alone is none
  for words in ["MoreTests share a Keychain service", "KiteTests"] {
    let ofAnother = "        - path: plans/Kite.xctestplan # \(words)\n"
    #expect(try places(ofAnother, inARow).places.count == 1)
  }
  #expect(try places(named, plan("\"enabled\" : false, \"parallelizable\" : false,")).places == [])
  // the one a run takes is the default, and else the first
  let other = "        - path: Other.xctestplan\n"
  #expect(
    try places(other + named, inARow).places == [
      "app/project.yml:13: the scheme Kite names the test plan Other.xctestplan, and git lists no app/Other.xctestplan, so "
        + "whether its tests run together is not known [tests-run-together]"
    ])
  #expect(try places(other + named + "          defaultPlan: true\n", inARow).places.count == 1)
}

/// Xcode and xcodegen take a path from the project's folder on, whatever `.` and `..` stand in it.
@Test(arguments: [
  ("../plans/Kite.xctestplan", "plans/Kite.xctestplan"),
  ("./Kite.xctestplan", "app/Kite.xctestplan"),
  ("plans/.././Kite.xctestplan", "app/Kite.xctestplan"),
])
func aTestPlanIsFoundByAPathOfDots(path: String, file: String) throws {
  let files = spec("        - KiteTests\n").mapValues {
    $0 + "      testPlans:\n        - path: \(path)\n"
  }
  let places = try found(
    in: files.merging([file: plan("\"parallelizable\" : false,")]) { $1 }
  ).places
  #expect(places.count == 1)
  #expect(
    places.first?.hasPrefix("\(file):6: the test plan has the tests of KiteTests run") == true,
    "\(places)")
}

/// A rule that says nothing of a plan it did not read would be taken for one that found nothing there.
@Test func aTestPlanThatIsNotFoundIsSaid() throws {
  func found(_ path: String, _ more: [String: String] = [:], frozen: Set<String> = []) throws -> (
    places: [String], fixes: [String]
  ) {
    let files = spec("        - KiteTests\n").mapValues {
      $0 + "      testPlans:\n        - path: \(path)\n"
    }
    return try OneGateTests.found(in: files.merging(more) { $1 }, frozen: frozen)
  }
  let missing = try found("../Kite.xctestplan")
  #expect(
    missing.places == [
      "app/project.yml:13: the scheme Kite names the test plan ../Kite.xctestplan, and git lists no Kite.xctestplan, so "
        + "whether its tests run together is not known [tests-run-together]"
    ])
  #expect(
    missing.fixes == [
      "write the plan's path from the folder app on, or, where git ignores the plan, have git hold it"
    ])
  let outside = try found("../../Kite.xctestplan").places
  #expect(outside.count == 1)
  #expect(
    outside.first?.contains("../../Kite.xctestplan, which is outside the repository, so ") == true,
    "\(outside)")
  // one that is there and left out of the standard is none that is not found
  let frozen = "app/Kite.xctestplan"
  #expect(
    try found("Kite.xctestplan", [frozen: plan("\"parallelizable\" : false,")], frozen: [frozen])
      .places == [])
}

/// A name within a longer one is another target's.
@Test func aReasonIsOfTheTargetItNamesInFullAlone() throws {
  func places(_ comment: String) throws -> [String] {
    let files = spec("        - KiteTests\n").mapValues {
      $0 + "      testPlans:\n        - path: Kite.xctestplan # \(comment)\n"
    }
    return try found(
      in: files.merging(["app/Kite.xctestplan": plan("\"parallelizable\" : false,")]) { $1 }
    ).places
  }
  for comment in [
    "KiteTestsExtra share a server", "MyKiteTests share a server", "KiteTests2 share a server",
    "KiteTests_iOS share a server", "KiteTests-iOS share a server", "My-KiteTests share a server",
  ] { #expect(try places(comment).count == 1, "\(comment)") }
  for comment in [
    "KiteTests: one server", "one server for (KiteTests).", "KiteTests - one server",
    "KiteTestsExtra and KiteTests share a server",
  ] { #expect(try places(comment) == [], "\(comment)") }
}

/// An .xcscheme as Xcode writes one, `comment` standing above its unit tests.
private func written(_ said: String, comment: String = "", plan: String = "") -> String {
  func testable(_ name: String, _ said: String) -> String {
    """
             <TestableReference
                skipped = "NO"\(said)>
                <BuildableReference
                   BuildableIdentifier = "primary"
                   BlueprintName = "\(name)"
                   ReferencedContainer = "container:Kite.xcodeproj">
                </BuildableReference>
             </TestableReference>

    """
  }
  return """
    <?xml version="1.0" encoding="UTF-8"?>
    <Scheme version = "1.7">
       <!-- the scheme of the kite -->
       <TestAction buildConfiguration = "Debug">
          \(plan)
          <Testables>
    \(testable("KiteUITests", "\n            parallelizable = \"NO\""))\(comment)
    \(testable("KiteTests", said))
          </Testables>
       </TestAction>
    </Scheme>

    """
}

/// Left out there it has the tests run together, and NO stands in each scheme that xcodegen writes, so it is no reason.
@Test func aSchemeThatGitHoldsIsReadToo() throws {
  let file = "app/Kite.xcodeproj/xcshareddata/xcschemes/Kite.xcscheme"
  func places(_ text: String, _ more: [String: String] = [:]) throws -> [String] {
    let types = ["app/project.yml": "name: Kite\n\(targets)"]
    return try found(in: types.merging([file: text]) { $1 }.merging(more) { $1 }).places
  }
  #expect(try places(written("")) == [])
  #expect(try places(written("\n parallelizable = \"YES\"")) == [])
  #expect(
    try places(written("\n parallelizable = \"NO\""))
      == ["\(file):17: \(noReason)"])
  let why = "         <!-- they share a Keychain service -->"
  #expect(try places(written("\n parallelizable = \"NO\"", comment: why)) == [])
  let byAPlan = written(
    "\n parallelizable = \"NO\"",
    plan:
      #"<TestPlans><TestPlanReference reference = "container:Kite.xctestplan" default = "YES"></TestPlanReference></TestPlans>"#
  )
  #expect(try places(byAPlan, ["app/Kite.xctestplan": plan()]) == [])
  let inARow = plan("\"parallelizable\" : false,")
  #expect(try places(byAPlan, ["app/Kite.xctestplan": inARow]).count == 1)
  let explained = byAPlan.replacing(
    "<TestPlanReference ", with: "<!-- KiteTests share a Keychain service --><TestPlanReference ")
  #expect(try places(explained, ["app/Kite.xctestplan": inARow]) == [])
  // a comment is of the plan it stands above, and of none after one that closes itself
  let ofTheOther = byAPlan.replacing(
    "<TestPlans>",
    with: "<TestPlans><!-- KiteTests share a Keychain service --><TestPlanReference reference = "
      + "\"container:Other.xctestplan\" />")
  #expect(try places(ofTheOther, ["app/Kite.xctestplan": inARow]).count == 1)
  let ofItself = explained.replacing("></TestPlanReference>", with: " />")
  #expect(try places(ofItself, ["app/Kite.xctestplan": inARow]) == [])
  let skipped = written("\n parallelizable = \"NO\"").replacing(
    "skipped = \"NO\"", with: "skipped = \"YES\"")
  #expect(try places(skipped) == [])
}

/// xcodegen writes over the .xcscheme of a scheme the project.yml has, so that file is the one to mend, and a comment in
/// the other would not last.
@Test func aSchemeOfTheSpecIsNotReadInTheFileThatXcodegenWrites() throws {
  let ofXcodegen = [
    "app/Kite.xcodeproj/xcshareddata/xcschemes/Kite.xcscheme":
      written("\n parallelizable = \"NO\"")
  ]
  let explained = spec("        - {name: KiteTests, parallelizable: false} # one server\n")
  #expect(try found(in: explained.merging(ofXcodegen) { $1 }).places == [])
  let leftOut = spec("        - KiteTests\n").merging(ofXcodegen) { $1 }
  #expect(try found(in: leftOut).places == ["app/project.yml:11: \(saysNothing)"])
}

/// Both ways out are given as the text to write, with why the third is none and what the first runs may meet.
@Test func theFixGivesThePlanToWriteAndTheReasonsPlace() throws {
  let fix = try #require(
    try found(
      in: spec("        - KiteTests\n        - KiteUITests\n        - project: Wing/WingTests\n")
    )
    .fixes.first)
  for words in [
    "testPlans: [{ path: Kite.xctestplan, defaultPlan: true }]",
    #""testTargets": [{ "target": { "containerPath": "container:Kite.xcodeproj", "name": "KiteTests" } }, { "target": { "#
      + #""containerPath": "container:Kite.xcodeproj", "name": "KiteUITests" } }]"#,
    #""version": 1 }, which the step's "reads" name too."#,
    "A test target of a package or of another project goes into it by that one's containerPath",
    "Its first runs may fail for tests that lean on their order: each of those is a fault that was there, to be mended, and no "
      + "reason to put the tests back in a row.",
    "{ name: KiteTests, parallelizable: false } in place of KiteTests, and the reason on a line of its own above the entry: # "
      + "they share <what>.",
    "Not parallelizable: true: xcodegen can write YES or NO alone, and YES runs the tests in worker processes",
  ] { #expect(fix.contains(words), "\(words) is not in: \(fix)") }
}

/// So the version that refuses the rule changes its `stage` alone in the code, and what README.md says of it.
@Test func theRuleOnSchemesIsToldByStandardComingAloneWhileItIsComing() throws {
  let isComing = SchemeRule.testsRunTogether.stage == .coming
  let files = spec("        - KiteTests\n").merging(["one-gate.json": steps(["Kite"])]) { $1 }
  try inRepository(files) { folder in
    if isComing {
      try refuseWhatTheSchemeRulesFind(repository: folder, frozen: [])
    } else {
      #expect {
        try refuseWhatTheSchemeRulesFind(repository: folder, frozen: [])
      } throws: {
        "\($0)".contains(saysNothing)
      }
    }
    let refused = #expect(throws: Refused.self) {
      try placesLeft(
        by: OwnRules(schemes: [.testsRunTogether]), afterTheStandard: nil, repository: folder,
        systems: [.macOS], frozen: [], describedBy: PackagesDescribed())
    }
    #expect(refused?.description.contains("app/project.yml:11: \(saysNothing)") == true)
    #expect(
      refused?.description.hasSuffix(
        "1 place is left that a later version refuses by a rule that is coming (tests-run-together), as said above: one-gate "
          + "test does not refuse it yet") == true, "\(refused?.description ?? "")")
  }
}

#if os(macOS)
  /// xcodegen itself writes each spelling as OneGate reads it: NO for one it reads as none too.
  @Test func xcodegenWritesEachSpellingOfParallelizableAsOneGateReadsIt() throws {
    let spellings: [(word: String?, writes: String, isFound: Bool)] = [
      (nil, "NO", true), ("", "NO", true), ("~", "NO", true), ("\"true\"", "NO", true),
      ("1", "NO", true), ("y", "NO", true), ("n", "NO", true),
      ("true", "YES", false), ("True", "YES", false), ("yes", "YES", false), ("on", "YES", false),
      ("false # why", "NO", false), ("No # why", "NO", false), ("OFF # why", "NO", false),
    ]
    let schemes = spellings.enumerated().map { row, spelling in
      "  S\(row):\n    build: {targets: {T: [test]}}\n    test:\n      targets:\n        - name: T\n"
        + (spelling.word.map { "          parallelizable: \($0)\n" } ?? "")
    }
    let files = [
      "app/T/a.swift": "let x = 1\n",
      "app/project.yml":
        "name: Kite\ntargets:\n  T: {type: bundle.unit-test, platform: macOS, sources: [T]}\nschemes:\n"
        + schemes.joined(),
    ]
    try inRepository(files) { folder in
      _ = try answer(["xcodegen", "generate", "--quiet"], in: "\(folder)/app")
      for (row, spelling) in spellings.enumerated() {
        let written = try String(
          contentsOfFile: "\(folder)/app/Kite.xcodeproj/xcshareddata/xcschemes/S\(row).xcscheme",
          encoding: .utf8)
        #expect(
          written.contains("parallelizable = \"\(spelling.writes)\""), "\(spelling.word ?? "none")")
      }
    }
    for (row, spelling) in spellings.enumerated() {
      let places = try found(in: files, testing: ["S\(row)"]).places
      #expect(places.count == (spelling.isFound ? 1 : 0), "\(spelling.word ?? "none"): \(places)")
    }
  }
#endif
