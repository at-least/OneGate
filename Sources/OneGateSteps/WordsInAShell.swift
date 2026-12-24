package func quotedForTheShell(_ text: String) -> String {
  // by scalars, as a shell reads it: a ' with a combining mark after it is one Character, which is no "'"
  "'"
    + text.unicodeScalars.split(separator: "'", omittingEmptySubsequences: false).map(String.init)
    .joined(separator: "'\\''") + "'"
}

/// The words as they are typed in a shell, each that a shell would read otherwise in quotes.
package func typedInAShell(_ words: [String]) -> String {
  words.map { $0.wholeMatch(of: /[A-Za-z0-9_@%+=:,.\/-]+/) == nil ? quotedForTheShell($0) : $0 }
    .joined(separator: " ")
}
