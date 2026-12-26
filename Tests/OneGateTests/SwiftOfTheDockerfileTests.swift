import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

/// Which Swift a whole run on Linux is of, by its Dockerfile alone or by the image built from it, which recorded passes
/// count for it, and what is held to it where the machine has another.

/// Puts a program of the shell's lines `script` first on the PATH of this whole process, a test's own
/// (`processExitsWith`), so that a test meets it in place of the machine's.
func putOnThePath(_ program: String, _ script: String, in folder: String) throws {
  try write([program: "#!/bin/sh\n\(script)\n"], in: folder)
  try makeExecutable("\(folder)/\(program)")
  unsafe setenv("PATH", "\(folder):\(environmentOfTheGate["PATH"] ?? "")", 1)
}

/// `open` is what leaves the Swift open, nil where the Dockerfile fixes it.
@Test(arguments: [
  ("FROM swift:6.4.3-trixie", nil), ("FROM swift:6.4.3", nil),
  ("FROM --platform=linux/amd64 docker.io/library/swift:6.4.3-noble", nil),
  ("FROM swift:6.4@sha256:00ff", nil), ("FROM swift@sha256:00ff", nil),
  ("FROM swift:6.4.3-trixie AS build\nRUN true\nFROM Build AS last\nFROM last", nil),
  ("FROM debian:13 AS tools\nFROM swift:6.4.3-trixie\nCOPY --from=tools /a /a", nil),
  ("FROM swiftlang/swift:nightly-main-trixie", "1: FROM swiftlang/swift:nightly-main-trixie"),
  ("FROM swiftlang/swift@sha256:00ff", "1: FROM swiftlang/swift@sha256:00ff"),
  ("FROM debian:13\nRUN install-the-newest-swift", "1: FROM debian:13"),
  ("FROM debian@sha256:00ff", "1: FROM debian@sha256:00ff"),
  ("FROM example.com/swift:6.4.3-trixie", "1: FROM example.com/swift:6.4.3-trixie"),
  ("FROM swift:6.4-trixie", "1: FROM swift:6.4-trixie"),
  ("FROM swift:6.4.3-trixie AS build\nFROM debian:13", "2: FROM debian:13"),
  // the line named is the image's, and no stage's that is made from it
  ("# a\nFROM debian:13 AS base\nFROM swift:6.4.3\nFROM base", "2: FROM debian:13 AS base"),
  // a stage of the name is no image of Swift's
  ("FROM debian:13 AS swift\nFROM swift", "1: FROM debian:13 AS swift"),
  ("ARG V=6.4.3\nFROM swift:$V", "2: FROM swift:$V"),
  ("ARG IMAGE=swift:6.4.3\nFROM $IMAGE", "2: FROM $IMAGE"),
  ("ARG D=sha256:00ff\nFROM swift@$D", "2: FROM swift@$D"),
  ("ARG D=sha256:00ff\nFROM swift:6.4.3-trixie@$D", "2: FROM swift:6.4.3-trixie@$D"),
])
func aDockerfileFixesItsSwiftByTheImageItsLastStageIsMadeFrom(text: String, open: String?) throws {
  try inRepository([containerFile: "\(text)\n"]) { folder in
    let said = try whatFixesNoSwift(repository: folder)
    #expect(said == open.map { "\(containerFile):\($0)" })
  }
}

/// A stage that takes the name of Swift's image is another's, which the refusal of a tag that moves lets by.
@Test func aStageNamedSwiftIsNotRefusedAsSwiftsImage() throws {
  try inRepository([containerFile: "FROM debian:13 AS swift\nFROM swift\n"]) { folder in
    try refuseASwiftImageThatMoves(repository: folder) { "Swift 6.4.3, x86_64" }
  }
}

