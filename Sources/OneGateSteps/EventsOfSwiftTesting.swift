import Foundation

// What Swift Testing writes for programs, its event stream, one record of JSON on a line. A test's words may be missing from
// what `swift test` prints, as SwiftPM 6.4.3 gives the process of the tests a pipe, reads it 4096 bytes at a time and passes
// a piece on only where it is whole UTF-8 (`TestRunner.test(at:outputHandler:)`): one that ends within a character is
// dropped, and with it all up to the next piece that begins and ends between two, which is often some whole messages and no
// torn line: ordinary runs of 2020 small tests that passed lost up to hundreds of their lines. And Swift Testing passes over an error of its own writes, as EAGAIN is on that pipe while it is full, once a
// child that a test started has set O_NONBLOCK on it. The stream goes from the tests' process to a file, flushed at each
// record, and through neither.

/// The lowest version that says whether an issue fails its test. It is none of the experimental ones, whose records hold a
/// case's arguments too, so those are not told.
private let versionOfTheEventStream = "6.3"

func wordsOfTheEventStream(to path: String) -> [String] {
  ["--event-stream-output-path", path, "--event-stream-version", versionOfTheEventStream]
}

/// The issues that failed a run's tests, as its event stream holds them. The stream grows with the run, so it is read a line
/// at a time, and what is held of it is bounded.
struct IssuesOfTheEventStream {
  static let mostIssues = 1000
  static let mostBytesOfTheirWords = 4 << 20
  static let mostBytesOfARecord = 1 << 20

  /// Each with the test as `swift test list` names it, and its place before its words.
  private(set) var recorded: [(test: String, text: String)] = []
  /// Why an issue may be missing from `recorded`, nil where none is.
  private(set) var amiss: String?

  init(file path: String) {
    guard FileManager.default.fileExists(atPath: path) else {
      // SwiftPM joins the streams of several test products once the last of them has ended
      amiss = "is not there, as of a run that was ended before swift test wrote it"
      return
    }
    var (begun, ended, bytesHeld, leftOut) = (0, 0, 0, 0)
    do {
      var bytes = try BytesRead(file: path, printedBy: ["swift", "test"])
      while let line = try bytes.part(
        endedBy: UInt8(ascii: "\n"), keepingTheFirst: Self.mostBytesOfARecord)
      {
        if line.count == Self.mostBytesOfARecord {
          leftOut += 1
          continue
        }
        let data = Data(line)
        // most records are of tests that began and ended, and are not decoded
        guard Self.kindsRead.contains(where: { data.range(of: $0) != nil }) else { continue }
        guard let event = try? JSONDecoder().decode(EventRecord.self, from: data).payload else {
          leftOut += 1
          continue
        }
        switch event.kind {
        case "runStarted": begun += 1
        case "runEnded": ended += 1
        case "issueRecorded" where event.issue?.isFailure != false:
          let text = event.text
          bytesHeld += text.utf8.count
          if recorded.count < Self.mostIssues, bytesHeld <= Self.mostBytesOfTheirWords {
            recorded.append((event.test, text))
          } else {
            leftOut += 1
          }
        default: break
        }
      }
    } catch {
      amiss = "cannot be read: \(error)"
      return
    }
    if begun == 0 || ended < begun {
      amiss = "ends before the run did"
    } else if leftOut > 0 {
      amiss = "has \(leftOut) records more than are read, or that are not read as an event's"
    }
  }

  private static let kindsRead = ["runStarted", "runEnded", "issueRecorded"]
    .map { Data("\"\($0)\"".utf8) }
}

/// The keys read here alone, as Documentation/ABI/JSON.md of Swift Testing names them.
private struct EventRecord: Decodable {
  struct Payload: Decodable {
    let kind: String
    let issue: Issue?
    let messages: [Message]?
    let testID: String?

    /// `KiteTests.Kites/flies()` of `KiteTests.Kites/flies()/Kites.swift:8:4`; an issue may be of no test, as one of a task
    /// that Swift Testing did not start.
    var test: String {
      (testID ?? "«unknown»").replacing(/\/[^\/]+\.swift:[0-9]+:[0-9]+$/, with: "")
    }

    var text: String {
      let place = issue?.sourceLocation.map { "\($0.file):\($0.line):\($0.column)" }
      let words = (messages ?? []).map(\.text).joined(separator: "\n")
      return [place, words].compactMap(\.self).joined(separator: ": ")
    }
  }
  struct Issue: Decodable {
    let isFailure: Bool?
    let sourceLocation: Place?
  }
  struct Place: Decodable {
    let fileID: String
    let line: Int
    let column: Int

    var file: Substring { fileID.split(separator: "/").last ?? "" }
  }
  struct Message: Decodable {
    let text: String
  }

  let payload: Payload
}

/// What a refused run's output lacks of why its tests failed: the words its event stream holds, and where that is not whole,
/// each test that failed with an issue of which neither has them. `step` is its part and its name.
func saidOfFailuresNotPrinted(in output: String, events path: String, step: String) -> String {
  let stream = IssuesOfTheEventStream(file: path)
  var said: [String] = []
  let told = failuresNotPrinted(stream.recorded, in: output)
  if !told.isEmpty {
    said.append(
      "the tests below failed for what the run's event stream says, as swift test did not print all of these words:\n"
        + why(told, of: "lines of the event stream"))
  }
  guard let amiss = stream.amiss else { return said.joined(separator: "\n") }
  for test in testsWithIssuesNotPrinted(output)
  where !stream.recorded.contains(where: { $0.test.hasSuffix(test.name) }) {
    let alone =
      test.name.hasPrefix("\"")
      ? "\(filterOfARunByHand) and a part of its function's name, which stands below this one in its file"
      : "\(filterOfARunByHand) \(quotedForTheShell(test.name))"
    said.append(
      "the test \(test.name) failed with \(test.issues) \(test.issues == 1 ? "issue" : "issues"), and swift test printed the "
        + "words of \(test.printed): why it failed is not known, as the run's event stream \(amiss): run it alone, by "
        + "one-gate test --step \(quotedForTheShell(step)) \(alone)")
  }
  return said.joined(separator: "\n")
}

/// The tests whose last line counts more issues that fail a test than were printed of it, in the order they ended. Those of
/// one name in two targets are counted as one.
func testsWithIssuesNotPrinted(
  _ output: String
) -> [(name: String, issues: Int, printed: Int)] {
  var names: [String] = []
  var issues: [String: Int] = [:]
  var printed: [String: Int] = [:]
  for line in linesOfTests(in: output) {
    if line.contains(" recorded an issue") {
      if let its = line.firstMatch(
        of: /[✘\u{100884}]\ +Test\ (".*?"|[^"].*?)\ recorded\ an\ issue(?=\ at\ |\ with\ |:)/)
      {
        printed[String(its.1), default: 0] += 1
      }
    } else if line.contains(" failed after "),
      let its = line.firstMatch(
        of:
          /[✘\u{100884}]\ +Test\ (.*[)"])(?:\ with\ [0-9]+\ test\ cases?)?\ failed\ after\ [0-9.]+\ seconds\ with\ ([0-9]+)\ issues?(?:\ \(including\ (.*)\))?\.$/
      ), let all = Int(its.2)
    {
      let name = String(its.1)
      let ofNoFailure = (its.3 ?? "").split(separator: " ").compactMap { Int($0) }.reduce(0, +)
      if issues[name] == nil { names.append(name) }
      issues[name, default: 0] += all - ofNoFailure
    }
  }
  return names.map { ($0, issues[$0] ?? 0, printed[$0] ?? 0) }.filter { $0.1 > $0.2 }
}
