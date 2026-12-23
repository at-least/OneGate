import ProcessRunner
import Testing

/// A run of the program by itself says nothing of a program that passes whatever fails: it is asked here, outside any run.
@Test func aStepThatFailsAndAFileOffTheStandardAreRefusedAndWhatIsWellPasses() throws {
  let steps = [try step("unit", "grep -q 1 src/a"), try step("more", "true")]
  try inRepository([
    "src/a": "1", "one-gate.json": describedGate(steps, systems: "\"linux\", \"macOS\""),
  ]) { folder in
    let laidOut = try oneGate("format", in: folder)
    #expect(laidOut.end == .exited(0), "\(laidOut.text)")
    let passed = try oneGate("test", in: folder)
    #expect(passed.end == .exited(0), "\(passed.text)")
    #expect(passed.text.contains("src: passed unit more"), "\(passed.text)")

    try write(["src/a": "2"], in: folder)
    let failed = try oneGate("test", in: folder)
    #expect(failed.end == .exited(1), "\(failed.text)")
    #expect(failed.text.contains("src/unit"), "\(failed.text)")

    try write(["src/a": "1", "b.sh": "echo  'laid out otherwise'\n"], in: folder)
    let off = try oneGate("test", in: folder)
    #expect(off.end == .exited(1), "\(off.text)")
    #expect(off.text.contains("b.sh"), "\(off.text)")
  }
}
