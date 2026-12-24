/// A token as GitHub writes one, that opens nothing, put together here as no file may hold one whole: for a test that a
/// text tells it by its kind, `<a GitHub token>`.
public let madeUpToken = "gh" + "p_" + String(repeating: "q7Zk", count: 9)

/// Whether a text shows any of `madeUpToken` past what every such token begins with.
public func showsAnyOfTheToken(_ text: String) -> Bool {
  ["p_q", "q7Z", "7Zk", "Zkq"].contains(where: text.contains)
}
