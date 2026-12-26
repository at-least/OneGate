import Foundation
import SwiftSyntax

/// What a reason tells its reader, in the words that a mend writes for it.
private let reasonToWrite = "why it is left out here, and which run runs it"

/// What `skip-says-why` finds in a Swift file of tests: a test that is left out, or may be, with no words, which a run
/// then tells with none, so that nobody knows what it did not hold.
func testsLeftOutWithNoWords(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [FoundInSwift] {
  let reader = TestsLeftOut(viewMode: .sourceAccurate)
  reader.walk(tree)
  return reader.found.map { call, what, fix in
    let place = call.calledExpression.as(MemberAccessExprSyntax.self)?.period
      .positionAfterSkippingLeadingTrivia
    return (
      converter.location(for: place ?? call.positionAfterSkippingLeadingTrivia).line,
      "\(what) leaves a test out and gives no reason, so a run that does not hold it cannot say why",
      "write \(fix)"
    )
  }
}

private final class TestsLeftOut: SyntaxVisitor {
  private(set) var found: [(call: FunctionCallExprSyntax, what: String, fix: String)] = []

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    let called = node.calledExpression
    let member = called.as(MemberAccessExprSyntax.self)
    let name = member?.declName.baseName.text ?? called.trimmedDescription
    let type = (member?.base).map(chainOnOneLine)
    let given = Array(node.arguments)
    let first = given.first
    let unlabelled = given.filter { $0.label == nil && !$0.expression.is(ClosureExprSyntax.self) }
    let saysNothing = unlabelled.allSatisfy { isNoWord($0.expression) }
    let words = "\"\(reasonToWrite)\""
    func add(_ fix: String) { found.append((node, "\(shortened(node))", fix)) }
    switch (type, name) {
    case (nil, "enabled"), (nil, "disabled"), ("ConditionTrait", _), ("Testing.ConditionTrait", _):
      guard member != nil, ["enabled", "disabled"].contains(name), saysNothing else { break }
      let dot = "\(type ?? "").\(name)"
      if let first, first.label?.text == "if" {
        add("\(dot)(if: \(first.expression.trimmedDescription), \(words))")
      } else if type != nil || isATraitOfATest(node) {
        // `.disabled()`, and the forms that a closure answers
        let isAnswered =
          node.trailingClosure != nil || given.contains { $0.expression.is(ClosureExprSyntax.self) }
        if name == "disabled" || isAnswered {
          add("\(dot)(\(words))\(isAnswered ? " { … } with the closure that stands there" : "")")
        }
      }
    case ("Test", "cancel"), ("Testing.Test", "cancel"):
      if saysNothing { add("Test.cancel(\(words))") }
    case (nil, "XCTSkip"), ("XCTest", "XCTSkip"):
      if member?.base == nil || type == "XCTest", saysNothing { add("XCTSkip(\(words))") }
    case (nil, "XCTSkipIf"), (nil, "XCTSkipUnless"), ("XCTest", "XCTSkipIf"),
      ("XCTest", "XCTSkipUnless"):
      if let first, unlabelled.dropFirst().allSatisfy({ isNoWord($0.expression) }) {
        add("\(name)(\(first.expression.trimmedDescription), \(words))")
      }
    default: break
    }
    return .visitChildren
  }

  private func shortened(_ call: FunctionCallExprSyntax) -> String {
    let text = call.trimmedDescription
    return text.contains("\n") ? "\(chainOnOneLine(call.calledExpression))(…)" : text
  }

  /// `nil`, `""` and `" "`.
  private func isNoWord(_ reason: ExprSyntax) -> Bool {
    if reason.is(NilLiteralExprSyntax.self) { return true }
    guard let literal = reason.as(StringLiteralExprSyntax.self) else { return false }
    return literal.segments.allSatisfy {
      $0.as(StringSegmentSyntax.self)?.content.text.allSatisfy(\.isWhitespace) == true
    }
  }

  /// Whether the call is one of the arguments of `@Test(…)` or `@Suite(…)`, as another type may have a `disabled()`.
  private func isATraitOfATest(_ call: FunctionCallExprSyntax) -> Bool {
    let attribute = call.parent?.parent?.parent?.as(AttributeSyntax.self)
    let name = (attribute?.attributeName).map(chainOnOneLine)?.split(separator: ".").last
    return name == "Test" || name == "Suite"
  }
}

