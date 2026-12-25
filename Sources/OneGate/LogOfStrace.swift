import Foundation
import OneGateSteps

/// The most bytes of a line of strace's log: the longest is of an execve, whose words are 6 MB at the most on Linux, and
/// strace writes a byte by four at the most.
let mostBytesOfALogsLine = 32 * 1024 * 1024

/// Words looked for among bytes by the system's own calls, as a log has thousands of millions of them.
extension ArraySlice<UInt8> {
  fileprivate func begins(with word: StaticString) -> Bool { holds(word, at: startIndex) }

  fileprivate func ends(with word: StaticString) -> Bool {
    holds(word, at: endIndex - word.utf8CodeUnitCount)
  }

  private func holds(_ word: StaticString, at place: Int) -> Bool {
    guard place >= startIndex, place + word.utf8CodeUnitCount <= endIndex else { return false }
    return self[place...].withUnsafeBytes { held in
      guard let start = held.baseAddress else { return false }
      return unsafe memcmp(start, word.utf8Start, word.utf8CodeUnitCount) == 0
    }
  }

  func contains(_ word: StaticString) -> Bool {
    withUnsafeBytes { held in
      guard let start = held.baseAddress else { return false }
      return unsafe memmem(start, held.count, word.utf8Start, word.utf8CodeUnitCount) != nil
    }
  }
}

/// A line of `strace -z -f -ttt -y`, `<pid> <time> <call>`, by its bytes, as a log has millions of them: of a call that did
/// what it was asked, whole, with when it began.
private struct LineOfStrace {
  let process: Int32
  let time: ArraySlice<UInt8>
  let call: ArraySlice<UInt8>

  init?(_ line: [UInt8]) {
    let space = UInt8(ascii: " ")
    let number = line.prefix { $0 != space }
    // which is padded to five places
    let rest = line[number.endIndex...].drop { $0 == space }
    time = rest.prefix { $0 != space }
    guard let process = Int32(String(decoding: number, as: UTF8.self)),
      time.endIndex < line.endIndex
    else { return nil }
    self.process = process
    call = line[(time.endIndex + 1)...]
  }

  var at: Double? { Double(String(decoding: time, as: UTF8.self)) }

  /// Whether the call started a process or a thread. clone3 too.
  var isAStart: Bool { ["clone", "fork", "vfork"].contains { call.begins(with: $0) } }

  /// The number before `end` that the call answered, `) = <number>`, with more spaces before the `=` of a short call.
  func answer(before end: Int) -> Int32? {
    var at = end
    func before() -> UInt8? { at > call.startIndex ? call[at - 1] : nil }
    while let digit = before(), (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(digit) { at -= 1 }
    let number = at..<end
    guard before() == UInt8(ascii: " ") else { return nil }
    at -= 1
    guard before() == UInt8(ascii: "=") else { return nil }
    at -= 1
    guard before() == UInt8(ascii: " ") else { return nil }
    while before() == UInt8(ascii: " ") { at -= 1 }
    guard before() == UInt8(ascii: ")") else { return nil }
    return Int32(String(decoding: call[number], as: UTF8.self))
  }

  /// The file a call opened to be read, by the path of what it answered, `) = <number><<path>>`: strace writes a `<` of
  /// the path itself as `\74`.
  var fileRead: Opened.What? {
    guard call.last == UInt8(ascii: ">"), let from = call.lastIndex(of: UInt8(ascii: "<")),
      answer(before: from) != nil, !call.contains("O_WRONLY")
    else { return nil }
    return .file(unescaped(call[(from + 1)..<(call.endIndex - 1)]))
  }

  /// The tests of Swift's that `execve("<program>", ["<word>", …], …) = 0` ran.
  var testsStarted: Opened.What? {
    var rest = call
    guard let program = takeQuoted(from: &rest) else { return nil }
    return testsRun(by: program) {
      var words: [String] = []
      while let word = takeQuoted(from: &rest) { words.append(word) }
      // the first is the program's name for itself
      return words.dropFirst()
    }
  }
}

/// The next text between quotes, as strace writes it, which `text` then begins behind.
private func takeQuoted(from text: inout ArraySlice<UInt8>) -> String? {
  let quote = UInt8(ascii: "\"")
  guard let begins = text.firstIndex(of: quote) else { return nil }
  var at = begins + 1
  while at < text.endIndex, text[at] != quote { at += text[at] == UInt8(ascii: "\\") ? 2 : 1 }
  guard at < text.endIndex else { return nil }
  defer { text = text[(at + 1)...] }
  return unescaped(text[(begins + 1)..<at])
}

/// Who started each process of a log, and when.
private struct StartsOfProcesses {
  private var started: [Int32: (by: Int32, at: Double)] = [:]
  /// The gate's own process is its threads too, which work for whichever step runs.
  private var gates: Set<Int32> = []
  private var known: [Int32: Double?] = [:]

