import Foundation
import OneGate
import OneGateFixtures
import Synchronization
import Testing

#if os(macOS)
  private func state(of udid: String) throws -> String {
    try answer(["xcrun", "simctl", "list", "devices"]).split(separator: "\n")
      .first { $0.contains(udid) }.map(String.init) ?? "none"
  }

  private struct Failed: Error {}

  /// Both on one run, as each boots a simulator: on for the work, gone after it passed, and after it failed.
  @Test func aSimulatorIsOnForItsWorkAndGoneHoweverThatEnded() throws {
    let said = Mutex<[Line]>([])
    func note(_ line: Line) { said.withLock { $0.append(line) } }
    let udid = try withSimulator("iPhone 17 Pro", iOS: .newest, say: note) { simulator in
      let now = try state(of: simulator.udid)
      #expect(now.contains("(Booted)"))
      return simulator.udid
    }
    #expect(try state(of: udid) == "none")
    #expect(said.withLock { $0.count } >= 2)

    let failed = Mutex("")
    #expect(throws: Failed.self) {
      try withSimulator("iPhone 17 Pro", iOS: .newest) { simulator in
        failed.withLock { $0 = simulator.udid }
        throw Failed()
      }
    }
    let left = failed.withLock { $0 }
    #expect(!left.isEmpty)
    #expect(try state(of: left) == "none")
  }
#else
  @Test func aSimulatorIsRefusedOnLinuxNamingWhereItIsMade() {
    #expect {
      try withSimulator("iPhone 17 Pro", iOS: .newest) { _ in }
    } throws: {
      "\($0)".hasPrefix("a simulator of iPhone 17 Pro is made on macOS alone")
    }
  }
#endif

/// An xcrun whose simulators are files of a folder, each named by its id and holding its name. A file `<verb>-signals`
/// has that verb signal the gate, once, and do no more: a create after the simulator is made.
private let standIn = """
  #!/bin/sh
  state=${0%/*}
  echo "$*" >>"$state/log"
  [ "$1" = simctl ] || exit 0
  verb=$2
  signals() {
    [ -e "$state/$verb-signals" ] || return 0
    rm "$state/$verb-signals"
    kill -TERM $PPID
    sleep 20
  }
  case "$verb $3" in
    "list runtimes")
      echo '{"runtimes": [{"identifier": "r", "version": "27.2", "platform": "iOS", "isAvailable": true,
        "supportedDeviceTypes": [{"name": "iPhone 17 Pro", "identifier": "t"}]}]}' ;;
    "list "*)
      signals
      echo '{"devices": {"r": ['
      comma=
      for one in "$state"/devices/*; do
        [ -e "$one" ] || continue
        echo "$comma{\\"udid\\": \\"${one##*/}\\", \\"name\\": \\"$(cat "$one")\\"}"
        comma=,
      done
      echo ']}}' ;;
    create*)
      echo "$3" >"$state/devices/id-$$"
      signals
      echo "id-$$" ;;
    delete*)
      signals
      [ ! -e "$state/stuck-$3" ] || { echo "stuck" >&2; exit 5; }
      rm "$state/devices/$3" ;;
  esac
  """

private struct Ran {
  let end: End
  let text: String
  let log: String
  /// The names of the simulators left.
  let left: [String]
}

/// Runs the words as `gate simulator` does, on the stand-in, after what is planted in its folder.
private func onTheStandIn(_ words: [String], plant: (String) throws -> Void = { _ in }) throws
  -> Ran
{
  try inRepository(["a": "a"]) { folder in
    let state = "\(folder)/state"
    try write(["xcrun": standIn, "log": "", "devices/.keep": "", "holds/.keep": ""], in: state)
    try FileManager.default.removeItem(atPath: "\(state)/holds/.keep")
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o755], ofItemAtPath: "\(state)/xcrun")
    try plant(state)
    let path = try #require(ProcessInfo.processInfo.environment["PATH"])
    let (end, text) = try attempt(
      [try besideTheTests("interrupted-gate"), "simulator", "\(state)/holds"] + words, in: folder,
      environment: ["PATH": "\(state):\(path)"])
    let left = try FileManager.default.contentsOfDirectory(atPath: "\(state)/devices")
      .filter { $0 != ".keep" }
      .map { try String(contentsOfFile: "\(state)/devices/\($0)", encoding: .utf8) }
    return Ran(
      end: end, text: text, log: try String(contentsOfFile: "\(state)/log", encoding: .utf8),
      left: left)
  }
}

