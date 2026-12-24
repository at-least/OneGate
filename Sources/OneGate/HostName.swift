import Foundation
import SwiftSyntax

/// The machine's own name, as `hostname -s` prints it: the kernel's, cut at its first dot, which asks no network. It throws
/// nothing, so that it stands wherever the name was read: `gethostname` fails only of a name longer than it is given room
/// for, and no system takes one of 257 bytes.
package func shortHostName() -> String {
  var name = [CChar](repeating: 0, count: 257)
  guard unsafe gethostname(&name, name.count - 1) == 0 else {
    fatalError("gethostname gave no name of this machine: errno \(errno)")
  }
  let bytes = name.prefix { $0 != 0 && $0 != 46 }.map { UInt8(bitPattern: $0) }
  return String(decoding: bytes, as: UTF8.self)
}

/// `shortHostName` on one line, for a finding, with `access` before it, as `public `. In a test and in test support, where
/// no stop is to be, it throws. A test builds each by the standard's settings and runs it.
private func shortHostNameWritten(_ access: String, throwing: Bool) -> String {
  "\(access)func shortHostName() \(throwing ? "throws " : "")-> String "
    + "{ var name = [CChar](repeating: 0, count: 257); "
    + "guard unsafe gethostname(&name, name.count - 1) == 0 else { "
    + (throwing
      ? "throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EINVAL)"
      : "fatalError(\"gethostname gave no name of this machine: errno \\(errno)\")")
    + " }; let bytes = name.prefix { $0 != 0 && $0 != 46 }.map { UInt8(bitPattern: $0) }; "
    + "return String(decoding: bytes, as: UTF8.self) }"
}

/// Each place that asks Foundation for the machine's name. `ProcessInfo`'s `hostName` and `Host`'s `name` and `names` are
/// looked up by its addresses on macOS. Linux answers them from the kernel, so a gate that runs there alone never tells.
/// `localizedName` asks no network, and is what a Mac's app shows its user as the computer's name. `isOfTests` where the file is a
/// test's, or of a target that tests alone are built of.
func hostNamesAskedOfFoundation(
  in tree: SourceFileSyntax, isOfTests: Bool, converter: SourceLocationConverter
) -> [FoundInSwift] {
  let reader = HostNames(viewMode: .sourceAccurate)
  reader.walk(tree)
  return reader.found.map { node in
    (
      converter.location(for: node.declName.positionAfterSkippingLeadingTrivia).line,
      "\(onOneLine(node).text) asks the network for the machine's name on macOS, so it waits for that and may give another "
        + "than hostname -s prints, by the network it is in",
      isOfTests ? mendInATest(of: node) : mendInAProgram(of: node)
    )
  }
}

private func mendInAProgram(of node: MemberAccessExprSyntax) -> String {
  let (new, old) = inPlace(of: node, by: "shortHostName()")
  let access = accessOfTheDefault(around: node)
  return
    "write \(new) in place of \(old), with import Foundation and once in the program "
    + shortHostNameWritten(access.map { "\($0) " } ?? "", throwing: false)
    + (access.map { ", which is \($0) as the function is whose parameter has it as its default" }
      ?? "")
}

/// The name is read by a statement of its own, as a `try` may not stand after an operator, nor in each closure.
private func mendInATest(of node: MemberAccessExprSyntax) -> String {
  let function =
    ", with import Foundation and once in the target \(shortHostNameWritten("", throwing: true))"
  guard isInAFunctionThatMayThrow(node) else {
    return
      "take it out of here, where no error can leave, and give this the name as a value from the function that uses it, one "
      + "that throws: let shortName = try shortHostName() there\(function)"
  }
  let (new, old) = inPlace(of: node, by: "shortName")
  let place = PlaceToReadTheName(for: node)
  return
    "write \(new) in place of \(old), and let shortName = try shortHostName() before the statement that holds "
    + "\(place.choice.map { "the whole \($0)" } ?? "it"), outside each closure, in the "
    + (place.isInAGetter ? "getter, which is written get throws { … }" : "function, which throws")
    + (place.isTheOnlyOne ? ", and return before that statement, no longer the only one there" : "")
    + function
}

