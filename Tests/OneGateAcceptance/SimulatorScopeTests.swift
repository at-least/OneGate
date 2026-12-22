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

/// An xcrun whose simulators are files of a folder, each named by its id and holding its name, and listed as booted while
/// a file `on-<id>` is there. A file `<verb>-signals` has that verb signal the gate, once, and do no more: a create after
/// the simulator is made. A file `hangs-<verb>` has that verb never end. A file `boots-nothing` has the next bootstatus
/// answer that it is up and boot nothing.
private let standIn = """
  #!/bin/sh
  state=${0%/*}
  echo "$*" >>"$state/calls"
  [ "$1" = simctl ] || exit 0
  verb=$2
  [ ! -e "$state/hangs-$verb" ] || exec sleep 60
  signals() {
    [ -e "$state/$verb-signals" ] || return 0
    rm "$state/$verb-signals"
    kill -TERM $PPID
    sleep 20
  }
  case "$verb $3" in
    bootstatus*)
      [ ! -e "$state/boots-nothing" ] || { rm "$state/boots-nothing"; exit 0; }
      : >"$state/on-$3" ;;
    shutdown*)
      rm -f "$state/on-$3" ;;
    "list runtimes")
      echo '{"runtimes": [{"identifier": "r", "version": "27.2", "platform": "iOS", "isAvailable": true,
        "supportedDeviceTypes": [{"name": "iPhone 17 Pro", "identifier": "t"}]}]}' ;;
    "list "*)
      signals
      echo '{"devices": {"r": ['
      comma=
      for one in "$state"/devices/*; do
        [ -e "$one" ] || continue
        on=Shutdown
        [ ! -e "$state/on-${one##*/}" ] || on=Booted
        echo "$comma{\\"udid\\": \\"${one##*/}\\", \\"name\\": \\"$(cat "$one")\\",
          \\"deviceTypeIdentifier\\": \\"t\\", \\"isAvailable\\": true, \\"dataPath\\": \\"$state\\",
          \\"state\\": \\"$on\\", \\"lastUsedAt\\": \\"$(cat "$state/booted" 2>/dev/null || echo today)\\"}"
        comma=,
      done
      echo ']}}' ;;
    clone*)
      echo "$4" >"$state/devices/id-$$"
      signals
      [ ! -e "$state/no-clone" ] || { echo "remained in Creating state" >&2; exit 22; }
      echo "id-$$" ;;
    rename*)
      signals
      echo "$4" >"$state/devices/$3" ;;
    create*)
      if [ -e "$state/create-late" ]; then
        # as the service does, in a group no signal to simctl reaches
        perl -e 'setpgrp(0, 0); exec @ARGV' sh -c ': >"$2"; sleep 2; echo "$0" >"$1"' "$3" \
          "$state/devices/late" "$state/apart" &
        until [ -e "$state/apart" ]; do sleep 0.01; done
        kill -TERM $PPID
        exit 1
      fi
      echo "$3" >"$state/devices/id-$$"
      signals
      echo "id-$$" ;;
    delete*)
      signals
      [ ! -e "$state/stuck-$3" ] || { echo "stuck" >&2; exit 5; }
      rm -f "$state/on-$3"
      rm "$state/devices/$3" ;;
  esac
  """

/// A ps that lists each simulator's launchd_sim, its CPU time a second more on each look until `busy` looks are over.
private let standInForPs = """
  #!/bin/sh
  state=${0%/*}
  echo "ps" >>"$state/calls"
  looks=$(grep -c '^ps$' "$state/calls")
  busy=$(cat "$state/busy" 2>/dev/null || echo 0)
  [ "$looks" -lt "$busy" ] || looks=$busy
  for one in "$state"/devices/*; do echo "7 1 0:$looks.00 launchd_sim ${one##*/}"; done
  """

private let settled = "onegate-settled-iPhone 17 Pro 27.2"

