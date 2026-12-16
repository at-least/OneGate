import Foundation

/// The file that says which system and packages every step of the repository's gate runs on Linux with, beside Swift.
let containerFile = "\(gateFolder)/Dockerfile"

/// Set inside the container to what it runs for, so that the gate there runs the steps itself.
let insideVariable = "ONEGATE_CONTAINER"

var isInTheContainer: Bool { environmentOfTheGate[insideVariable] != nil }

private let ownerLabel = "onegate.gate"

/// How long a run in the container may take before it is ended as hung.
private let containerBound = 6 * 3600

private var containersFolder: String { "\(NSHomeDirectory())/.cache/onegate/containers" }

/// Runs `gate test --all` with `words` in a container made for this run alone from the repository's `containerFile`, and
/// answers how it ended, its container gone, the system and the Swift it ran on, and its times, the image's among them. So a package the repository does not name is missing in every full run,
/// whatever the machine has.
///
/// It holds a copy of the checkout's files as they are, with the history of its clone and origin's branches, and nothing
/// else of the machine: no file of the home folder, no key, no service. Both stand at the paths they have on the machine,
/// so a path printed there is one here. What it downloads of Swift packages and what a failed step printed stay on the
/// machine. A pass is recorded in this clone, as that of a run on the machine is.
func runInAContainer(
  _ words: [String], repository: Repository, names: [String], say: @escaping (Line) -> Void
) throws -> (status: Int32, on: String, times: RunTimes?) {
  let began = ContinuousClock.now
  let (tree, untrusted) = try repository.writeTree()
  if let untrusted {
    throw Refused("a full run is of files git can hold, and \(untrusted)")
  }
  guard FileManager.default.fileExists(atPath: "\(repository.root)/\(containerFile)") else {
    throw Refused(missingContainerFile(swift: try toolchain()))
  }
  try passing(
    ["docker", "version", "--format", "{{.Server.Version}}"],
    fix:
      "docker does not answer, so no container is made and no step ran: install and start it, and where it refuses "
      + "this user, this user needs to be in the group docker")
  try removeWhatEndedRunsLeft(say: say)
  let name = "gate-\(getpid())-\(UUID().uuidString.prefix(8).lowercased())"
  let folder = "\(containersFolder)/\(name)"
  defer { removeRunsFolder(folder, say: say) }
  let inside = try Inside(of: repository, tree: tree, in: folder)
  // its container is gone by then, as what is deferred last is done first
  defer { if let made = imageMade(in: folder) { removeImage(made) } }
  let building = ContinuousClock.now
  // it goes where no program failed; rmdir takes none that holds a file
  defer { _ = unsafe rmdir(inside.failures) }
  let image = try during("the build of the container's image") {
    try builtImage(of: inside.checkout, in: folder, say: say)
  }
  let imageStep = RunTimes.Step(
    name: "\(ofTheGateItself)image", seconds: seconds(since: building), passed: true)
  // the Swift the steps are built with, which may be another than this machine's
  let on = try toolchain(printedBy: ["docker", "run", "--rm", image, "swift", "--version"])
  let wanted = entry(of: names, on: on)
  let record = try repository.recordFile(of: tree)
  if try passRecorded(in: record, for: wanted) != nil {
    say(
      .passed(
        "gate: \(names.joined(separator: " ")) already passed on \(on) for the tree \(tree), so nothing ran: delete "
          + "\(record) to run them again"))
    return (0, on, nil)
  }
  try inside.writeUsers(of: image)
  try inside.fetchPackagesReadWithAKey(say: say)
  let asked = try ContainerLabels(of: image, repository: repository)
  // ended docker's way, as ending docker run ends nothing in the container when it is killed
  defer { removeContainer(name) }
  say(
    .passed(
      "gate: every step runs in a container of its own, \(name), made from \(containerFile) and gone once it ends"
        + (memoryLimit().map { "; it has \(gigabytes($0)) of memory, as this session has" } ?? "")
        + (asked.boots ? "; it is booted by systemd, with the rights that needs" : "")
        + (asked.reads.isEmpty
          ? "" : "; it reads this machine's \(asked.reads.joined(separator: " "))")
    ))
  let end = try during("the run in the container \(name)", inside: inside.place) {
    let running = try started(
      ["\(NSHomeDirectory())/.local/bin/gate", "test", "--all"] + words, in: name, of: image,
      inside: inside, asked: asked, repository: repository)
    // the wait sees a signal that comes after the start alone, and nothing in the container saw one from before it
    try refuseIfInterrupted()
    return try running.wait(stoppingAfter: containerBound)
  }
  let copy = try Repository(holding: inside.checkout)
  var times = RunTimes.read(
    (try? String(contentsOfFile: try RunTimes.file(in: copy), encoding: .utf8)) ?? ""
  ).last
  times?.steps.insert(imageStep, at: 0)
  times?.seconds = seconds(since: began)
  guard end == .exited(0) else {
    if case .exited(let status) = end { return (status, on, times) }
    throw Refused("the container \(name) ended with \(end)")
  }
  guard let line = try passRecorded(in: try copy.recordFile(of: tree), for: wanted) else {
    throw Refused(
      "the run in the container passed, and it recorded no pass of \(wanted) for the tree \(tree): its lines above say why"
    )
  }
  try add(line, toRecord: record)
  tellOfTheRecord("every part, for the tree \(tree)")
  say(.passed("gate: recorded for the tree \(tree) in this clone too"))
  return (0, on, times)
}

