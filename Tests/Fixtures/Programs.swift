import Foundation
import OneGate

/// How long a test lets what it starts or waits for go on before it gives up, where nothing but the clock could tell that
/// it hangs: ten minutes, which no machine is busy enough to need. What a test holds to be ended would else go on for
/// longer (`sleep 900`), so that its own end is never taken for the one that is held.
public let secondsUntilATestGivesUp = 600

/// A class of this test image, by which Foundation finds its bundle.
private final class Marker {}

public func besideTheTests(_ program: String) throws -> String {
  var folder = Bundle(for: Marker.self).bundleURL
  while folder.path != "/" {
    let path = folder.appending(path: program).path
    if FileManager.default.isExecutableFile(atPath: path) { return path }
    folder.deleteLastPathComponent()
  }
  throw Refused("\(program) is in no folder that holds the tests: swift test builds it")
}

/// Makes the file at `path`, a program a test wrote, one that can be started: a copy of it that another process wrote
/// takes its place. A file this process wrote may be open for writing still, in a child that another test's start of a
/// program has forked and that has not begun its own program yet, and Linux starts no file that is open for writing
/// ("Text file busy", a shell's status 126).
public func makeExecutable(_ path: String) throws {
  try run(
    [
      "sh", "-c", #"cp "$1" "$1.made" && chmod 755 "$1.made" && mv -f "$1.made" "$1""#, "sh", path,
    ], output: .ofThisProcess, errors: .ofThisProcess)
}