private struct Ran {
  let end: End
  let text: String
  let log: String
  /// The names of the simulators left, the settled one apart.
  let left: [String]
}

/// Runs the words as `onegate simulator` does, or as another `place` of the test program, on the stand-in, after what is
/// planted in its folder.
private func onTheStandIn(
  _ words: [String], place: String = "simulator", plant: (String) throws -> Void = { _ in }
) throws -> Ran {
  try inRepository(["a": "a"]) { folder in
    let state = "\(folder)/state"
    try write(
      [
        "xcrun": standIn, "ps": standInForPs,
        "log": "#!/bin/sh\necho \"log $*\" >>\"${0%/*}/calls\"\ncat \"${0%/*}/macos-log\"\n",
        "macos-log": "", "calls": "", "devices/.keep": "", "holds/.keep": "",
      ], in: state)
    try FileManager.default.removeItem(atPath: "\(state)/holds/.keep")
    for program in ["xcrun", "ps", "log"] {
      try makeExecutable("\(state)/\(program)")
    }
    try plant(state)
    let path = try #require(ProcessInfo.processInfo.environment["PATH"])
    let (end, text) = try attempt(
      [try besideTheTests("interrupted-gate"), place, "\(state)/holds"] + words, in: folder,
      environment: ["PATH": "\(state):\(path)"])
    let left = try FileManager.default.contentsOfDirectory(atPath: "\(state)/devices")
      .filter { $0 != ".keep" }
      .map { try String(contentsOfFile: "\(state)/devices/\($0)", encoding: .utf8) }
      .filter { $0 != "\(settled)\n" }
    return Ran(
      end: end, text: text, log: try String(contentsOfFile: "\(state)/calls", encoding: .utf8),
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
@Test(arguments: ["list", "create", "rename", "clone", "delete", "work", "abandoned"])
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
  #expect(ran.text.contains("worked") == (at == "delete"), "\(ran.text)")
  #expect(ran.text.contains("gate: SIGTERM, sent by process "), "\(ran.text)")
  let last = try #require(ran.text.split(separator: "\n").last)
  #expect(last.hasPrefix("gate: ended by SIGTERM, exit status 143, "), "\(last)")
  #expect(last.contains(" Left: nothing it knows of."), "\(last)")
  if at == "work" {
    #expect(last.contains(" s into the program sh -c kill -TERM $PPID; sleep 20 id-"), "\(last)")
    #expect(last.contains("Deleted: the simulator onegate-repository-repository-"), "\(last)")
  }
}

/// A run's own is made by create where the settled one is not copied.
@Test func aSimulatorMadeAfterTheSignalEndedItsMakerIsDeletedToo() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["no-clone": "", "create-late": ""], in: state)
  }
  #expect(ran.end == .exited(128 + SIGTERM), "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
  #expect(
    ran.text.contains(" Deleted: the simulator onegate-repository-repository-"), "\(ran.text)")
}

/// The first run makes the one kept, waits until it is quiet, and copies it, deleting what a killed gate left half made;
/// a later run makes none and copies.
@Test func aSimulatorIsACopyOfTheSettledOneMadeOnce() throws {
  let first = try onTheStandIn(["true", "{udid}"]) { state in
    try write(["busy": "5", "devices/half": "\(settled) being made\n"], in: state)
  }
  #expect(first.end == .exited(0), "\(first.text)")
  let acts = first.log.split(separator: "\n").map {
    $0.split(separator: " ").dropFirst().first ?? $0
  }
  .filter { $0 != "list" && $0 != "simctl" }
  #expect(
    acts == ["shutdown", "delete", "create", "bootstatus"] + Array(repeating: "ps", count: 7)
      + ["shutdown", "rename", "clone", "bootstatus", "shutdown", "delete"], "\(first.log)")
  #expect(first.text.contains("quiet by then"))

  let later = try onTheStandIn(["true", "{udid}"], plant: plantASettled)
  #expect(later.end == .exited(0), "\(later.text)")
  #expect(later.log.contains("simctl clone kept onegate-repository-"))
  #expect(!later.log.contains("simctl create"))
}

