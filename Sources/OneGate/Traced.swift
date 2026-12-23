import Foundation

/// The process that traces another, as strace does each one it started. The kernel lets one process trace another at a
/// time, so what is traced can start no strace of its own.
package struct Tracer: CustomStringConvertible {
  let process: Int32
  /// Nil where it cannot be read, as that of a process that ended meanwhile.
  let name: String?

  package var description: String {
    "process \(process) (\(name ?? "/proc/\(process)/comm, which has its name, cannot be read"))"
  }
}

/// The number of the process that traces the one whose /proc/<n>/status `text` is, nil where none does.
func tracer(inStatus text: String) throws -> Int32? {
  guard let said = text.firstMatch(of: /(?:^|\n)TracerPid:\s*([0-9]+)(?:\n|$)/),
    let process = Int32(said.1)
  else {
    throw Refused(
      "whether this process is traced is not known, as /proc/self/status has no line \"TracerPid: <number>\". The kernel "
        + "writes that line, so look at what stands in the place of /proc here, as a sandbox's may; it reads: \(text)"
    )
  }
  return process == 0 ? nil : process
}

/// What traces this process, nil where nothing does, and on macOS, which has no strace.
package func tracerOfThisProcess() throws -> Tracer? {
  #if os(Linux)
    let status = try String(contentsOfFile: "/proc/self/status", encoding: .utf8)
    return try tracer(inStatus: status).map { process in
      let name = try? String(contentsOfFile: "/proc/\(process)/comm", encoding: .utf8)
      return Tracer(process: process, name: name?.trimmingCharacters(in: .newlines))
    }
  #else
    return nil
  #endif
}

/// Names, by its process number, the gate that something traces to all it starts, which are traced with it.
package let tracedGateVariable = "ONE_GATE_TRACED_GATE"

/// What traces this gate, nil where nothing does, and where a gate that is traced started it, however many programs
/// stand between: it is then one that a test of that gate runs, in a repository of the test's own, whose record the test
/// asks about and no other run reads. So the tests of a gate pass in the traced run of `one-gate reads` too.
func tracerOfThisGate() throws -> Tracer? {
  if let outer = environmentOfTheGate[tracedGateVariable], outer != "\(getpid())" { return nil }
  return try tracerOfThisProcess()
}
