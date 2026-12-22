import Testing

@testable import OneGate

/// The gates of both programs count, and what starts one, names one or reads for one does not: a run that nobody watches
/// is the line of the gate it started.
@Test func theGatesThatRunAreToldFromTheMachinesProcesses() {
  let processes = """
        1 /sbin/init
      712 /home/a/.local/bin/onegate test --all --note
      713 onegate reads --give-way
      714 Gate/.build/debug/gate test
      715 /home/a/.local/bin/onegate test-main /home/a/projects --tell x --alert y
      716 /home/a/.local/bin/onegate running
      717 bash -c onegate test
      718 strace -f /home/a/.local/bin/onegate test --all
      719 /home/a/.local/bin/onegate testing
      720 vi Gate/.build/debug/gate test
      721 /home/a/.local/bin/onegate test
      722 /home/a/.local/bin/onegate test --all --note --unattended
      723 /home/a/.local/bin/onegate test --all --note
    """
  #expect(
    gatesRunning(among: processes) == [
      "712 /home/a/.local/bin/onegate test --all --note", "713 onegate reads --give-way",
      "714 Gate/.build/debug/gate test", "721 /home/a/.local/bin/onegate test",
      "723 /home/a/.local/bin/onegate test --all --note",
    ])
}