  init(inLog file: String) throws {
    var threads: [(by: Int32, thread: Int32, at: Double)] = []
    try eachLine(inLog: file) { line in
      if gates.isEmpty { gates = [line.process] }
      guard line.isAStart else { return }
      guard let child = line.answer(before: line.call.endIndex), let at = line.at else { return }
      if line.call.contains("CLONE_THREAD") {
        threads.append((line.process, child, at))
      } else {
        started[child] = (line.process, at)
      }
    }
    // a thread of the gate's thread is the gate's, though its start may stand before its starter's
    var grew = true
    while grew {
      grew = false
      for start in threads where gates.contains(start.by) && gates.insert(start.thread).inserted {
        grew = true
      }
    }
    for start in threads where !gates.contains(start.thread) {
      started[start.thread] = (start.by, start.at)
    }
  }

  /// When what `process` did at `time` is charged to: when the gate started it, or the one that started it.
  mutating func charged(_ process: Int32, at time: Double) -> Double {
    if let known = known[process] { return known ?? time }
    var one = process
    var at: Double?
    var seen: Set<Int32> = []
    while !gates.contains(one), let start = started[one], seen.insert(one).inserted {
      at = start.at
      one = start.by
    }
    known[process] = .some(at)
    return at ?? time
  }
}

private func eachLine(inLog file: String, _ see: (LineOfStrace) throws -> Void) throws {
  var log = try BytesRead(file: file, printedBy: ["strace"])
  func isTooLong(_ beginning: ArraySlice<UInt8>) -> any Error {
    let shown = cutWithoutKeys(
      String(decoding: beginning, as: UTF8.self), to: .firstCharacters(400))
    return NotJudged(
      description:
        "strace's log holds a line of more than \(mostBytesOfALogsLine) bytes, more than Linux gives any program in words, "
        + "so no reads are judged. What wrote it is not known: look at the call the line begins with, which is \(shown.text)"
    )
  }
  while let line = try log.part(
    endedBy: UInt8(ascii: "\n"), atMost: mostBytesOfALogsLine, orElse: isTooLong)
  {
    if let line = LineOfStrace(line) { try see(line) }
  }
}

/// Gives `see` what the lines of strace's log tell, in their order, each with when it is charged: a process a step
/// started, and those it starts, are that step's though they outlive it, so what one opens later is charged to when the
/// step started it. The gate's own process is the one that wrote the first line. The log is read twice, as a process's
/// line may stand before the one that tells of its start, and of it are held one line and the processes' starts.
func eachOpened(inLog file: String, _ see: (Opened) throws -> Void) throws {
  var starts = try StartsOfProcesses(inLog: file)
  try eachLine(inLog: file) { line in
    guard let what = line.call.begins(with: "execve(") ? line.testsStarted : line.fileRead,
      let at = line.at
    else { return }
    try see(Opened(at: starts.charged(line.process, at: at), what: what))
  }
}

/// The words that start a program under strace, before the program's own, with the log at `log` and a script in `scratch`
/// that keeps the lines `eachOpened` reads. `root` is the repository's folder, by its real path.
func straceKeeping(in log: String, theFilesOf root: String, scratch: String) throws -> [String] {
  // the first line, which tells the gate's own process; the lines that name a file of the repository, as each library a
  // program loads has one too; those that tell who started a process, by the call and its bracket, as a path may hold the
  // call's name; and those of a runner of Swift's tests, wherever it is. A signal to the group leaves it, as it ends with
  // strace, whose last lines it is to write
  try Data(
    """
    trap '' TERM
    IFS= read -r first && printf '%s\\n' "$first" >"$2"
    grep -aF -e "$1" -e ' clone(' -e ' clone3(' -e ' fork(' -e ' vfork(' \\
      -e '-test-runner"' -e 'PackageTests.xctest"' >>"$2" || [ $? = 1 ]

    """.utf8
  ).write(to: URL(fileURLWithPath: "\(scratch)/keep.sh"))
  let keep = ["\(scratch)/keep.sh", "\(asStraceWrites(root))/", log].map(quotedForTheShell)
  // -z leaves out each call that failed, and has each other written whole once it ended: without it a call that another
  // process came between is two lines, of which the first names no file, and most of the log is those
  return [
    "strace", "-z", "-f", "--seccomp-bpf", "--kill-on-exit", "-qq", "-ttt", "-y", "-s", "4096",
    "-e", "trace=open,openat,openat2,execve,clone,clone3,fork,vfork", "-e", "signal=none",
    "-o", "|sh \(keep.joined(separator: " "))",
  ]
}
