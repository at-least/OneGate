import Foundation

// What a step sees of how the container of a whole run was started: its variables, its limits and its rights. It stands
// here, as the pass such a run gives serves the steps outside it too, so a change of it is counted as one of the steps'
// own (TableOfCounts.swift, which names what of a container's start is not here).

/// The variables that a run in the container `name` is started with. `told` are those by which the program that started the
/// run tells it of that run alone, as the files of its home folder that it is to write to, which no step sees
/// (`variablesOfOneGate`).
package func variablesOfARun(in name: String, home: String, told: [String: String]) -> [String:
  String]
{
  var variables = ["HOME": home, "USER": "gate", insideVariable: name, "LANG": "C.UTF-8"]
  // what tells a program that no person is there to answer it
  for variable in ["CI", "GITHUB_ACTIONS"] {
    variables[variable] = environmentOfTheGate[variable]
  }
  return variables.merging(told) { $1 }
}

/// The same in a container booted by systemd, where a unit has the manager's environment, not the container's: what the
/// image sets (`set`, each `NAME=value`) is given it, and the PATH, which docker sets where the image does not. What
/// `variablesOfARun` sets stands.
package func variablesOfABootedRun(
  _ variables: [String: String], runtime: String, setByTheImage set: [String], path: String
) -> [String: String] {
  var variables = variables
  variables["XDG_RUNTIME_DIR"] = runtime
  for line in set {
    let halves = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
    if halves.count == 2, variables[String(halves[0])] == nil {
      variables[String(halves[0])] = String(halves[1])
    }
  }
  variables["PATH"] = path
  return variables
}

/// The files a run's processes may hold open in the container, as a build of many targets opens more than docker's
/// default.
private let openFilesOfARun = 65536

/// Docker's words for what a run may take. `memory` is this session's limit, as docker starts the container outside the
/// session, whose limit would hold it no more.
package func limitsOfARun(memory: Int?) -> [String] {
  [
    // tests that open many databases at once need more than docker's own
    "--ulimit", "nofile=\(openFilesOfARun):\(openFilesOfARun)",
    // a child that a test crashes on purpose would leave its core in the checkout where the machine's kernel.core_pattern
    // names a file, as docker gives a container no limit; the hard one too, which no process of a user's raises
    "--ulimit", "core=0:0",
    // memory is taken from it before the work of a person or an agent on the machine; under the kernel's highest,
    // 1000, as systemd adds to it for the units it starts, and a step may mark one to go before others
    "--oom-score-adj", "500",
  ] + (memory.map { ["--memory", "\($0)", "--memory-swap", "\($0)"] } ?? [])
}

/// The property of the unit a run is in a booted container, where the manager's own limit would hold it.
package let limitOfAUnitsFiles = "LimitNOFILE=\(openFilesOfARun)"

/// Docker's words for the rights a container has that is booted by systemd.
package let rightsOfABootedContainer = [
  "--cap-add", "SYS_ADMIN", "--security-opt", "seccomp=unconfined", "--security-opt",
  "apparmor=unconfined", "--security-opt", "systempaths=unconfined", "--security-opt",
  "writable-cgroups=true",
]

/// The cgroup this process stands in, as version 2 names it, and where its files are; nil where the system has none.
func folderOfTheCgroup(
  ofProcess listed: String = "/proc/self/cgroup", in cgroups: String = cgroupsFolder
) throws -> String? {
  try textIfThere(ofFile: listed)?.split(separator: "\n").first { $0.hasPrefix("0::") }
    .map { cgroups + $0.dropFirst(3) }
}

package let cgroupsFolder = "/sys/fs/cgroup"

/// The memory this process's cgroup may take, in bytes, as the lowest limit of it and those it is in; nil where none has
/// one. A limit that is there and cannot be read is an error, as a container begun without it would take the memory of the
/// whole machine.
package func memoryLimit(
  ofProcess listed: String = "/proc/self/cgroup", in cgroups: String = cgroupsFolder
) throws -> Int? {
  guard var group = try folderOfTheCgroup(ofProcess: listed, in: cgroups) else { return nil }
  var limits: [Int] = []
  while group.hasPrefix("\(cgroups)/"), group != "\(cgroups)/" {
    let file = "\(group)/memory.max"
    // a cgroup whose memory is not controlled has none
    if let said = try textIfThere(ofFile: file)?.trimmingCharacters(in: .whitespacesAndNewlines),
      said != "max"
    {
      guard let bytes = Int(said) else {
        throw Refused(
          "\(file) holds \(said), which is neither max nor a number of bytes, so the memory this session may take is not "
            + "known, and nothing begins without that limit: look at the cgroup, which systemctl --user status names"
        )
      }
      limits.append(bytes)
    }
    group = folderHolding(group)
  }
  return limits.min()
}
