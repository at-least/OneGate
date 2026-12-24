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

  /// What is to be done, on one line. No gate goes red by it, as a machine may get a newer Swift on any day, and another
  /// repository be built by the older one for long after.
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
  let info = try JSONDecoder().decode(TargetInfo.self, from: Data(about.utf8))
  let host = "\(info.paths.runtimeResourcePath)/host"
  let fault: FaultOfTheCompiler =
    FileManager.default.fileExists(atPath: "\(host)/SwiftSyntaxMacros.swiftmodule")
    ? try inFolder { try faultFound(in: $0, withTheMacrosOf: host) }
    : .wasNotLookedAt(why: "\(host) holds no SwiftSyntaxMacros, which the look builds a macro with")
  print(fault.said(by: info.compilerVersion))
}

private struct TargetInfo: Decodable {
  struct Paths: Decodable { let runtimeResourcePath: String }
  let compilerVersion: String
  let paths: Paths
}

private func faultFound(in folder: String, withTheMacrosOf host: String) throws
  -> FaultOfTheCompiler
{
  #if os(macOS)
    let library = "libKept.dylib"
  #else
    let library = "libKept.so"
  #endif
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
      import SwiftSyntax
      import SwiftSyntaxMacros

      public struct Kept: ExpressionMacro {
        public static func expansion(
          of node: some FreestandingMacroExpansionSyntax, in context: some MacroExpansionContext
        ) -> ExprSyntax { "\\(node.arguments)" }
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
    _ = try answer(
      [
        "swiftc", "-emit-library", "-parse-as-library", "-module-name", "Kept", "-I", host, "-L",
        host, "-lSwiftSyntax", "-lSwiftSyntaxMacros", "-lSwiftSyntaxBuilder", "-Xlinker", "-rpath",
        "-Xlinker", host, "Kept.swift", "-o", library,
      ], in: folder)
    _ = try answer(
      ["swiftc", "-load-plugin-library", "\(folder)/\(library)", "main.swift", "-o", "asked"],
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
