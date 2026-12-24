import Foundation
import OneGate
import OneGateFixtures
import Testing

/// What a look at this machine's Swift said of the fault for which there is the rule closure-beside-a-macro.
private enum FaultOfTheCompiler {
  /// Of the bodies asked, those that ran another closure's code.
  case isThere(wrong: Int, of: Int)
  case isGone(bodies: Int)
  case wasNotLookedAt(why: String)

  /// The start of a line that one-gate.json has the gate say again at its end.
  static let mark = "closure-beside-a-macro "

  init(answers: [String]) {
    let wrong = answers.count { !$0.hasSuffix(" right") }
    self = wrong == 0 ? .isGone(bodies: answers.count) : .isThere(wrong: wrong, of: answers.count)
  }

  /// Whether the Swift that calls itself this is of a branch the fault was seen in. It was mended on 6.5's, a snapshot of
  /// which, 6.5-dev, may be from before the mend or after it.
  static func isKnown(in swift: String) -> Bool {
    guard let version = swift.firstMatch(of: /Swift version (\d+)\.(\d+)/),
      let major = Int(version.output.1), let minor = Int(version.output.2)
    else { return false }
    return major == 6 && (2...4).contains(minor)
  }

  /// No gate goes red by what a Swift answers, as a machine may get a newer one on any day, and another repository be built
  /// by the older one for long after. Only a look that could not be made fails, and only where the fault was seen in that
  /// branch, as there it can be made.
  func lookIsBroken(for swift: String) -> Bool {
    if case .wasNotLookedAt = self { Self.isKnown(in: swift) } else { false }
  }

  /// What is to be done, on one line.
  func said(by swift: String) -> String {
    let stays =
      "Now nothing is to be done: the rule stays, as a repository that OneGate holds may still be built by a Swift that "
      + "has the fault"
    let look =
      "swift test --filter theRuleStaysWhileThisSwiftMistakesAMacrosClosure says of a machine's Swift whether it has it"
    switch self {
    case .isThere(let wrong, let of):
      return Self.mark
        + "is needed for \(swift): \(wrong) of \(of) bodies ran another closure's code"
    case .isGone(let bodies):
      return Self.mark
        + "is not needed for \(swift), in which each of \(bodies) bodies ran its own closures. \(stays). "
        + "Before the rule goes, look at each Swift that builds such a repository, that of each machine that runs a "
        + "gate, of the image of a gate in a container, of GitHub's runner and of the Mac's Xcode: \(look). Once none "
        + "has it, delete the rule: ClosuresOfMacros.swift and MendsOfMacrosClosures.swift of Sources/OneGate, its case "
        + "in SwiftRules.swift, its place in README.md, the tests in files of those names, and the step "
        + "closure-beside-a-macro of one-gate.json"
    case .wasNotLookedAt(let why) where Self.isKnown(in: swift):
      return Self.mark
        + "is taken to be needed for \(swift), as the fault was seen in Swift 6.2.4, 6.3.3 and 6.4.3, but the look that shows "
        + "it could not be made: "
        + "\(why). Mend the look, in Tests/OneGateAcceptance/ClosuresOfMacrosTests.swift, as it is what says of a later "
        + "Swift that the rule is needed no more"
    case .wasNotLookedAt(let why):
      return Self.mark
        + "may be needed for \(swift) or not, which was not looked at: \(why). \(stays). Mend the look, "
        + "in Tests/OneGateAcceptance/ClosuresOfMacrosTests.swift, before the rule goes"
    }
  }
}

/// The compiler's fault, by a macro that says again what it is given and that nobody else can change, in bodies of 0 to
/// 3 variables of one name before it, with the macro first and last: whether two closures meet in a name hangs on both.
@Test func theRuleStaysWhileThisSwiftMistakesAMacrosClosure() throws {
  let about = try answer(["swiftc", "-print-target-info"])
  let swift = try JSONDecoder().decode(TargetInfo.self, from: Data(about.utf8)).compilerVersion
  let fault = try inFolder(faultFound)
  let said = fault.said(by: swift)
  print(said)
  #expect(!fault.lookIsBroken(for: swift), "\(said)")
}

private struct TargetInfo: Decodable { let compilerVersion: String }