private func plantASettled(in state: String) throws {
  try write(["devices/kept": "\(settled)\n", "holds-settled/\(settled)": "today"], in: state)
}

/// What a person did on it would be in every copy.
@Test func aSettledSimulatorThatAnotherBootedIsMadeAgain() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["booted": "since"], in: state)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.text.contains(
      "is not as it was left: 1 of that name, the first Shutdown, available, last booted since, and by OneGate today"
    ))
  #expect(ran.log.contains("simctl delete kept"))
  #expect(ran.log.contains("simctl create \(settled) being made"))
}

@Test func aRunWhoseSettledSimulatorIsNotCopiedHasANewOneAndSaysSo() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["no-clone": ""], in: state)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.text.contains("is not copied, so it is tried once more: remained in Creating state"))
  #expect(ran.text.contains("this run has a new one, slow for its first minutes"))
  #expect(ran.log.contains("simctl create onegate-repository-"))
  #expect(ran.log.contains("simctl delete kept"))
  #expect(ran.left.isEmpty)
}

/// `simctl bootstatus -b` once answered that a new one was up, which simctl then held as off: the work is given one
/// that simctl lists as booted, and the run is refused, naming what simctl listed.
@Test func aSimulatorBootstatusAnsweredForButListedOffIsNotGivenToTheWork() throws {
  // the stand-in's folder is the first of the PATH
  let work = "test -e \"${PATH%%:*}/on-$0\" || { echo given off; exit 9; }"
  let ran = try onTheStandIn(["sh", "-c", work, "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["boots-nothing": ""], in: state)
  }
  let said = /simctl bootstatus -b answered that id-[0-9]+ is up, and simctl lists it as Shutdown/
  #expect(ran.text.contains(said), "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
  #expect(ran.end != .exited(0), "\(ran.text)")
  #expect(!ran.text.contains("given off"), "\(ran.text)")
}

/// One the work leaves off, or that went off in it, is said once the work has ended, as what failed in the work may be that.
@Test func aSimulatorTheWorkEndedWithOffIsSaid() throws {
  let ran = try onTheStandIn(["sh", "-c", "rm \"${PATH%%:*}/on-$0\"", "{udid}"])
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(
    ran.text.contains(
      /simulator: onegate-repository-repository-[0-9A-F]+ was Shutdown when the work ended/),
    "\(ran.text)")
}

/// Of another device or iOS too, which no later run may ask for.
@Test func aSimulatorLeftHalfMadeIsDeletedByTheNextRunOfAnyDevice() throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { state in
    try plantASettled(in: state)
    try write(["devices/half": "onegate-settled-iPad Air 18.4 being made\n"], in: state)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
}

/// After a signal only the cleanup's programs start: none that makes, copies or boots one.
@Test(arguments: ["list", "create", "rename", "clone"])
func nothingIsMadeOrBootedAfterASignal(at: String) throws {
  let ran = try onTheStandIn(["true", "{udid}"]) { try write(["\(at)-signals": ""], in: $0) }
  let acts = ran.log.split(separator: "\n").map(String.init)
  let signalled = try #require(
    acts.firstIndex { $0.hasPrefix("simctl \(at == "list" ? "list devices" : at)") })
  let after = acts[(signalled + 1)...].filter { act in
    ["create", "clone", "bootstatus", "rename"].contains { act.hasPrefix("simctl \($0)") }
  }
  #expect(after.isEmpty, "\(ran.log)")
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
    // its reader wanted no more
    #expect(!text.contains("gate: SIGPIPE, "), "\(text)")
    #expect(text.contains("gate: ended by SIGPIPE, exit status 141, "), "\(text)")
    #expect(try FileManager.default.contentsOfDirectory(atPath: "\(state)/devices") == [".keep"])
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
}

