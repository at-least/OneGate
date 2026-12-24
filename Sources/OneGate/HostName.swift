import Foundation
import SwiftSyntax

/// The machine's own name, as `hostname -s` prints it: the kernel's, cut at its first dot, which asks no network.
/// `shortHostNameWritten` is this function as the rule `host-name-is-the-kernels` gives it to copy.
package func shortHostName() throws -> String {
  var name = [CChar](repeating: 0, count: 257)
  guard unsafe gethostname(&name, name.count - 1) == 0 else {
    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
  }
  let bytes = name.prefix { $0 != 0 && $0 != 46 }.map { UInt8(bitPattern: $0) }
  return String(decoding: bytes, as: UTF8.self)
}

/// `shortHostName` on one line, for a finding. A test builds it by the standard's settings and runs it.
private let shortHostNameWritten =
  "func shortHostName() throws -> String { var name = [CChar](repeating: 0, count: 257); "
  + "guard unsafe gethostname(&name, name.count - 1) == 0 else "
  + "{ throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }; "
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
    let written = node.trimmedDescription
    let name = node.declName.baseName.text
    let isTheUsers = name == "localizedName"
    return (
      converter.location(for: node.declName.positionAfterSkippingLeadingTrivia).line,
      "\(onOneLine(node).text) "
        + (isTheUsers
          ? "is on macOS the name that its user gave the machine, and nil on Linux: it is not what hostname -s prints"
          : "asks the network for the machine's name on macOS, so it waits for that and may give another than hostname -s "
            + "prints, by the network it is in"),
      "write \(name == "names" ? "[try shortHostName()]" : "try shortHostName()") in place of "
        + "\(written.contains(where: \.isNewline) ? "it" : written), with import Foundation and once in the program "
        + shortHostNameWritten
    )
  }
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
