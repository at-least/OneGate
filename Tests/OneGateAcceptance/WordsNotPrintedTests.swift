import Foundation
import OneGate
import OneGateFixtures
import Testing

/// How a run of the one part ended, what it said, and all the program of its step printed, by the file its refusal names.
private func refusedAndKept(in folder: String) throws -> (end: End, said: String, kept: String) {
  let ran = try attempt([try besideTheTests("one-gate"), "test", "p"], in: folder)
  let said = ran.text.asOneLog
  let file = try #require(said.firstMatch(of: /all it printed: (\S+)/), "\(said)").output.1
  defer { try? FileManager.default.removeItem(atPath: String(file)) }
  return (ran.end, said, try String(contentsOfFile: String(file), encoding: .utf8))
}

/// A program of many threads and of children that hold its output, which writes issues of several lines on both of its
/// streams in pieces of odd lengths, and ends with 1 while a last child, which began once they were done, writes on. It takes turns by a lock's file, as a
/// line that two writers tear is torn before anyone reads it.
private let writesOnBothStreams = """
  import fcntl, os, sys, threading, time

  def write_messages(process, thread):
      lock = os.open("lock", os.O_CREAT | os.O_RDWR)
      for n in range(40):
          name = f"{process}-{thread}-{n}"
          message = (f"✘ Test t{name}() recorded an issue at 界.swift:1:1: Issue recorded\\n"
                     f"↳ words of {name}\\n  more of {name} {'界' * (n % 7)}\\n✘ Test t{name}() failed\\n").encode()
          fcntl.flock(lock, fcntl.LOCK_EX)
          at, length = 0, 1 + 2 * ((process + thread + n) % 40)
          while at < len(message):
              at += os.write(1 + n % 2, message[at:at + length])
          fcntl.flock(lock, fcntl.LOCK_UN)

  def write_by_threads(process):
      threads = [threading.Thread(target=write_messages, args=(process, t)) for t in range(4)]
      for thread in threads: thread.start()
      for thread in threads: thread.join()

  if os.fork() == 0:
      while not os.path.exists("written"): time.sleep(0.01)
      for n in range(100000):
          os.write(2, f"late {n}\\n".encode())
          open("late", "w").close()
          time.sleep(0.001)
      os._exit(0)
  children = []
  for process in range(1, 4):
      child = os.fork()
      if child == 0:
          write_by_threads(process)
          os._exit(0)
      children.append(child)
  write_by_threads(0)
  for child in children: os.waitpid(child, 0)
  open("written", "w").close()
  while not os.path.exists("late"): time.sleep(0.01)
  os._exit(1)
  """

/// What a step's program printed is kept whole: read once the program and all it started have ended, and not cut, folded or
/// masked in the file, as it is in the refusal.
@Test func eachLineOfAStepsProgramIsKeptOnceWhoeverWroteIt() throws {
  try inRepository([
    ".gitignore": "/late\n/lock\n/written\n", "writes.py": writesOnBothStreams,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p", "steps": [{"step": "writes",
      "run": ["python3", "writes.py"], "stops-when-silent": 600, "reads": ["writes.py"], "fix": "f"}]}]}
    """,
  ]) { folder in
    let (end, said, kept) = try refusedAndKept(in: folder)
    #expect(end == .exited(1), "\(said)")
    let lines = kept.split(separator: "\n").map(String.init)
    let late = lines.filter { $0.hasPrefix("late ") }
    #expect(!late.isEmpty)
    #expect(late == late.indices.map { "late \($0)" })
    let ofMessages = lines.dropLast(late.count)
    var wanted: Set<String> = []
    for process in 0..<4 {
      for thread in 0..<4 {
        for n in 0..<40 {
          let name = "\(process)-\(thread)-\(n)"
          wanted.formUnion([
            "✘ Test t\(name)() recorded an issue at 界.swift:1:1: Issue recorded",
            "↳ words of \(name)", "  more of \(name) \(String(repeating: "界", count: n % 7))",
            "✘ Test t\(name)() failed",
          ])
        }
      }
    }
    #expect(ofMessages.count == wanted.count)
    #expect(Set(ofMessages) == wanted)
  }
}

/// The two ways by which `swift test` loses words of its tests, each made to happen: it drops a piece it reads that ends
/// within a character, as one of these does whatever stands before them, since 4096 bytes are no multiple of three; and a
/// program that a test starts sets O_NONBLOCK on the errors of the tests' process, whose writes then fail while the pipe
/// is full, as it is once swift test stands still.
@Test func theWordsThatSwiftTestLosesAreToldOfTheTestThatFailed() throws {
  let long = String(repeating: "界", count: 6000)
  try inRepository([
    ".gitignore": ".build/\n",
    "Package.swift": """
    // swift-tools-version: 6.2
    import PackageDescription

    let package = Package(
      name: "Kite", targets: [.testTarget(name: "KiteTests"), .testTarget(name: "OtherTests")])
    """,
    "Tests/OtherTests/OtherTests.swift": """
    import Testing

    @Test(arguments: [1, 2]) func cut(n: Int) {
      if n == 2 { Issue.record(Comment(rawValue: "all of " + String(repeating: "界", count: 6000))) }
    }
    """,
    "Tests/KiteTests/KiteTests.swift": """
    import Foundation
    import Testing

    @Test func isNotWritten() throws {
      let perl = Process()
      perl.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
      perl.arguments = [
        "-MFcntl", "-e", "fcntl(STDERR, F_SETFL, O_NONBLOCK | fcntl(STDERR, F_GETFL, 0)) or die",
      ]
      try perl.run()
      perl.waitUntilExit()
      kill(getppid(), SIGSTOP)
      defer { kill(getppid(), SIGCONT) }
      let filler = Array("filler\\n".utf8)
      // again after a while, as swift test may read once more before it stands still
      for _ in 1...5 {
        while write(2, filler, filler.count) > 0 {}
        Thread.sleep(forTimeInterval: 0.05)
      }
      Issue.record("the kite is no bird")
    }
    """,
    "one-gate.json": """
    {"systems": ["linux", "macOS"], "parts": [{"part": "p",
      "checks": [{"check": "build", "run": ["swift", "build", "--build-tests"], "fix": "f"}],
      "steps": [{"step": "unit", "swift-test": {"package": "."}, "reads": ["Package.swift", "Tests"]}]}]}
    """,
  ]) { folder in
    let (end, said, kept) = try refusedAndKept(in: folder)
    #expect(end == .exited(1), "\(said)")
    // the plants hold: where a later Swift prints these, what stands here is to be looked at anew
    #expect(!kept.contains("the kite is no bird"))
    #expect(!kept.contains(long))
    #expect(
      said.contains(
        /✘ Test KiteTests\.isNotWritten\(\) recorded an issue: KiteTests\.swift:\d+:\d+: Issue recorded\nthe kite is no bird\n/
      ), "\(said)")
    #expect(
      said.contains("✘ Test OtherTests.cut(n:) recorded an issue: OtherTests.swift:4:"), "\(said)")
    #expect(said.contains("all of \(long)"), "\(said)")
  }
}
