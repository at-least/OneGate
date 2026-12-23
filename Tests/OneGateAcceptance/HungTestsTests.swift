#if os(Linux)
  import Foundation
  import OneGate
  import OneGateFixtures
  import Testing

  /// Gives the work what `ends-hung-tests` of the test program printed of a program named as SwiftPM's of a package's tests,
  /// with no file left to open from when that was asked for its stacks, or, "unnamed", from before its processes were
  /// named. It lets itself be ended.
  private func endedWithNoFileLeft(
    _ more: String..., work: (_ end: End, _ text: String) throws -> Void
  )
    throws
  {
    try inRepository(["a": "a"]) { folder in
      // Linux tells of a process by the file it runs, which of a script is its shell
      let tests = "\(folder)/kite-test-runner"
      try FileManager.default.copyItem(
        atPath: URL(fileURLWithPath: "/bin/bash").resolvingSymlinksInPath().path, toPath: tests)
      let hangs = """
        #!\(tests)
        trap ': >"$1.asked"' QUIT
        echo "the last line before it hung"
        : >"$1.ready"
        while :; do sleep 0.05 & wait $!; done
        """
      try write(["hangs": hangs], in: folder)
      try makeExecutable("\(folder)/hangs")
      let (end, text) = try attempt(
        [
          try besideTheTests("interrupted-gate"), "ends-hung-tests", "\(folder)/hangs",
          "\(folder)/output",
        ]
          + more, in: folder, stoppingAfter: 60)
      try work(end, text)
    }
  }

  /// The processes cannot be read then, so what the run started may still run: that is said beside its output, which is
  /// what tells why it hung.
  @Test func theOutputOfAHungRunIsAnsweredWhereWhatItStartedCannotBeLookedFor() throws {
    try endedWithNoFileLeft { end, text in
      #expect(end == .exited(0), "\(text)")
      #expect(text.contains("printed: the last line before it hung\n"), "\(text)")
      #expect(text.contains("seen: no stack was printed as it hung: "), "\(text)")
      #expect(text.contains("what it had started in groups of its own may still run, "), "\(text)")
      #expect(text.contains("look for it with ps "), "\(text)")
      #expect(
        text.contains("\nwhether they were still being printed is not known, as "), "\(text)")
    }
  }

  /// Nobody knows then whether a process of its tests ran, so that is not said, and what the run started may still run.
  @Test func aHungRunWhoseProcessesCannotBeNamedIsSaidToHaveHadNoStackReadAndItsOutputIsAnswered()
    throws
  {
    try endedWithNoFileLeft("unnamed") { end, text in
      #expect(end == .exited(0), "\(text)")
      #expect(text.contains("printed: the last line before it hung\n"), "\(text)")
      #expect(text.contains("seen: no stack was read as it hung, as what the program "), "\(text)")
      #expect(text.contains(" had started cannot be named, "), "\(text)")
      #expect(text.contains("what it had started in groups of its own may still run, "), "\(text)")
      #expect(!text.contains("no process of its tests was running"), "\(text)")
    }
  }

  /// What a signal ended has no reader of its output.
  @Test func aSignalAsAHungRunIsEndedIsNoRefusalToSayBesideItsOutput() throws {
    try endedWithNoFileLeft("signalled") { end, text in
      #expect(end == .exited(128 + SIGTERM), "\(text)")
      #expect(!text.contains("printed: "), "\(text)")
      #expect(!text.contains("seen: "), "\(text)")
    }
  }
#endif