/// Where a statement that reads the name goes: before the one that holds the node, in its function, outside each closure
/// and each `if` and `switch` that is a value, as a branch of these holds one expression alone.
private struct PlaceToReadTheName {
  /// `if` or `switch`, the outermost that is a value and holds the node.
  private(set) var choice: String?
  /// Whether the one before which it goes was the only one of a function or a getter that gives a value, whose value it is
  /// without a `return` for as long as it is that.
  private(set) var isTheOnlyOne = false
  private(set) var isInAGetter = false

  init(for node: some SyntaxProtocol) {
    var above = node.parent
    var isFound = false
    while let here = above {
      if here.is(AccessorDeclSyntax.self) || here.is(AccessorBlockSyntax.self) {
        isInAGetter = true
        return
      }
      if here.is(DeclSyntax.self), !here.is(VariableDeclSyntax.self),
        !here.is(IfConfigDeclSyntax.self)
      {
        return
      }
      above = here.parent
      guard !isFound, let item = here.as(CodeBlockItemSyntax.self) else { continue }
      let (holder, isAlone) = Self.holder(of: item)
      if holder?.is(ClosureExprSyntax.self) == true {
        // it goes outside, so what was found within one is no more
        (choice, above) = (nil, holder)
      } else if isAlone, let whole = holder.flatMap(Self.choiceThatIsAValue) {
        choice = whole.is(IfExprSyntax.self) ? "if" : "switch"
        above = whole
      } else {
        isFound = true
        isTheOnlyOne =
          isAlone && Self.isAnExpression(item) && holder.map(Self.givesAValue) == true
      }
    }
  }

  /// What the statement stands in, an `#if` being none, and whether nothing else stands there.
  private static func holder(of item: CodeBlockItemSyntax) -> (Syntax?, isAlone: Bool) {
    let list = item.parent?.as(CodeBlockItemListSyntax.self)
    let isAlone = list?.count == 1
    guard let clause = list?.parent?.as(IfConfigClauseSyntax.self),
      let around = clause.parent?.parent?.parent?.as(CodeBlockItemSyntax.self)
    else { return (list?.parent, isAlone) }
    let (holder, isAroundAlone) = holder(of: around)
    return (holder, isAlone && isAroundAlone)
  }

  private static func isAnExpression(_ item: CodeBlockItemSyntax) -> Bool {
    item.item.is(ExprSyntax.self)
      || item.item.as(ExpressionStmtSyntax.self).map { !returns(Syntax($0)) } == true
  }

  /// Whether an `if` or a `switch` returns in a branch, and so is no value itself.
  private static func returns(_ choice: Syntax) -> Bool {
    choice.tokens(viewMode: .sourceAccurate).contains { $0.tokenKind == .keyword(.return) }
  }

  /// The outermost `if` or `switch` of whose branches `body` is one, where that is a value: part of an expression, or the
  /// only statement of what gives one.
  private static func choiceThatIsAValue(_ body: Syntax) -> Syntax? {
    var whole = body.is(SwitchCaseSyntax.self) ? body.parent?.parent : body.parent
    while let outer = whole?.parent?.as(IfExprSyntax.self) { whole = Syntax(outer) }
    guard let whole, whole.is(IfExprSyntax.self) || whole.is(SwitchExprSyntax.self),
      !returns(whole)
    else { return nil }
    guard
      let item = whole.parent?.as(ExpressionStmtSyntax.self)?.parent?.as(CodeBlockItemSyntax.self)
    else { return whole }
    let (holder, isAlone) = holder(of: item)
    guard isAlone, let holder else { return nil }
    return givesAValue(holder) || holder.is(ClosureExprSyntax.self)
      || choiceThatIsAValue(holder) != nil ? whole : nil
  }

  /// Whether `holder` is the body of a function or a getter that gives a value.
  private static func givesAValue(_ holder: Syntax) -> Bool {
    if holder.is(AccessorBlockSyntax.self) { return true }
    if let accessor = holder.parent?.as(AccessorDeclSyntax.self) {
      return accessor.accessorSpecifier.tokenKind == .keyword(.get)
    }
    let given = holder.parent?.as(FunctionDeclSyntax.self)?.signature.returnClause?.type
    return given.map { !["Void", "Swift.Void", "()", "Never"].contains($0.trimmedDescription) }
      ?? false
  }
}

