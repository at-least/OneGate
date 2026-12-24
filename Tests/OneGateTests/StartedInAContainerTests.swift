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