/// The same of tests in Kotlin and of node's, told by their text, each as a finding on Swift's syntax is.
func testsOfOtherLanguagesLeftOutWithNoWords(
  repository: String, frozen: Set<String>
) throws -> [String] {
  let kotlin = try filesWrittenByHand(endingIn: [".kt"], repository: repository, frozen: frozen)
  let scripts = try scriptsAndStylesheets(repository: repository, frozen: frozen)
    .filter { !$0.hasSuffix(".css") }
  func found(
    in files: [String], _ look: @Sendable (String) -> [FoundInSwift]
  ) throws -> [String] {
    // one that is no text in UTF-8 is refused by the standard of its language
    try withoutActuallyEscaping(look) { look in
      try fromEachText(files, in: repository) { file, text in
        look(text).map {
          "\(file):\($0.line): \($0.what) [\(SwiftRule.skipSaysWhy.rawValue)]\n  fix: \($0.fix)"
        }
      }.compactMap(\.self).flatMap(\.self)
    }
  }
  return try found(in: kotlin, testsInKotlinLeftOutWithNoWords)
    + found(in: scripts, testsOfNodeLeftOutWithNoWords)
}

/// JUnit's `@Ignore` and kotlin.test's, and Jupiter's `@Disabled`, with no words behind the name: each by its import,
/// as Room has an `@Ignore` for a field.
func testsInKotlinLeftOutWithNoWords(in text: String) -> [FoundInSwift] {
  // most files have neither
  guard text.contains("Ignore") || text.contains("Disabled") else { return [] }
  let code = withoutComments(text, of: .kotlin, writingStringsAs: "x")
  let packages = ["Ignore": ["org.junit", "kotlin.test"], "Disabled": ["org.junit.jupiter.api"]]
  let imports = code.matches(of: /(?m)^[ \t]*import[ \t]+([\w.]+(?:\.\*)?)[ \t]*;?[ \t]*\r?$/)
    .map { String($0.output.1) }
  func isATests(_ name: String, from package: String?) -> Bool {
    let its = packages[name] ?? []
    if let package { return its.contains(package) }
    let named = imports.filter { $0.hasSuffix(".\(name)") }
    if !named.isEmpty { return named.contains { its.map { "\($0).\(name)" }.contains(String($0)) } }
    return its.contains { imports.contains("\($0).*") }
  }
  let annotation =
    /@(?:(?<package>[a-z][\w.]*)\.)?(?<name>Ignore|Disabled)\b(?:\([ \t\r\n]*(?:(?:value|reason)[ \t]*=[ \t]*)?(?:"[ \t]*"[ \t\r\n]*)?\)|(?![\w.]|[ \t]*\())/
  return code.matches(of: annotation).compactMap { match in
    let name = String(match.output.name)
    guard isATests(name, from: match.output.package.map(String.init)) else { return nil }
    return (
      line(of: match.range.lowerBound, in: code),
      "@\(name) leaves a test out and gives no reason, so a run that does not hold it cannot say why",
      "write @\(name)(\"\(reasonToWrite)\")"
    )
  }
}

/// In a file that names `node:test`: `skip: true`, or `skip: !hasPostgres`, which can be nothing but true or false, and
/// a `t.skip()` with nothing in its brackets or an empty text. `skip: ''` leaves no test out, as node takes it for no, but
/// `skip: ' '` does.
func testsOfNodeLeftOutWithNoWords(in text: String) -> [FoundInSwift] {
  guard text.contains("node:test"), text.contains("skip") else { return [] }
  let code = withoutComments(text, of: .javaScript, writingStringsAs: "x")
  let asked =
    /(?:^|[^\w.$?])(?<asked>skip:\s*(?<why>true|![\w.$]+(?:\(\))?|'\s+'|"\s+"|`\s+`))\s*(?=[,}])/
  let called = /(?<test>[\w$]+)\.skip\(\s*(?<given>'\s*'|"\s*"|`\s*`)?\s*,?\s*\)/
  let options = code.matches(of: asked).map { match -> FoundInSwift in
    let why = onOneLineWithoutKeys(String(match.output.why))
    let words = "\"\(reasonToWrite)\""
    return (
      line(of: match.output.asked.startIndex, in: code),
      "skip: \(why) leaves a test out and gives no reason, so a run that does not hold it cannot say why",
      "write skip: \(why.hasPrefix("!") ? "\(why) && \(words)" : words)"
    )
  }
  let calls = code.matches(of: called).map { match -> FoundInSwift in
    let test = String(match.output.test)
    let given = match.output.given.map { onOneLineWithoutKeys(String($0)) } ?? ""
    return (
      line(of: match.range.lowerBound, in: code),
      "\(test).skip(\(given)) leaves a test out and gives no reason, so a run that does not hold it cannot say why",
      "write \(test).skip(\"\(reasonToWrite)\")"
    )
  }
  return (options + calls).sorted { $0.line < $1.line }
}