/// Whether an error may leave by the function around the node, once it is read outside the closures there.
private func isInAFunctionThatMayThrow(_ node: some SyntaxProtocol) -> Bool {
  var here = Syntax(node)
  var above = here.parent
  while let holder = above {
    if holder.is(DeclSyntax.self), !holder.is(VariableDeclSyntax.self),
      !holder.is(IfConfigDeclSyntax.self)
    {
      break
    }
    if holder.is(AccessorBlockSyntax.self) || holder.is(MemberBlockSyntax.self) { break }
    if holder.is(ClosureExprSyntax.self) { here = holder }
    above = holder.parent
  }
  return anErrorMayLeave(here)
}

/// The access of the function or the case that the node is a parameter's default of, where that is one that another module
/// or package calls: what a default names has to be as open.
private func accessOfTheDefault(around node: some SyntaxProtocol) -> String? {
  func access(_ declaration: Syntax?) -> String? {
    let modifiers = declaration?.asProtocol((any WithModifiersSyntax).self)?.modifiers
    return modifiers?.lazy.map(\.name.text).first {
      ["open", "public", "package", "internal", "fileprivate", "private"].contains($0)
    }
  }
  var above = node.parent
  var isADefault = false
  while let here = above, !here.is(CodeBlockItemSyntax.self), !here.is(MemberBlockSyntax.self) {
    if here.is(FunctionParameterSyntax.self) || here.is(EnumCaseParameterSyntax.self) {
      isADefault = true
    } else if isADefault, here.is(DeclSyntax.self) {
      // a case is as open as its enum, and a member that says nothing as its extension
      let holder = here.parent?.parent?.parent?.parent
      let said =
        access(here)
        ?? (here.is(EnumCaseDeclSyntax.self) || holder?.is(ExtensionDeclSyntax.self) == true
          ? access(holder) : nil)
      return ["open": "public", "public": "public", "package": "package"][said ?? ""]
    }
    above = here.parent
  }
  return nil
}

/// What to write, and in place of what, `name` being the one that stands for the machine's. `Host`'s own is an Optional and
/// that is not: what unwraps one goes with it, a `!` or a `?? "…"`, and anything else is given an Optional still.
private func inPlace(of node: MemberAccessExprSyntax, by name: String) -> (new: String, old: String)
{
  func told(_ new: String, for old: some SyntaxProtocol) -> (new: String, old: String) {
    let old = onOneLine(old)
    return (new, old.isCut ? "it" : old.text)
  }
  let read = node.declName.baseName.text
  if read == "names" { return told("[\(name)]", for: node) }
  guard read != "hostName", let above = node.parent else { return told(name, for: node) }
  if above.is(ForceUnwrapExprSyntax.self) { return told(name, for: above) }
  if let row = above.as(ExprListSyntax.self), row.first?.id == node.id, let whole = row.parent,
    row.count == 3, row.last?.is(StringLiteralExprSyntax.self) == true,
    row.dropFirst().first?.as(BinaryOperatorExprSyntax.self)?.operator.text == "??"
  {
    return told(name, for: whole)
  }
  return told("Optional(\(name))", for: node)
}

private final class HostNames: SyntaxVisitor {
  private(set) var found: [MemberAccessExprSyntax] = []

  override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
    // the name first, as the text of what stands before it is built anew for each member access of a file
    let name = node.declName.baseName.text
    guard ["hostName", "name", "names"].contains(name),
      let base = node.base?.trimmedDescription.filter({ !$0.isWhitespace })
    else { return .visitChildren }
    let asked =
      name == "hostName"
      ? base.contains(/^(?:Foundation\.)?ProcessInfo(?:\.processInfo|\(\))$/)
      : base.contains(/^(?:Foundation\.)?Host\.current\(\)$/)
    if asked { found.append(node) }
    return .visitChildren
  }
}