@Test func aProgramIsGivenTheSimulatorsIdAndItsEndIsTheCommands() throws {
  let passed = try onTheStandIn(["sh", "-c", "echo \"ran on {udid} {udid}\"; exit 7", "{udid}"])
  #expect(passed.end == .exited(7), "\(passed.text)")
  #expect(passed.text.contains(/ran on id-(\d+) id-\1\n/))
  #expect(passed.text.contains("simulator: deleted onegate-repository-repository-"))
  #expect(passed.left.isEmpty)
  #expect(try onTheStandIn(["sh", "-c", "kill -KILL $$", "{udid}"]).end == .exited(128 + SIGKILL))
}

/// A signal at each act on the simulator, and in the work: the work does not go on, and none is left.
@Test(arguments: ["list", "create", "delete", "work", "abandoned"])
func aSignalLeavesNoSimulatorWhereverItComes(at: String) throws {
  let work = at == "work" ? "kill -TERM $PPID; sleep 20" : "echo worked"
  let ran = try onTheStandIn(["sh", "-c", "\(work)", "{udid}"]) { state in
    if at == "abandoned" {
      try write(["devices/old": "onegate-a-b-1\n", "holds/onegate-a-b-1": ""], in: state)
    }
    if at != "work" {
      try write([at == "abandoned" ? "list-signals" : "\(at)-signals": ""], in: state)
    }
  }
  #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
  #expect(ran.text.contains("worked") == ["delete", "list"].contains(at), "\(ran.text)")
}

/// The reader of a gate's lines that ends first (`| head`) leaves no simulator either.
@Test func aGateWhoseReaderIsGoneDeletesItsSimulator() throws {
  let ran = try onTheStandIn(["sh", "-c", "echo worked", "{udid}"]) { state in
    // the gate's lines go to a pipe no one reads
    let gate = try besideTheTests("interrupted-gate")
    let (_, text) = try attempt(
      [
        "bash", "-c",
        "\"$0\" simulator \"$1/holds\" sh -c 'sleep 1' '{udid}' | true; echo \"${PIPESTATUS[0]}\"",
        gate, state,
      ],
      environment: ["PATH": "\(state):\(ProcessInfo.processInfo.environment["PATH"] ?? "")"])
    #expect(text.hasSuffix("\(128 + SIGPIPE)"), "\(text)")
    #expect(try FileManager.default.contentsOfDirectory(atPath: "\(state)/devices") == [".keep"])
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
}

/// One of a gate that is gone is deleted by its name; one a running gate holds, and one with no hold, are not OneGate's
/// to delete, and one that cannot be deleted is said and hinders no other.
@Test func onlyASimulatorWhoseGateIsGoneIsDeletedByTheNext() throws {
  let ran = try onTheStandIn(["sh", "-c", "echo worked", "{udid}"]) { state in
    try write(
      [
        "devices/gone": "onegate-a-b-2\n", "holds/onegate-a-b-2": "",
        "devices/stuck": "onegate-a-b-1\n", "holds/onegate-a-b-1": "", "stuck-stuck": "",
        "devices/ours": "onegate-polish-2026-11-29\n",
      ], in: state)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.text.contains("simulator: deleted onegate-a-b-2, which a gate that was killed left"))
  #expect(
    ran.text.contains(
      "the simulator onegate-a-b-1 is left, for the next run on one to delete: stuck"))
  #expect(ran.left.sorted() == ["onegate-a-b-1\n", "onegate-polish-2026-11-29\n"])
}

@Test func aSimulatorARunningGateHoldsIsKept() throws {
  var held: Int32 = -1
  defer { close(held) }
  let ran = try onTheStandIn(["sh", "-c", "echo worked", "{udid}"]) { state in
    try write(["devices/other": "onegate-a-b-3\n", "holds/onegate-a-b-3": ""], in: state)
    held = unsafe open("\(state)/holds/onegate-a-b-3", O_RDWR | O_CLOEXEC)
    #expect(flock(held, LOCK_EX | LOCK_NB) == 0)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.left == ["onegate-a-b-3\n"])
}