func missingContainerFile(swift on: String) -> String {
  let version = on.components(separatedBy: "Swift ").last ?? ""
  return """
    \(containerFile) is not there, and gate test --all runs every step on Linux in a container made from it: write it, \
    with each Debian package a step needs beside Swift, as
    FROM swift:\(version)-trixie
    RUN apt-get update -q && apt-get install -qy --no-install-recommends curl python3 && rm -rf /var/lib/apt/lists/*
    """
}

/// Docker makes a container whose `docker run` a signal ended all the same, a moment after a removal that came too soon:
/// so after a signal it is asked until it had one to remove, for some seconds, as it may have been asked for none.
private func removeContainer(_ name: String) {
  let limit = ContinuousClock.now + .seconds(5)
  while true {
    let said = try? attempt(["docker", "rm", "--force", "--volumes", name]).text
    // it prints the name of what it removed, and else an error
    if said?.split(separator: "\n").contains(name[...]) == true {
      tellOfTheEnd(deleted: "the container \(name)")
      return
    }
    if !isInterrupted { return }
    if ContinuousClock.now > limit { break }
    usleep(200_000)
  }
  // one that never came to be is none left
  let seen = try? attempt(["docker", "container", "inspect", name])
  if seen?.text.contains("No such container") != true {
    tellOfTheEnd(
      left: "the container \(name), or docker does not answer: docker rm --force --volumes \(name)")
  }
}

private func removeImage(_ image: String) {
  func removed() -> (end: End, text: String)? { try? attempt(["docker", "rmi", image]) }
  // a signal that comes while it is removed ends that try alone
  let end = removed() ?? removed()
  if end?.end == .exited(0) || end?.text.contains("No such image") == true {
    tellOfTheEnd(deleted: "the image \(image)")
  } else {
    tellOfTheEnd(left: "the image \(image): docker rmi \(image)")
  }
}

/// Where docker writes the id of the image it made, so that a signal at any moment after leaves it known.
private func imageFile(in folder: String) -> String { "\(folder)/image" }

