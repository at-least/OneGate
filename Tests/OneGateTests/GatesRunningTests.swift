import Testing

@testable import OneGate

/// What starts a gate, another program's test, names one or reads for one is none: a run that nobody watches
/// is the line of the gate it started. The gates of a repository that moved are the other program's, and count alike.
@Test func theGatesThatRunAreToldFromTheMachinesProcesses() {
  let processes = """
        1 /sbin/init
      712 /home/a/.local/bin/onegate test --all --note
      713 onegate reads --give-way
      714 swift test
      715 /home/a/.local/bin/onegate test-main /home/a/projects --tell x --alert y
      716 /home/a/.local/bin/onegate running
      717 bash -c onegate test
      718 strace -f /home/a/.local/bin/onegate test --all
      719 /home/a/.local/bin/onegate testing
      720 vi /home/a/.local/bin/onegate test
      721 /home/a/.local/bin/onegate test
      722 /home/a/.local/bin/onegate test --all --note --unattended
      723 /home/a/.local/bin/onegate test --all --note
      724 /home/a/.local/bin/one-gate test --all
      725 one-gate reads
      726 /home/a/.local/bin/one-gate test --all --note --unattended
      727 /home/a/.local/bin/one-gate test-main /home/a/projects
      728 bash -c one-gate test
      729 /home/a/.local/bin/not-one-gate test
      730 /home/a/one-gate/run test
    """
  #expect(
    gatesRunning(among: processes) == [
      "712 /home/a/.local/bin/onegate test --all --note", "713 onegate reads --give-way",
      "721 /home/a/.local/bin/onegate test",
      "723 /home/a/.local/bin/onegate test --all --note",
      "724 /home/a/.local/bin/one-gate test --all", "725 one-gate reads",
    ])
}
