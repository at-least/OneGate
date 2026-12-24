import SwiftSyntax

/// Each `assert` and `assertionFailure`, with `Swift.` before it or not, that a release build leaves out: the state it
/// tells of goes on there, and nobody is told. One in the clause of an `#if DEBUG` says itself that it is of a debug build
/// alone, and one in a file that declares a function of its name may be that function.
func assertsOfADebugBuild(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [FoundInSwift] {
  let reader = Asserts(converter: converter)
  reader.walk(tree)
  return reader.found.filter { !reader.declared.contains($0.function) }.map(\.place)
}

private final class Asserts: SyntaxVisitor {
  private(set) var found: [(function: String, place: FoundInSwift)] = []
  /// The names of the file's own functions.
  private(set) var declared: Set<String> = []
  private let converter: SourceLocationConverter

  init(converter: SourceLocationConverter) {
    self.converter = converter
    super.init(viewMode: .sourceAccurate)
  }

  override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
    declared.insert(node.name.text)
    return .visitChildren
  }

  override func visit(_ node: IfConfigClauseSyntax) -> SyntaxVisitorContinueKind {
    let all = node.condition?.trimmedDescription.split(separator: "&&").map {
      $0.trimmingPrefix(while: \.isWhitespace)
    }
    let isOfADebugBuild = all?.contains { $0.wholeMatch(of: /DEBUG\s*/) != nil } ?? false
    return isOfADebugBuild ? .skipChildren : .visitChildren
  }

  override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
    // the standard library's gives its condition and its message no label
    guard let stop = Stop(node, among: ["assert", "assertionFailure"]),
      node.arguments.allSatisfy({ ["file", "line", nil].contains($0.label?.text) })
    else { return .visitChildren }
    found.append(
      (
        stop.function,
        (
          converter.location(for: node.positionAfterSkippingLeadingTrivia).line,
          "a release build leaves \(stop.function) out, so what it tells of goes on there and nobody is told",
          mend(of: stop)
        )
      ))
    return .visitChildren
  }

  /// The two ways out, each as code: which one it is hangs on what the program can still do.
  private func mend(of stop: Stop) -> String {
    let message = stop.message?.trimmedDescription ?? "\"…\""
    let told = "FileHandle.standardError.write(Data((\(message) + \"\\n\").utf8))"
    var ends = stop.written(calling: "fatalError")
    var goesOn = stop.held.map { "if !(\($0)) { \(told) }" } ?? told
    let isCut = ends.contains("\n") || goesOn.contains("\n")
    if isCut {
      ends = stop.held == nil ? "fatalError(…)" : "guard … else { fatalError(…) }"
      goesOn =
        (stop.held == nil ? "" : "if !(…) { ")
        + "FileHandle.standardError.write(Data((… + \"\\n\").utf8))"
        + (stop.held == nil ? "" : " }")
    }
    return
      "where the program cannot go on, write \(ends)"
      + (stop.stopsWhatFollows
        ? ", and delete the statements after it, which never run and which the compiler then warns of"
        : "")
      + "; where it can, write \(goesOn), with import Foundation, or tell the program's own log the same"
      + (stop.held == nil
        ? ", and leave the statements after it"
        : ", and return or throw there where what follows needs what was asserted")
      + (isCut ? "; each … is what stands there now, in its order" : "")
      + (stop.saysWhy
        ? ""
        : "; \(isCut ? "for the message, which is not given, write" : "in place of … write") what was found broken")
  }
}
