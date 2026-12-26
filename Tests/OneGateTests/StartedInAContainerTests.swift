import OneGateFixtures
import Testing

@testable import OneGateSteps

@Test func aBootedRunHasWhatTheImageSetsButWhereTheRunSetsItItself() {
  let run = variablesOfARun(in: "gate-1", home: "/home/a", told: [placeVariable: "/home/a/place"])
  #expect(run["HOME"] == "/home/a")
  #expect(run[insideVariable] == "gate-1")
  #expect(run[placeVariable] == "/home/a/place")
  let booted = variablesOfABootedRun(
    run, runtime: "/run/user/1", setByTheImage: ["HOME=/root", "A=b=c", "EMPTY=", "PATH=/image"],
    path: "/usr/bin")
  let more = ["XDG_RUNTIME_DIR": "/run/user/1", "A": "b=c", "EMPTY": "", "PATH": "/usr/bin"]
  #expect(booted == run.merging(more) { $1 })
}

/// Docker starts the container outside this session, whose limit would hold it no more.
@Test func aRunIsHeldToTheMemoryOfTheSessionThatStartsIt() {
  #expect(limitsOfARun(memory: 5).suffix(4) == ["--memory", "5", "--memory-swap", "5"])
  #expect(!limitsOfARun(memory: nil).contains("--memory"))
}

/// Docker gives a container no limit of a core, and the file would be a new one of the checkout, for which a run whose every
/// step passed is refused.
@Test func aProgramThatCrashesInARunLeavesNoCore() {
  let words = limitsOfARun(memory: nil)
  #expect(zip(words, words.dropFirst()).contains { $0 == ("--ulimit", "core=0:0") }, "\(words)")
}

/// The limits of a cgroup /a/b/c and those it is in, as the files of a folder of the test's, by which the process stands in
/// it.
private func memoryLimit(_ limits: [String: String], listed: String = "0::/a/b/c\n") throws -> Int?
{
  try inFolder { folder in
    try write(["cgroup": listed], in: folder)
    for (group, limit) in limits { try write(["\(group)/memory.max": limit], in: folder) }
    return try memoryLimit(ofProcess: "\(folder)/cgroup", in: folder)
  }
}

@Test func theMemoryARunMayTakeIsTheLowestLimitOfTheGroupsItIsIn() throws {
  #expect(try memoryLimit(["a": "30\n", "a/b": "max\n", "a/b/c": "40\n"]) == 30)
  #expect(try memoryLimit(["a/b/c": "max\n"]) == nil)
  #expect(try memoryLimit([:]) == nil)
  #expect(try memoryLimit([".": "5\n"], listed: "0::/\n") == nil)
  // of version 1 alone, and of a system with none
  #expect(try memoryLimit(["a": "30\n"], listed: "4:memory:/a\n") == nil)
  #expect(try inFolder { try memoryLimit(ofProcess: "\($0)/cgroup", in: $0) } == nil)
}

/// A container begun without it would take the memory of the whole machine, unsaid.
@Test func aMemoryLimitThatIsThereAndIsNotReadIsRefused() throws {
  // a folder in the file's place, which the system reads for nobody
  let refused = #expect(throws: NotRead.self) {
    try memoryLimit(["a": "30\n", "a/b/memory.max": "a folder"])
  }
  #expect(refused?.path.hasSuffix("/a/b/memory.max") == true, "\(String(describing: refused))")
  let unknown = #expect(throws: Refused.self) { try memoryLimit(["a": "many\n"]) }
  #expect(unknown?.description.contains("/a/memory.max holds many, ") == true)
}
