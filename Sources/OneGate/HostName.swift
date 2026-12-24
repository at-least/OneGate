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

/// `shortHostName` on one line, for a finding. A test builds it by the standard's settings and runs it.
private let shortHostNameWritten =
  "func shortHostName() -> String { var name = [CChar](repeating: 0, count: 257); "
  + "guard unsafe gethostname(&name, name.count - 1) == 0 else "
  + "{ fatalError(\"gethostname gave no name of this machine: errno \\(errno)\") }; "
  + "let bytes = name.prefix { $0 != 0 && $0 != 46 }.map { UInt8(bitPattern: $0) }; "
  + "return String(decoding: bytes, as: UTF8.self) }"

/// Each place that asks Foundation for the machine's name. `ProcessInfo`'s `hostName` and `Host`'s `name` and `names` are
/// looked up by its addresses on macOS, and `localizedName` is the name its user gave it in the settings there. Linux
/// answers the first three from the kernel, so a gate that runs there alone never tells.
func hostNamesAskedOfFoundation(
  in tree: SourceFileSyntax, converter: SourceLocationConverter
) -> [FoundInSwift] {
  let reader = HostNames(viewMode: .sourceAccurate)
  reader.walk(tree)
  return reader.found.map { node in
    let name = node.declName.baseName.text
    let mend = mend(of: node)
    let isTheUsers = name == "localizedName"
    return (
      converter.location(for: node.declName.positionAfterSkippingLeadingTrivia).line,
      "\(onOneLine(node).text) "
        + (isTheUsers
          ? "is on macOS the name that its user gave the machine, and nil on Linux: it is not what hostname -s prints"
          : "asks the network for the machine's name on macOS, so it waits for that and may give another than hostname -s "
            + "prints, by the network it is in"),
      "write \(mend.new) in place of \(mend.old), with import Foundation and once in the program "
        + shortHostNameWritten
    )
  }
}

/// What to write, and in place of what. `name` and `localizedName` give an Optional and the function does not, so what
/// unwraps one goes with it, a `?? …`, a `!` or a `?`, and an `if let` is given one, as it takes nothing else.
private func mend(of node: MemberAccessExprSyntax) -> (new: String, old: String) {
  let name = node.declName.baseName.text
  func told(_ new: String, for old: some SyntaxProtocol) -> (new: String, old: String) {
    let old = onOneLine(old)
    return (new, old.isCut ? "it" : old.text)
  }
  if name == "names" { return told("[shortHostName()]", for: node) }
  let new = "shortHostName()"
  guard name != "hostName", let above = node.parent else { return told(new, for: node) }
  if above.is(ForceUnwrapExprSyntax.self) || above.is(OptionalChainingExprSyntax.self) {
    return told(new, for: above)
  }
  if let row = above.as(ExprListSyntax.self), row.first?.id == node.id, let whole = row.parent,
    row.dropFirst().first?.as(BinaryOperatorExprSyntax.self)?.operator.text == "??",
    row.count == 3
  {
    return told(new, for: whole)
  }
  if above.parent?.is(OptionalBindingConditionSyntax.self) == true {
    return told("Optional(\(new))", for: node)
  }
  return told(new, for: node)
}

private final class HostNames: SyntaxVisitor {
  private(set) var found: [MemberAccessExprSyntax] = []

  override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
    guard let base = node.base?.trimmedDescription.filter({ !$0.isWhitespace }) else {
      return .visitChildren
    }
    let asked =
      switch node.declName.baseName.text {
      case "hostName": base.contains(/^(?:Foundation\.)?ProcessInfo(?:\.processInfo|\(\))$/)
      case "name", "names", "localizedName":
        base.contains(/^(?:Foundation\.)?Host\.current\(\)$/)
      default: false
      }
    if asked { found.append(node) }
    return .visitChildren
  }
}
