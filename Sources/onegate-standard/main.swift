import Foundation
import OneGate

// OneGate's own repository holds itself to the standard it holds every gate's to, with no Gate/ of its own: `check`
// refuses what gate test would, `format` rewrites as gate format does.
let words = Array(CommandLine.arguments.dropFirst())
do {
  switch words {
  case ["check"]: try refuseWhatIsNotTheStandard(repository: ".")
  case ["format"]: try rewriteToTheStandard(repository: ".")
  default: throw Refused("want onegate-standard check or onegate-standard format")
  }
} catch {
  say(.failed("onegate-standard: \(error)"))
  exit(1)
}
