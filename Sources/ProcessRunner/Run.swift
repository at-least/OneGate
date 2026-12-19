import Foundation

/// Runs a program to its end, its output this process's, as `Running` starts it and `wait` waits for it; another end than
/// exit status 0 is refused. The first call takes four signals for this process: see `handleSignals()`.
public func run(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
  without left: [String] = [], stoppingAfter seconds: Int = programBound
) throws {
  let end = try Running(words, in: folder, environment: environment, without: left).wait(
    stoppingAfter: seconds)
  guard end == .exited(0) else {
    throw Refused("\(Running.firstWords(of: words)) ended with \(end.saidToTheCaller)", end: end)
  }
}

/// How a program ended, and all it printed, its errors among its output, with no line end after the last. The first
/// call takes four signals for this process: see `handleSignals()`.
public func attempt(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
  without left: [String] = [], stoppingAfter seconds: Int = programBound
) throws -> (end: End, text: String) {
  try inScratch { scratch in
    let output = "\(scratch)/output"
    let end = try Running(
      words, in: folder, environment: environment, without: left, output: output, errors: output
    ).wait(stoppingAfter: seconds)
    return (end, try trimmedText(ofFile: output))
  }
}

/// What a program printed, its errors apart. Refused where it ended otherwise than with exit status 0, with the last of
/// its errors, or of its output where it wrote no error. The first call takes four signals for this process: see
/// `handleSignals()`.
public func answer(
  _ words: [String], in folder: String? = nil, environment: [String: String] = [:],
  without left: [String] = [], stoppingAfter seconds: Int = programBound
) throws -> String {
  try inScratch { scratch in
    let (output, errors) = ("\(scratch)/output", "\(scratch)/errors")
    let end = try Running(
      words, in: folder, environment: environment, without: left, output: output, errors: errors
    ).wait(stoppingAfter: seconds)
    guard end == .exited(0) else {
      let written = try trimmedText(ofFile: errors)
      let said = lastLines(of: written.isEmpty ? try trimmedText(ofFile: output) : written)
      throw Refused(
        "\(said.isEmpty ? "" : "\(said)\n")\(Running.firstWords(of: words)) ended with \(end.saidToTheCaller)",
        end: end)
    }
    return try trimmedText(ofFile: output)
  }
}

private func lastLines(of text: String) -> String {
  let shown = 40
  let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
  if lines.count <= shown { return text }
  return "(the first \(lines.count - shown) of the \(lines.count) lines it printed are left out)\n"
    + lines.suffix(shown).joined(separator: "\n")
}

/// A program's output need be no UTF-8.
private func trimmedText(ofFile path: String) throws -> String {
  var text = Substring(
    decoding: try Data(contentsOf: URL(fileURLWithPath: path)), as: UTF8.self)
  while text.last?.isNewline == true { text.removeLast() }
  return String(text)
}

/// A folder for one program's output, deleted after.
private func inScratch<Made>(_ work: (String) throws -> Made) throws -> Made {
  let folder = FileManager.default.temporaryDirectory.appending(
    path: "process-runner-\(getpid())-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let made = Result { try work(folder.path) }
  do {
    try FileManager.default.removeItem(at: folder)
  } catch {
    let before = if case .failure(let first) = made { "\(first); and " } else { "" }
    throw Refused("\(before)\(folder.path) cannot be removed: \(error)")
  }
  return try made.get()
}