/// Apple's service stands still behind a question for a permission that waits on the Mac's screen, and starting it anew
/// does not help: what hangs then names the question, and one that was answered is none,
/// nor is one whose tccd has ended.
@Test func aSimctlThatHangsNamesTheQuestionThatWaitsOnTheScreen() throws {
  func asked(_ id: String, _ program: String, by tccd: String = "1") -> String {
    "2026-12-22 12:18:59.298 Df tccd[\(tccd):a] [com.apple.TCC:access] AUTHREQ_PROMPTING: msgID=9.\(id), "
      + "service=kTCCServiceSystemPolicyRemovableVolumes, subject=Sub:{\(program)}Resp:{TCCDProcess: pid=7}, \n"
  }
  let answered =
    "2026-12-22 12:19:01.100 Df tccd[1:a] [com.apple.TCC:access] AUTHREQ_RESULT: msgID=9.1, authValue=2, \n"
  func said(of log: String) throws -> String {
    try onTheStandIn(["onegate-a-b-1"], place: "deletes-simulator") {
      try write(
        ["devices/stuck": "onegate-a-b-1\n", "hangs-delete": "", "macos-log": log], in: $0)
    }.text
  }
  let waits = try said(
    of: asked("1", "com.example.first") + answered + asked("12", "com.example.runner"))
  #expect(
    waits.contains(
      "macOS asks on this Mac's screen, since 2026-12-22 12:18:59.298 whether com.example.runner may have "
        + "kTCCServiceSystemPolicyRemovableVolumes, and its log tells of no answer"), "\(waits)")
  #expect(waits.contains("launchctl kickstart -k "), "\(waits)")
  let unread = try onTheStandIn(["onegate-a-b-1"], place: "deletes-simulator") {
    try write(["devices/stuck": "onegate-a-b-1\n", "hangs-delete": ""], in: $0)
    try FileManager.default.removeItem(atPath: "\($0)/macos-log")
  }.text
  #expect(unread.contains("is not known, as its log was not read: "), "\(unread)")
  let none = try said(
    of: asked("1", "com.example.first") + answered
      + asked("2", "com.example.gone", by: "2147483000"))
  #expect(
    none.contains("macOS's log tells of no question that waits on this Mac's screen"), "\(none)")
}

/// A service stuck over one simulator answers neither its shutdown nor its deletion: the gate does not hold the Mac's
/// turn for tries that each wait anew.
@Test func aDeletionThatIsNeverAnsweredIsGivenUpInSecondsAndSaid() throws {
  let began = ContinuousClock.now
  let ran = try onTheStandIn(["onegate-a-b-1"], place: "deletes-simulator") {
    try write(
      ["devices/stuck": "onegate-a-b-1\n", "hangs-shutdown": "", "hangs-delete": ""], in: $0)
  }
  #expect(ran.end == .exited(1), "\(ran.text)")
  #expect(
    ran.text.contains("simulator: try 1 of 6 to delete onegate-a-b-1 failed: "), "\(ran.text)")
  #expect(ran.text.contains("no further try is made, as 1 took "), "\(ran.text)")
  // its shutdown hangs and its deletion, for one cause, which macOS's log since the Mac's start is read for once
  #expect(ran.log.split(separator: "\n").count { $0.hasPrefix("log show --last boot ") } == 1)
  #expect(
    ran.text.contains("simulator: reads macOS's log for a question that waits"), "\(ran.text)")
  #expect(ran.left == ["onegate-a-b-1\n"])
  #expect(ContinuousClock.now - began < .seconds(30))
}

@Test func aSimulatorWhoseShutdownIsNeverAnsweredIsDeletedAllTheSame() throws {
  let ran = try onTheStandIn(["onegate-a-b-1"], place: "deletes-simulator") {
    try write(["devices/stuck": "onegate-a-b-1\n", "hangs-shutdown": ""], in: $0)
  }
  #expect(ran.end == .exited(0), "\(ran.text)")
  #expect(ran.left.isEmpty, "\(ran.text)")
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