/// The macro is a program that answers the compiler's messages itself, each a length of 8 bytes and JSON, as a toolchain
/// need not hold the SwiftSyntax that macros are written with.
private func faultFound(in folder: String) throws -> FaultOfTheCompiler {
  let orders = [
    "macroFirst": "let kept = #kept(ask { $0 == 1 })\n\(others)",
    "macroLast": "\(others)\nlet kept = #kept(ask { $0 == 1 })",
  ]
  let bodies = orders.sorted { $0.key < $1.key }.flatMap { order, statements in
    (0...3).map { count in
      """
      run {
      \(String(repeating: "do { let n = 0; _ = n }\n", count: count))\(statements)
      let own = kept == [1] && a == [2] && b == [3] && c == [4] && d == [5]
      print("\(order) \(count)", own ? "right" : "wrong")
      }
      """
    }
  }
  try write(
    [
      "Kept.swift": """
      import Foundation

      struct Asked: Decodable {
        struct Expansion: Decodable { let syntax: Syntax }
        struct Syntax: Decodable { let source: String }
        let expandFreestandingMacro: Expansion?
      }

      // a pipe may give less than is asked for: fewer than `count` bytes are its end
      func read(_ count: Int) throws -> Data {
        var held = Data()
        while held.count < count,
          let more = try FileHandle.standardInput.read(upToCount: count - held.count), !more.isEmpty
        { held += more }
        return held
      }

      while case let head = try read(8), head.count == 8 {
        let length = head.reversed().reduce(0) { $0 << 8 | Int($1) }
        let asked = try JSONDecoder().decode(Asked.self, from: read(length))
        var said = Data(#"{"getCapabilityResult": {"capability": {"protocolVersion": 1}}}"#.utf8)
        if let source = asked.expandFreestandingMacro?.syntax.source {
          let kept = try JSONEncoder().encode(String(source.dropFirst("#kept(".count).dropLast()))
          said = Data(#"{"expandMacroResult": {"diagnostics": [], "expandedSource": "#.utf8) + kept + Data("}}".utf8)
        }
        let size = withUnsafeBytes(of: UInt64(said.count).littleEndian) { Data($0) }
        try FileHandle.standardOutput.write(contentsOf: size + said)
      }
      """,
      "main.swift": """
      @freestanding(expression)
      macro kept<T>(_ value: T) -> T = #externalMacro(module: "Kept", type: "Kept")
      func run(_ body: () -> Void) { body() }
      func ask(_ isTheOne: (Int) -> Bool) -> [Int] { [1, 2, 3, 4, 5].filter { isTheOne($0) } }
      \(bodies.joined(separator: "\n"))
      """,
    ], in: folder)
  do {
    _ = try answer(["swiftc", "Kept.swift", "-o", "kept"], in: folder)
    _ = try answer(
      ["swiftc", "-load-plugin-executable", "\(folder)/kept#Kept", "main.swift", "-o", "asked"],
      in: folder)
    let answers = try answer(["\(folder)/asked"]).split(whereSeparator: \.isNewline).map(
      String.init)
    guard answers.count == bodies.count else {
      return .wasNotLookedAt(why: "\(answers.count) of \(bodies.count) bodies answered")
    }
    return FaultOfTheCompiler(answers: answers)
  } catch let refused as Refused {
    let why = "\(refused)".split(whereSeparator: \.isNewline).joined(separator: " ")
    return .wasNotLookedAt(why: "its macro or its bodies do not build or run: \(why.prefix(400))")
  }
}

private let others = """
  let a = ask { $0 == 2 }
  let b = ask { $0 == 3 }
  let c = ask { $0 == 4 }
  let d = ask { $0 == 5 }
  """

/// One body that answers rightly is no mend, as the next may not.
@Test func theRuleIsSaidToBeNeededNoMoreOnlyWhereEveryBodyAnswersRightly() {
  let some = FaultOfTheCompiler(answers: ["macroFirst 0 right", "macroFirst 1 wrong"])
  #expect(
    some.said(by: "Swift 6.4")
      == "closure-beside-a-macro is needed for Swift 6.4: 1 of 2 bodies ran another closure's code")
  let all = FaultOfTheCompiler(answers: ["macroFirst 0 right", "macroFirst 1 right"])
  let said = all.said(by: "Swift 6.5")
  #expect(said.hasPrefix("closure-beside-a-macro is not needed for Swift 6.5"))
  #expect(said.contains("Now nothing is to be done: the rule stays"))
  #expect(!said.contains("\n"))
}

/// Else the gate would stay green while nothing looks at the compiler.
@Test func aLookThatCannotBeMadeIsBrokenOnlyForASwiftKnownToHaveTheFault() {
  let look = FaultOfTheCompiler.wasNotLookedAt(why: "its macro does not build")
  for swift in ["Swift version 6.4.3 (swift-6.4.3-RELEASE)", "Apple Swift version 6.2 (swiftlang)"]
  {
    #expect(look.lookIsBroken(for: swift))
    #expect(
      look.said(by: swift).hasPrefix(
        "closure-beside-a-macro is taken to be needed for \(swift), as"))
  }
  for swift in [
    "Swift version 6.5-dev (LLVM 2a9d, Swift 8e1c)", "Swift version 6.10", "Swift version 7.0",
  ] {
    #expect(!look.lookIsBroken(for: swift))
    #expect(
      look.said(by: swift).hasPrefix("closure-beside-a-macro may be needed for \(swift) or not"))
  }
  #expect(!FaultOfTheCompiler.isGone(bodies: 8).lookIsBroken(for: "Swift version 6.4.9"))
}