private func imageMade(in folder: String) -> String? {
  (try? String(contentsOfFile: imageFile(in: folder), encoding: .utf8))?
    .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// What `containerFile` asks of the machine beside its packages, each by a LABEL of it.
private struct ContainerLabels {
  /// The container is booted by its own systemd, as a step that starts units of systemd needs. It then has the rights
  /// systemd needs, which are near the machine's own: for the repository's own code alone.
  static let bootsLabel = "onegate.boots"
  /// Files and folders of the checkout that git ignores, as the repository may not hold them, for the steps to read.
  static let readsLabel = "onegate.reads"

  let boots: Bool
  let reads: [String]

  init(of image: String, repository: Repository) throws {
    func label(_ name: String) throws -> String {
      try answer([
        "docker", "image", "inspect", "--format", "{{index .Config.Labels \"\(name)\"}}", image,
      ])
    }
    let said = try label(Self.bootsLabel)
    guard ["", "systemd"].contains(said) else {
      throw Refused(
        "\(containerFile) has LABEL \(Self.bootsLabel)=\(said): write systemd, or take the line out"
      )
    }
    boots = said == "systemd"
    reads = try label(Self.readsLabel).split(separator: " ").map(String.init)
    try refuseReadsTheCheckoutLacks(reads, repository: repository)
  }
}

func refuseReadsTheCheckoutLacks(_ paths: [String], repository: Repository) throws {
  for path in paths {
    let place = "\(containerFile) has \(path) in LABEL \(ContainerLabels.readsLabel)"
    guard !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else {
      throw Refused(
        "\(place), which is no path from the repository's root: write it as git has it, as data/rom.bin"
      )
    }
    guard FileManager.default.fileExists(atPath: "\(repository.root)/\(path)") else {
      throw Refused("\(place), and \(repository.root)/\(path) is not there: put it there")
    }
    // <the file that ignores it>:<its line>:<its pattern><a tab><the path>
    let (end, said) = try attempt(git(["check-ignore", "--verbose", path]), in: repository.root)
    if end == .exited(1) {
      throw Refused(
        "\(place), and git does not ignore it, so the container has it already: take it out")
    }
    guard end == .exited(0) else {
      throw Refused("\(place), and git cannot tell whether it ignores it: \(said)")
    }
    let file = said.prefix { $0 != ":" }
    guard file.split(separator: "/").last == ".gitignore", !file.hasPrefix("/") else {
      throw Refused(
        "\(place), and \(file) alone ignores it, which the container does not have, so it would be a file of the "
          + "repository there: name it in the repository's .gitignore")
    }
  }
}

/// The units a Debian boots with that a container has no use for: they would set the kernel it shares with the machine,
/// wait for devices that are not there, or put /tmp in memory, over a checkout that stands there and for a run to fill.
private let unitsOfAMachine = [
  "systemd-sysctl.service", "systemd-modules-load.service", "systemd-udevd.service",
  "systemd-udev-trigger.service", "systemd-binfmt.service", "systemd-remount-fs.service",
  "systemd-firstboot.service", "systemd-timesyncd.service", "sys-kernel-debug.mount",
  "sys-kernel-tracing.mount", "sys-kernel-config.mount", "sys-fs-fuse-connections.mount",
  "dev-hugepages.mount", "dev-mqueue.mount", "tmp.mount", "console-getty.service", "getty.target",
  "apt-daily.timer", "apt-daily-upgrade.timer",
]

/// Starts `program` in a new container `name` of `image`, its output this process's.
private func started(
  _ program: [String], in name: String, of image: String, inside: Inside, asked: ContainerLabels,
  repository: Repository
) throws -> Running {
  let home = NSHomeDirectory()
  let user = "\(getuid()):\(getgid())"
  var variables = [
    "HOME": home, "USER": "gate", insideVariable: name, "LANG": "C.UTF-8",
    placeVariable: "\(home)/\(Inside.placeInHome)",
  ]
  // what tells a program that no person is there to answer it
  for variable in ["CI", "GITHUB_ACTIONS"] {
    variables[variable] = environmentOfTheGate[variable]
  }
  var volumes = [
    "\(inside.home):\(home)", "\(inside.checkout):\(repository.root)",
    "\(inside.failures):\(inside.failures)",
    "\(inside.downloads):\(home)/.cache/org.swift.swiftpm",
    "\(inside.passwd):/etc/passwd:ro", "\(inside.group):/etc/group:ro",
  ]
  for path in asked.reads {
    try inside.makePlace(for: path, like: repository)
    volumes.append("\(repository.root)/\(path):\(repository.root)/\(path):ro")
  }
  let run =
    [
      "docker", "run", "--name", name, "--label", "\(ownerLabel)=\(getpid())",
      // tests that open many databases at once need more than docker's own
      "--ulimit", "nofile=65536:65536",
      // the work of a person or an agent on the machine goes before it, and memory is taken from it first; under the
      // kernel's highest, 1000, as systemd adds to it for the units it starts, and a step may mark one to go before others
      "--cpu-shares", "256", "--oom-score-adj", "500",
    ]
    // docker starts it outside this session, whose limit would hold it no more
    + (memoryLimit().map { ["--memory", "\($0)", "--memory-swap", "\($0)"] } ?? [])
    + volumes.flatMap { ["--volume", $0] }
  if !asked.boots {
    return try Running(
      starting: run + ["--init", "--user", user, "--workdir", repository.root]
        + variables.sorted { $0.key < $1.key }.flatMap { ["--env", "\($0.key)=\($0.value)"] }
        + [image] + program,
      // the gate in it gives its own programs as long as any has, kills them, and cleans up
      endingWithin: 3 * groupEndSeconds)
  }
  _ = try answer(
    run + [
      "--detach", "--cgroupns", "private", "--tmpfs", "/run", "--tmpfs", "/run/lock",
      "--env", "container=docker", "--cap-add", "SYS_ADMIN",
      "--security-opt", "seccomp=unconfined", "--security-opt", "apparmor=unconfined",
      "--security-opt", "systempaths=unconfined", "--security-opt", "writable-cgroups=true",
      image, "/sbin/init",
    ] + unitsOfAMachine.map { "systemd.mask=\($0)" })
  let runtime = "/run/user/\(getuid())"
  // the user's own manager, with no login: what a step starts by systemd-run --user is its child
  let manager = ["docker", "exec", name, "systemctl", "start", "user@\(getuid()).service"]
  let limit = ContinuousClock.now + .seconds(60)
  while true {
    let (end, said) = try attempt(manager)
    if end == .exited(0) { break }
    if ContinuousClock.now > limit {
      throw Refused(
        "the container's systemd did not start in 60 s: \(said)\n\(containerFile) has LABEL "
          + "\(ContainerLabels.bootsLabel)=systemd, so it installs systemd, systemd-sysv and dbus-user-session"
      )
    }
    usleep(200_000)
    try refuseIfInterrupted()
  }
  variables["XDG_RUNTIME_DIR"] = runtime
  // a unit has the manager's environment, not the container's: what the image sets is given it, and the PATH, which
  // docker sets where the image does not; what is set above stands
  let set = try answer(["docker", "image", "inspect", "--format", "{{json .Config.Env}}", image])
  for line in try JSONDecoder().decode([String]?.self, from: Data(set.utf8)) ?? [] {
    let halves = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
    if halves.count == 2, variables[String(halves[0])] == nil {
      variables[String(halves[0])] = String(halves[1])
    }
  }
  variables["PATH"] = try answer(["docker", "exec", name, "printenv", "PATH"])
  // a program docker starts stands in the machine's init.scope, out of which the user's systemd may move nothing: so the
  // gate is a service of the user's manager. env finds the program on the PATH given here, as systemd-run goes by its own
  return try Running(
    [
      "docker", "exec", "--user", user, "--env", "XDG_RUNTIME_DIR=\(runtime)", name, "systemd-run",
      "--user", "--quiet", "--pipe", "--wait", "--collect", "--expand-environment=no",
      "--property", "LimitNOFILE=65536", "--working-directory", repository.root,
    ] + variables.sorted { $0.key < $1.key }.map { "--setenv=\($0.key)=\($0.value)" }
      + ["--", "env"] + program)
}

/// What the container of one run holds of the machine, in a folder of that run's own.
private struct Inside {
  let home: String
  let checkout: String
  /// This repository's alone, as another's may be of a private package.
  let downloads: String
  let failures: String
  /// Where the gate in the container says what it is doing.
  static let placeInHome = ".cache/onegate/place"
  var place: String { "\(home)/\(Self.placeInHome)" }
  let passwd: String
  let group: String

  /// Copies the clone, its files as `tree` has them.
  init(of repository: Repository, tree: String, in folder: String) throws {
    let real = NSHomeDirectory()
    home = "\(folder)/home"
    checkout = "\(folder)/checkout"
    downloads = try repository.recordFile(of: "packages")
    failures = failuresKept(ofContainer: (folder as NSString).lastPathComponent)
    passwd = "\(folder)/passwd"
    group = "\(folder)/group"
    // docker makes a folder to mount at that is not there, as root, which this user could not delete after
    var folders = [
      "\(home)/.local/bin", "\(home)/.cache/org.swift.swiftpm", "\(home)/.cache/onegate/failures",
      downloads, failures,
    ]
    if repository.root.hasPrefix("\(real)/") {
      folders.append(home + repository.root.dropFirst(real.count))
    }
    for folder in folders {
      try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }
    // objects of its own: linked ones would let a step write into this clone's
    try run(
      git(["clone", "--quiet", "--no-hardlinks", "--no-checkout", repository.root, checkout]))
    func inCopy(_ words: [String]) throws { _ = try answer(git(words), in: checkout) }
    try inCopy([
      "fetch", "--quiet", "--prune", "origin", "+refs/remotes/origin/*:refs/remotes/origin/*",
      "+refs/notes/*:refs/notes/*",
    ])
    if let commit = repository.commit("HEAD") {
      try inCopy(["update-ref", "--no-deref", "HEAD", commit])
    }
    try inCopy(["read-tree", "--reset", "-u", tree])
    if let origin = try? answer(git(["remote", "get-url", "origin"]), in: repository.root) {
      try inCopy(["remote", "set-url", "origin", origin])
    }
    let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appending(path: "bin/gate").path
    try FileManager.default.copyItem(atPath: script, toPath: "\(home)/.local/bin/gate")
  }

  /// The image's own users and groups with this one, by whose number the files are owned: git and ssh refuse a user
  /// with no name. It has no password, said here, as PAM would look for one in /etc/shadow and refuse it a session.
  func writeUsers(of image: String) throws {
    for (file, name, line) in [
      (passwd, "passwd", "gate:*:\(getuid()):\(getgid())::\(NSHomeDirectory()):/bin/bash"),
      (group, "group", "gate:*:\(getgid()):"),
    ] {
      let own = try answer(["docker", "run", "--rm", "--entrypoint", "cat", image, "/etc/\(name)"])
      let number = name == "passwd" ? "\(getuid())" : "\(getgid())"
      let others = own.split(separator: "\n").filter {
        let fields = $0.split(separator: ":", omittingEmptySubsequences: false)
        return fields.count < 3 || fields[2] != number
      }
      try (others.joined(separator: "\n") + "\n\(line)\n").write(
        toFile: file, atomically: true, encoding: .utf8)
    }
  }

  /// A package whose address is ssh's needs a key, and none goes into the container: it is fetched here, by each
  /// `Package.resolved` that names one, and SwiftPM there goes by what was fetched where the address refuses it.
  func fetchPackagesReadWithAKey(say: (Line) -> Void) throws {
    for pins in try files(under: ["."], endingIn: "Package.resolved", repository: checkout) {
      let text = try String(contentsOfFile: "\(checkout)/\(pins)", encoding: .utf8)
      let package = (pins as NSString).deletingLastPathComponent
      guard text.contains("\"git@") || text.contains("\"ssh://"),
        FileManager.default.fileExists(atPath: "\(checkout)/\(package)/Package.swift")
      else { continue }
      let scratch = "\(checkout)-packages"
      defer { try? FileManager.default.removeItem(atPath: scratch) }
      try passing(
        [
          "swift", "package", "--package-path", "\(checkout)/\(package)", "--cache-path", downloads,
          "--scratch-path", scratch, "resolve",
        ],
        fix:
          "the packages of \(pins) are fetched on this machine, as one is read by ssh and no key goes into the "
          + "container: this user's key needs to read it")
      say(.passed("gate: fetched the packages of \(pins) for the container, as one is read by ssh"))
    }
  }

  /// Docker would make the place it mounts at as root.
  func makePlace(for path: String, like repository: Repository) throws {
    let place = "\(checkout)/\(path)"
    var isFolder: ObjCBool = false
    _ = unsafe FileManager.default.fileExists(
      atPath: "\(repository.root)/\(path)", isDirectory: &isFolder)
    let folder = isFolder.boolValue ? place : (place as NSString).deletingLastPathComponent
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    if !isFolder.boolValue { try Data().write(to: URL(fileURLWithPath: place)) }
  }
}

/// Built from the copy's Gate/, which holds what git does, so a file only this machine has cannot go into it. Every
/// line of it is run, as on a machine that never built it: a layer kept would hold the packages of the day it was made.
private func builtImage(of checkout: String, in folder: String, say: (Line) -> Void) throws
  -> String
{
  let began = ContinuousClock.now
  try passing(
    [
      "docker", "build", "--quiet", "--pull", "--no-cache", "--label",
      "\(ownerLabel)=\(getpid())", "--iidfile", imageFile(in: folder), "--file",
      "\(checkout)/\(containerFile)",
      "\(checkout)/\(gateFolder)",
    ],
    fix:
      "the image of the gate's container is not built from \(containerFile), so no step ran: mend that file"
  )
  guard let image = imageMade(in: folder) else {
    throw Refused("docker build ended with 0 and wrote no image's id to \(imageFile(in: folder))")
  }
  say(
    .passed(
      "gate: the container's image is built from \(containerFile) (\(seconds(since: began))s)"))
  return image
}

/// Answers whether it is gone, and says why it is not: a run passed or failed all the same. A step may leave folders it
/// took its own right to write from, as Go's modules are, and nothing is deleted out of such a one.
@discardableResult
private func removeRunsFolder(_ folder: String, say: (Line) -> Void) -> Bool {
  if !FileManager.default.fileExists(atPath: folder) { return true }
  _ = try? attempt(["chmod", "-R", "u+rwX", folder])
  do {
    try FileManager.default.removeItem(atPath: folder)
    tellOfTheEnd(deleted: "the folder \(folder)")
    return true
  } catch {
    tellOfTheEnd(left: "the folder \(folder), which cannot be deleted: \(error)")
    say(.failed("gate: \(folder) of a container's run cannot be deleted: \(error): delete it"))
    return false
  }
}

/// A run the kernel killed deletes neither its container, its image nor its folder.
private func removeWhatEndedRunsLeft(say: (Line) -> Void) throws {
  func isGone(_ pid: Substring?) -> Bool {
    guard let number = pid.flatMap({ pid_t($0) }) else { return false }
    return kill(number, 0) == -1 && errno == ESRCH
  }
  let listed = try answer([
    "docker", "ps", "--all", "--filter", "label=\(ownerLabel)", "--format",
    "{{.Names}} {{.Label \"\(ownerLabel)\"}}",
  ])
  for line in listed.split(separator: "\n") {
    let words = line.split(separator: " ")
    guard words.count == 2, isGone(words[1]) else { continue }
    // another run may have deleted it meanwhile
    let (end, said) = try attempt(["docker", "rm", "--force", "--volumes", String(words[0])])
    say(
      end == .exited(0)
        ? .passed("gate: deleted the container \(words[0]), whose run is gone")
        : .failed("gate: the container \(words[0]), whose run is gone, is not deleted: \(said)"))
  }
  let images = try answer([
    "docker", "images", "--quiet", "--no-trunc", "--filter", "label=\(ownerLabel)",
  ])
  for image in Set(images.split(separator: "\n").map(String.init)) {
    let owner = try? answer([
      "docker", "image", "inspect", "--format", "{{index .Config.Labels \"\(ownerLabel)\"}}", image,
    ])
    // another run may have deleted it meanwhile
    guard let owner, isGone(owner[...]) else { continue }
    let (end, said) = try attempt(["docker", "rmi", image])
    say(
      end == .exited(0)
        ? .passed("gate: deleted the image \(image), whose run is gone")
        : .failed("gate: the image \(image), whose run is gone, is not deleted: \(said)"))
  }
  let folders = (try? FileManager.default.contentsOfDirectory(atPath: containersFolder)) ?? []
  for name in folders where isGone(name.split(separator: "-").dropFirst().first) {
    if removeRunsFolder("\(containersFolder)/\(name)", say: say) {
      say(.passed("gate: deleted \(containersFolder)/\(name), whose run is gone"))
    }
  }
}
