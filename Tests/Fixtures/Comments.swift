package import OneGate
package import Testing

extension Comment.StringInterpolation {
  /// Refused by the compiler as `DefaultStringInterpolation`'s in Sources/OneGateSteps/Programs.swift is, of which the comment
  /// of an #expect is none: it would print the type with its text escaped, on one line.
  @available(
    *, deprecated,
    message: "write .asOneLog, which says that a program's output and its errors are read as one"
  )
  package mutating func appendInterpolation(_ text: OutputAndErrors) {
    appendInterpolation(text.asOneLog)
  }
}
