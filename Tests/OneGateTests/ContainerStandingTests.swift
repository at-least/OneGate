import Testing

@testable import OneGate

/// The words docker is given, by the cgroup driver it answers.
@Test func aContainerStandsInItsUsersSliceWhereDockersDriverTakesOne() {
  let standing = standingOfAContainer(cgroupDriver: "systemd", user: 1234)
  #expect(standing.words == ["--cgroup-parent", "user-1234.slice", "--cpu-shares", "50"])
  #expect(standing.said.contains("the container stands in user-1234.slice"), "\(standing.said)")
}

/// Another driver takes a slice's name for the path of a cgroup and makes one of that name, outside the slice where the
/// user's work stands: so none is named, and the run says why.
@Test(arguments: [
  ("cgroupfs", "is cgroupfs,"), ("none", "is none,"), ("", "is one it does not name,"),
])
func aContainerWhoseDriverTakesNoSliceIsSaidNotToBeWeighed(driver: String, named: String) {
  let standing = standingOfAContainer(cgroupDriver: driver, user: 1234)
  #expect(standing.words == ["--cpu-shares", "256"])
  #expect(
    standing.said.contains("is not weighed against this user's other work"), "\(standing.said)")
  #expect(standing.said.contains("docker's cgroup driver \(named)"), "\(standing.said)")
}