#if os(Linux)
  /// A release that asks for the pass of its files is told that the Swift it is of may not be the one of today.
  @Test(arguments: ["swift:6.4.3-trixie", "swiftlang/swift:nightly-main-trixie"])
  func thisMachinesPassSaysWhereTheImageMayHaveAnotherSwiftByNow(image: String) throws {
    try inRepository([containerFile: "FROM \(image)\n"]) { folder in
      let part = Part("src") { (steps) throws(PartStopped) in try steps.step("unit") {} }
      #expect(runGate([part], repository: folder, run: .all) { _ in } == 0)
      var said: [Line] = []
      let status = try refuseUnlessPassedHere(["src"], in: folder) { said.append($0) }
      #expect(status == 0)
      let mayHaveMoved =
        "; \(containerFile):1: FROM \(image) fixes no Swift, so the image may have another by now: one-gate test --all "
        + "builds it to ask its Swift, and runs every step where no pass of that one is recorded"
      let passed =
        "gate: this machine recorded a pass of every step for the files as they are (\(try toolchain()))"
      #expect(said == [.passed(passed + (image.contains("nightly") ? mayHaveMoved : ""))])
    }
  }

  /// The run by hand goes on to docker where the Swift is open, and is refused there, as that docker does not answer. In
  /// a process of its own, on whose PATH it is put.
  @Test func aPassOfAnOlderSwiftCountsOnlyWhereTheDockerfileFixesTheSwift() async {
    await #expect(processExitsWith: .success) {
      for (image, counts) in [
        ("swift:6.4.3-trixie", true), ("swiftlang/swift:nightly-main-trixie", false),
      ] {
        try inRepository([containerFile: "FROM \(image)\n"]) { folder in
          try putOnThePath("docker", "exit 1", in: "\(folder)/../bin")
          let repository = try Repository(holding: folder)
          let tree = try repository.writeTree().id
          let older = try toolchain().replacing(#/Swift [^,]+/#, with: "Swift 6.0.1")
          try add(entry(of: ["src"], on: older), toRecord: try repository.recordFile(of: tree))
          var said: [Line] = []
          let status = gateRun(
            ["test", "--all"], on: [.linux], repository: folder, inAContainer: false,
            say: { said.append($0) }, privateRepositories: { [] }
          ) { [Part("src") { (steps) throws(PartStopped) in try steps.step("unit") {} }] }
          try #require(status == (counts ? 0 : 1), "\(said)")
          try #require("\(said)".contains("already passed on \(older)") == counts, "\(said)")
          try #require("\(said)".contains("docker does not answer") != counts, "\(said)")
          let goesOn = Line.passed(
            "gate: src passed on \(older) for the tree \(tree), and \(containerFile):1: FROM \(image) fixes no Swift, so "
              + "the image is built and asked for its Swift, and nothing more runs where a pass of that one is recorded"
          )
          try #require(said.contains(goesOn) != counts, "\(said)")
        }
      }
    }
  }

  /// A second try of the steps that failed is given the words of `one-gate test`, which runs on the machine: it goes on to
  /// docker as a whole run does, and where that does not answer no step runs. In a process of its own, on whose PATH docker
  /// is put and which is told that it is such a try.
  @Test func aSecondTryOfTheStepsThatFailedRunsInNoOtherPlaceThanAContainer() async {
    await #expect(processExitsWith: .success) {
      try inRepository([containerFile: "FROM swift:6.4.3-trixie\n"]) { folder in
        try putOnThePath("docker", "exit 1", in: "\(folder)/../bin")
        let told = SecondTry(
          steps: ["src/unit"], checks: [], notCounted: nil, isInANewContainer: false)
        unsafe setenv(secondTryVariable, try told.value(), 1)
        let ran = "\(folder)/../ran"
        var said: [Line] = []
        let status = gateRun(
          ["test"], on: [.linux], repository: folder, inAContainer: false,
          say: { said.append($0) }, privateRepositories: { [] }
        ) {
          [
            Part("src") { (steps) throws(PartStopped) in
              try steps.step("unit") { try Data().write(to: URL(fileURLWithPath: ran)) }
            }
          ]
        }
        try #require(status == 1, "\(said)")
        try #require("\(said)".contains("docker does not answer"), "\(said)")
        try #require(!FileManager.default.fileExists(atPath: ran), "\(said)")
      }
    }
  }

  /// A whole run makes its container from that file, so a pass of files without it is not taken for one of such a run.
  @Test func aTreeThatPassedWithNoDockerfileIsRefusedWithTheFileToWrite() throws {
    try inRepository(["a": "1"]) { folder in
      let passed = runGate(
        [Part("src") { (steps) throws(PartStopped) in try steps.step("unit") {} }],
        repository: folder,
        run: .all
      ) { _ in }
      #expect(passed == 0)
      #expect(try recordedPass(of: ["src"], repository: folder) != nil)
      var said: [Line] = []
      let status = gateRun(
        ["test", "--all"], on: [.linux], repository: folder, inAContainer: false,
        say: { said.append($0) }, privateRepositories: { [] }
      ) { [Part("src") { (steps) throws(PartStopped) in try steps.step("unit") {} }] }
      #expect(status == 1, "\(said)")
      let missing = "gate: \(missingContainerFile(swift: try toolchain(), python: false))"
      #expect(said.last == .failed(missing), "\(said)")
      #expect(missing.hasPrefix("gate: one-gate.Dockerfile is not there, "))
    }
  }

  /// In a process of its own, as it puts a docker first on the PATH of the whole process and gives it another home.
  @Test func aPassOfTheSwiftInTheImageRunsNoContainerAndOneOfAnotherDoes() async {
    await #expect(processExitsWith: .success) {
      let docker = """
        home=${0%/bin/*}
        echo "$*" >>"$home/calls"
        case "$1 $2" in
          "info "*) echo systemd ;;
          "build "*)
            while [ "$1" != --iidfile ]; do shift; done
            echo sha256:made >"$2" ;;
          "run --rm")
            case "$*" in *" cat "*) echo "root:x:0:0" ;; *) cat "$home/swift" ;; esac ;;
          "run --name") exit 3 ;;
          "rm --force") echo "$4" ;;
        esac

        """
      try inRepository([containerFile: "FROM debian:13\n"]) { folder in
        let home = "\((folder as NSString).deletingLastPathComponent)/home"
        try putOnThePath("docker", docker, in: "\(home)/bin")
        for name in ["HOME", "CFFIXED_USER_HOME"] { unsafe setenv(name, home, 1) }
        let repository = try Repository(holding: folder)
        let record = try repository.recordFile(of: try repository.writeTree().id)

        func run(printing swift: String) throws -> (status: Int32, calls: String, said: String) {
          try write(["swift": "Swift version \(swift)\n", "calls": ""], in: home)
          var said: [Line] = []
          let ran = try runInAContainer(
            repository: repository, names: ["src"], program: { "/bin/sh" },
            say: { said.append($0) })
          let calls = try String(contentsOfFile: "\(home)/calls", encoding: .utf8)
          return (ran.status, calls, "\(said)")
        }
        let ofYesterday = "6.5-dev (LLVM 2a9d, Swift 8e1c)"
        let first = try run(printing: ofYesterday)
        try #require(first.status == 3, "\(first)")
        try add(
          entry(
            of: ["src"], on: try toolchain(printedBy: ["docker", "run", "--rm", "swift"])),
          toRecord: record)

        let again = try run(printing: ofYesterday)
        try #require(again.status == 0, "\(again)")
        try #require(again.said.contains("src already passed on Linux, Swift 6.5-dev-8e1c, "))
        try #require(!again.calls.contains("run --name"), "\(again)")
        try #require(again.calls.contains("\nrmi sha256:made\n"), "\(again)")

        let ofToday = try run(printing: "6.5-dev (LLVM 2a9d, Swift 0d9f)")
        try #require(ofToday.status == 3, "\(ofToday)")
        try #require(ofToday.calls.contains("\nrun --name "), "\(ofToday)")
      }
    }
  }

  /// A package with a manifest for the image's Swift, which this machine's does not read: a file of that one goes through
  /// the look before the container and the one in there, by the image's Swift, and a file of the machine's is refused by the
  /// second alone, with the Swift to mend it by. One that is of neither is refused before the image is built. In a process
  /// of its own, on whose PATH a swift is put that answers its version alone.
  @Test func pinsAreHeldToTheManifestThatTheSwiftOfTheContainerReads() async {
    await #expect(processExitsWith: .success) {
      let manifests = [
        "Package.swift": "// swift-tools-version: 6.2\n",
        "Package@swift-6.4.swift": "// swift-tools-version: 6.2\n// of the image\n",
        containerFile: "FROM swift:6.4.3-trixie\n",
      ]
      try inRepository(manifests) { folder in
        let bin = "\(folder)/../bin"
        try putOnThePath("swift", "cat \"${0%/*}\"/version", in: bin)
        try putOnThePath("docker", "exit 1", in: bin)
        func by(_ swift: String) throws {
          try write(["version": "Swift version \(swift) (swift-\(swift)-RELEASE)\n"], in: bin)
        }
        func pin(to hash: String) throws {
          try write(
            ["Package.resolved": "{\"originHash\": \"\(hash)\", \"pins\": [], \"version\": 3}\n"],
            in: folder)
        }
        /// The gate goes on to docker, which does not answer, where this look refuses nothing.
        func outside() throws -> String {
          try by("6.5.0")
          var said: [Line] = []
          let status = gateRun(
            ["test", "--all"], on: [.linux], repository: folder, inAContainer: false,
            say: { said.append($0) }, privateRepositories: { [] }
          ) { [Part("src") { (steps) throws(PartStopped) in try steps.step("unit") {} }] }
          try #require(status == 1, "\(said)")
          return "\(said)"
        }
        func inside() throws -> String? {
          try by("6.4.3")
          do {
            try refusePinsOfAnotherManifest(repository: folder, frozen: [])
            return nil
          } catch let refused as Refused { return "\(refused)" }
        }
        func isLeft(_ manifest: String) -> String {
          "gate: Package.resolved is of \(manifest): whether the container"
        }
        let goesOn = "docker does not answer"

        try pin(to: try sha256(of: "\(folder)/Package@swift-6.4.swift"))
        let ofTheImages = try outside()
        try #require(ofTheImages.contains(isLeft("Package@swift-6.4.swift")), "\(ofTheImages)")
        try #require(ofTheImages.contains(goesOn), "\(ofTheImages)")
        let held = try inside()
        try #require(held == nil, "\(held ?? "")")

        try pin(to: try sha256(of: "\(folder)/Package.swift"))
        let ofTheMachines = try outside()
        try #require(ofTheMachines.contains(isLeft("Package.swift")), "\(ofTheMachines)")
        try #require(ofTheMachines.contains(goesOn), "\(ofTheMachines)")
        let refused = try #require(try inside())
        try #require(refused.contains("the SHA-256 of the Package@swift-6.4.swift beside it is "))
        try #require(
          refused.contains(
            ": by Swift 6.4.3, as another version may read another manifest here and write the hash of that (a file is of "
              + "one manifest alone: where a machine that runs the gate and the image of one-gate.Dockerfile have two "
              + "versions that read different ones, give both the same version), run: if [ -e "),
          "\(refused)")

        try pin(to: "00")
        let ofNeither = try outside()
        try #require(!ofNeither.contains(goesOn), "\(ofNeither)")
        try #require(
          ofNeither.contains(
            #/its originHash is 00…, and the SHA-256 of the Package\.swift beside it is [0-9a-f]+…, the SHA-256 of the Package@swift-6\.4\.swift beside it is [0-9a-f]+…: by the Swift that builds the steps, in a full run on Linux that of the image of one-gate\.Dockerfile, as /#
          ), "\(ofNeither)")

        // which of the two is read is not known, and SwiftPM writes no hash for one of them
        try write(["Package.swift": "// swift-tools-version: 5.9\n"], in: folder)
        let ofAnOldOne = try outside()
        try #require(
          ofAnOldOne.contains(
            ": where that Swift reads Package.swift, raise the swift-tools-version of Package.swift to 5.10 or later first, "
              + "as SwiftPM writes no originHash for 5.9, then by the Swift that builds the steps, "
          ),
          "\(ofAnOldOne)")
      }
    }
  }

  /// This machine's SwiftPM reads a manifest that takes nothing, and the pins are of the one the image's Swift reads: what
  /// they name is fetched for the container all the same, a version that came since the last fetch too, and the container is
  /// given the file as the commit has it. SwiftPM itself is asked, with a git that finds the package's address in a folder:
  /// first that of the pins, then that of the mirror which the package configures for it alone. A file whose name only ends
  /// as that of the pins names an address no git finds, and is not fetched by.
  /// In a process of its own, as it puts a docker first on the PATH of the whole process and gives it another home.
  @Test func thePackagesReadWithAKeyAreThoseThePinsNameWhicheverManifestIsReadHere() async {
    await #expect(processExitsWith: .success) {
      let docker = """
        home=${0%/bin/*}
        case "$1 $2" in
          "info "*) echo systemd ;;
          "build "*)
            while [ "$1" != --iidfile ]; do shift; done
            echo sha256:made >"$2" ;;
          "run --rm")
            case "$*" in *" cat "*) echo "root:x:0:0" ;; *) echo "Swift version 6.0.1" ;; esac ;;
          "run --name") cp "$home"/.cache/one-gate/containers/*/checkout/Package.resolved "$home/given"; exit 3 ;;
          "rm --force") echo "$4" ;;
        esac
        """
      let running = try versionOfTheSwift(printing: try answer(["swift", "--version"]))
      let address = "git@example.com:o/kit.git"
      let mirror = "git@example.com:mirror/kit.git"
      func pins(at revision: String, version: String, of address: String, hash: String) -> String {
        #"{"originHash": "\#(hash)", "pins": [{"identity": "kit", "kind": "remoteSourceControl", "#
          + #""location": "\#(address)", "state": {"revision": "\#(revision)", "version": "\#(version)"}}], "#
          + #""version": 3}"#
      }
      func manifest(taking packages: String) -> String {
        "// swift-tools-version: 6.0\nimport PackageDescription\n"
          + "let package = Package(name: \"P\", dependencies: [\(packages)])\n"
      }
      let own = "Package@swift-\(running.0).\(running.1).swift"
      try inRepository([
        containerFile: "FROM swift:6.0.1-trixie\n", own: manifest(taking: ""),
        "Package.swift": manifest(taking: ".package(url: \"\(address)\", from: \"1.0.0\")"),
        "OldPackage.resolved": pins(
          at: String(repeating: "0", count: 40), version: "1.0.0", of: "git@example.com:o/gone.git",
          hash: "00"),
      ]) { folder in
        let home = "\((folder as NSString).deletingLastPathComponent)/home"
        let kit = "\(home)/kit"
        try write(
          [
            "kit/Package.swift":
              "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"kit\")\n"
          ], in: home)
        try git(["init", "--quiet"], in: kit)
        try commit("first", in: kit)
        try putOnThePath("docker", docker, in: "\(home)/bin")
        for name in ["HOME", "CFFIXED_USER_HOME"] { unsafe setenv(name, home, 1) }
        unsafe setenv("GIT_CONFIG_GLOBAL", "\(home)/gitconfig", 1)
        let repository = try Repository(holding: folder)
        for (version, found) in [("1.0.0", address), ("1.1.0", address), ("1.2.0", mirror)] {
          try write(["gitconfig": "[url \"\(kit)\"]\n\tinsteadOf = \(found)\n"], in: home)
          if found == mirror {
            try write(
              [
                ".swiftpm/configuration/mirrors.json":
                  #"{"object": [{"mirror": "\#(mirror)", "original": "\#(address)"}], "version": 1}"#
              ], in: folder)
          }
          try git(["commit", "--quiet", "--allow-empty", "--message", version], in: kit)
          try git(["tag", version], in: kit)
          let revision = try gitAnswer(["rev-parse", "HEAD"], in: kit)
          let pins = pins(
            at: revision, version: version, of: address,
            hash: try sha256(of: "\(folder)/Package.swift"))
          try write(["Package.resolved": pins], in: folder)
          var said: [Line] = []
          let ran = try runInAContainer(
            repository: repository, names: ["src"], program: { "/bin/sh" },
            say: { said.append($0) })
          try #require(ran.status == 3, "\(said)")
          try #require(
            "\(said)".contains("fetched the packages of Package.resolved for the container"))
          let given = try? String(contentsOfFile: "\(home)/given", encoding: .utf8)
          try #require(given == pins, "the container was given \(given ?? "no such file"): \(said)")
          let fetched = "\(try repository.recordFile(of: "packages"))/repositories"
          let held = try FileManager.default.contentsOfDirectory(atPath: fetched)
            .filter { $0.hasPrefix("kit-") }.map {
              try gitAttempt(["cat-file", "-e", revision], in: "\(fetched)/\($0)").end
            }
          try #require(held.contains(.exited(0)), "\(version): \(said)")
        }
      }
    }
  }
#endif
