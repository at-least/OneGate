import Foundation
import OneGate
import OneGateFixtures
import Testing

private func described(_ steps: String, systems: String = "[\"linux\", \"macOS\"]") -> String {
  """
  {
    "systems": \(systems),
    "parts": [
      {
        "part": "src",
        "steps": [
  \(steps)
        ]
      }
    ]
  }

  """
}

private func step(_ name: String, _ script: String, reads: String = "src") -> String {
  """
          {
            "step": "\(name)",
            "run": ["sh", "-c", "\(script)"],
            "reads": ["\(reads)"],
            "fix": "mend \(name)"
          }
  """
}

private func onegate(
  _ words: String..., in folder: String, environment: [String: String] = [:]
) throws -> (end: End, text: String) {
  // by its name, as it is called: the program then has no path of its own among its words
  let holding = (try besideTheTests("onegate") as NSString).deletingLastPathComponent
  let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
  return try attempt(
    ["env", "PATH=\(holding):\(path)", "onegate"] + words, in: folder, environment: environment)
}

@Test func onegateRunsTheStepsOnegateJSONDescribesFromTheCheckoutsRoot() throws {
  try inRepository([
    "src/a": "1", "other": "1",
    "onegate.json": described(
      [step("unit", "grep -q 1 src/a"), step("more", "true", reads: "other")].joined(
        separator: ",\n")),
  ]) { folder in
    let version = try onegate("version", in: folder).text
    // from a folder below the root, and from a git hook, whose GIT_DIR names the repository another way
    let first = try onegate("test", in: "\(folder)/src", environment: ["GIT_DIR": "\(folder)/.git"])
    #expect(first.end == .exited(0), "\(first.text)")
    #expect(first.text.contains("gate: onegate \(version) runs what "), "\(first.text)")
    #expect(first.text.contains("gate: the files meet the standard"), "\(first.text)")
    #expect(first.text.contains("src: passed unit more"), "\(first.text)")

    try write(["src/a": "1 2"], in: folder)
    let changed = try onegate("test", in: folder)
    #expect(changed.text.contains("src: passed unit; skipped more"), "\(changed.text)")

    // as in the container, whose run this is
    let all = try onegate("test", "--all", in: folder, environment: ["ONEGATE_CONTAINER": "a test"])
    #expect(all.end == .exited(0), "\(all.text)")
    let again = try onegate("test", in: folder)
    #expect(
      again.text.contains(try Regex(", OneGate \(version) \\([0-9a-f]{12}\\) for the tree ")),
      "\(again.text)")
    #expect(again.text.contains(", so nothing ran"), "\(again.text)")

    // what a step does is the program's too, so no pass of another build is taken, of the same version or not
    let kept = try gitAnswer(["rev-parse", "--path-format=absolute", "--git-dir"], in: folder)
    try passing(
      [
        "sh", "-c",
        "grep -rl 'OneGate \(version) (' \(kept) | xargs sed -i.old 's/OneGate \(version) ([0-9a-f]*)/OneGate \(version) (000000000000)/g'",
      ],
      fix: "look at where the records are kept")
    let rebuilt = try onegate("test", in: folder)
    #expect(rebuilt.text.contains("src: passed unit more"), "\(rebuilt.text)")

    try write(["src/a": "2"], in: folder)
    let failed = try onegate("test", in: folder)
    #expect(failed.end == .exited(1))
    #expect(
      failed.text.contains("sh -c grep -q 1 src/a ended with exit status 1: mend unit"),
      "\(failed.text)")

    let unknown = try onegate("tests", in: folder)
    #expect(unknown.end == .exited(1))
    #expect(
      unknown.text.hasPrefix(
        "gate: onegate \(version) has no command tests: the gate's commands are onegate test [--all "
      ),
      "\(unknown.text)")
    #expect(unknown.text.contains(", onegate format, "), "\(unknown.text)")
    #expect(unknown.text.hasSuffix(", onegate version"), "\(unknown.text)")
  }
}

/// What the file says beside its parts is held, and a run waits for another that holds its lock.
@Test func theFrozenFilesAndTheLockOfTheDescriptionAreHeld() throws {
  let name = "test-\(UUID().uuidString)"
  let file = described(step("unit", "echo ran")).replacing(
    "  \"parts\"",
    with: "  \"lock\": \"\(name)\",\n  \"frozen\": { \"src/a\": \"00\" },\n  \"parts\"")
  try inRepository(["src/a": "1", "onegate.json": file]) { folder in
    let refused = try onegate("standard", in: folder)
    #expect(refused.end == .exited(1))
    #expect(refused.text.contains("\"frozen\" of onegate.json"), "\(refused.text)")

    // the file is changed while the run waits for the lock this process holds
    let held = file.replacing("  \"frozen\": { \"src/a\": \"00\" },\n", with: "")
    try write(["onegate.json": held], in: folder)
    let lock = "\(NSHomeDirectory())/.cache/onegate/locks/\(name)"
    defer {
      for end in ["lock", "waiting"] {
        try? FileManager.default.removeItem(atPath: "\(lock).\(end)")
      }
    }
    try FileManager.default.createDirectory(
      atPath: (lock as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    let holding = unsafe open("\(lock).lock", O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
    #expect(flock(holding, LOCK_EX | LOCK_NB) == 0)
    let output = "\(folder)/.git/said"
    let waiting = try Running(
      [try besideTheTests("onegate"), "test"], in: folder, output: output, errors: output)
    func said() -> String { (try? String(contentsOfFile: output, encoding: .utf8)) ?? "" }
    let limit = ContinuousClock.now + .seconds(60)
    while !said().contains("waiting for the other run of the gate \(name)"),
      ContinuousClock.now < limit
    { usleep(10_000) }
    try write(["onegate.json": held.replacing("echo ran", with: "echo again")], in: folder)
    close(holding)
    #expect(try waiting.wait() == .exited(1), "\(said())")
    #expect(
      said().contains(
        "onegate.json was changed while this run waited for its turn: run it again, onegate test"),
      "\(said())")
  }
}

/// Neither program runs the other's gate, and each says which does.
@Test func aCheckoutWhoseGateIsNotADescriptionIsToldWhatToRunOrWrite() throws {
  try inRepository(["a": "1", "Gate/Package.swift": ""]) { folder in
    let root = try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)
    let package = try onegate("test", "--all", in: folder)
    #expect(package.end == .exited(1))
    #expect(
      package.text
        == "onegate: \(root) has its gate in Gate/, a package, and no onegate.json: run gate test --all"
    )
    try write(["onegate.json": "{}"], in: folder)
    #expect(
      try onegate("test", in: folder).text
        == "onegate: \(root) has its gate twice, in onegate.json and in Gate/, and one alone is run: delete the folder, "
        + "git rm -r Gate")
  }
  try inRepository(["server/a": "1"]) { folder in
    let root = try gitAnswer(["rev-parse", "--show-toplevel"], in: folder)
    let none = try onegate("test", in: folder).text
    let launcher = try besideTheTests("gate-launcher")
    let told =
      "onegate: \(root) holds no onegate.json, which says what its gate runs: write it at the root, as\n"
    try #require(none.hasPrefix(told), "\(none)")
    try write(["onegate.json": String(none.dropFirst(told.count)) + "\n"], in: folder)
    // what it was told to write is taken
    #expect(try onegate("systems", in: folder).text == "Linux")
    for (words, run) in [(["test", "--all"], "onegate test --all"), ([], "onegate")] {
      let sent = try attempt([launcher] + words, in: folder)
      #expect(sent.end == .exited(1))
      #expect(
        sent.text.hasSuffix(
          "gate: \(root) has its gate in onegate.json, which another program runs: run \(run)"),
        "\(sent.text)")
    }
  }
}

@Test func aMistakeInTheDescriptionIsRefusedBeforeAnythingRunsAndItsLayoutIsFormats() throws {
  let wrong = described(step("unit", "touch ran")).replacing("\"reads\"", with: "\"read\"")
  try inRepository(["src/a": "1", ".gitignore": "ran\n", "onegate.json": wrong]) { folder in
    let refused = try onegate("test", in: folder)
    #expect(refused.end == .exited(1))
    #expect(
      refused.text.contains("onegate.json:10: the step src/unit has the key \"read\", "),
      "\(refused.text)")

    let right = wrong.replacing("\"read\"", with: "\"reads\"")
    try write(["onegate.json": right.replacing("  \"parts\"", with: "\"parts\"")], in: folder)
    let another = try onegate("standard", in: folder)
    #expect(another.end == .exited(1))
    #expect(
      another.text
        == "gate: onegate.json:3: the file is not laid out as the standard has it, from this line on: run onegate format"
    )
    #expect(
      try onegate("format", in: folder).text
        == "gate: laid out as the standard has them: onegate.json")
    #expect(try String(contentsOfFile: "\(folder)/onegate.json", encoding: .utf8) == right)
    #expect(try onegate("standard", in: folder).end == .exited(0))
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/ran"))
  }
}

#if os(Linux)
  @Test func onegateReadsNamesTheLineOfTheStepWhoseReadsMissAFile() throws {
    try inRepository([
      "src/a": "1", "other": "1",
      "onegate.json": described(
        [step("whole", "cat src/a"), step("misses", "cat src/a other")].joined(separator: ",\n"),
        systems: "[\"linux\"]"),
    ]) { folder in
      let (end, text) = try onegate("reads", in: folder)
      #expect(end == .exited(1), "\(text)")
      #expect(
        text.contains("src/misses reads files its reads do not name:\n  other, which it opened\n"),
        "\(text)")
      #expect(
        text.hasSuffix("to the step's reads; they stand at onegate.json:13 (src/misses)"), "\(text)"
      )
      #expect(!text.contains("src/whole reads"), "\(text)")
    }
  }

  /// The program in the container is a copy of the one that started it, and its pass, its times and what it built to
  /// ship are kept in the clone, where each subcommand that reads them finds them.
  @Test func aFullRunIsInAContainerMadeFromOnegateDockerfile() throws {
    try inRepository([
      "src/a": "1", ".gitignore": "/out/\n",
      "onegate.json": described(
        [
          step(
            "inside",
            "test -n \\\"$ONEGATE_CONTAINER\\\" && tree --version && mkdir -p out && echo app > out/app"
          ).replacing(
            "\"reads\"",
            with:
              "\"ships\": { \"files\": [\"out/app\"], \"tested-by\": [\"smoke\"] },\n            \"reads\""
          ),
          step("smoke", "grep app out/app").replacing(
            "\"reads\"", with: "\"needs\": [\"inside\"],\n            \"reads\""),
        ].joined(separator: ",\n"),
        systems: "[\"linux\"]"),
    ]) { folder in
      let none = try onegate("test", "--all", in: folder)
      #expect(none.text.contains("onegate.Dockerfile is not there"), "\(none.text)")
      let swift = try #require(
        try answer(["swift", "--version"]).split(separator: " ").first {
          $0.first?.isNumber == true
        })
      // the program the tests build finds Swift's libraries by the machine's path, where the one installed holds them
      try write(
        [
          "onegate.Dockerfile": """
          FROM swift:\(swift)-trixie
          ENV LD_LIBRARY_PATH=/usr/lib/swift/linux
          RUN apt-get update -q && apt-get install -qy --no-install-recommends curl tree

          """
        ], in: folder)
      #expect(try onegate("format", in: folder).end == .exited(0))
      // what ships is a commit's, and a note is kept on its origin
      let origin = "\(folder)/.git/origin"
      try git(["init", "--quiet", "--bare", origin], in: folder)
      try git(["remote", "add", "origin", origin], in: folder)
      try git(["add", "--all"], in: folder)
      try git(["commit", "--quiet", "--message", "the Dockerfile"], in: folder)
      let passed = try onegate("test", "--all", "--note", in: folder)
      #expect(passed.end == .exited(0), "\(passed.text)")
      #expect(
        passed.text.contains("made from onegate.Dockerfile and gone once it ends"), "\(passed.text)"
      )
      #expect(passed.text.contains("src: passed inside smoke"), "\(passed.text)")
      #expect(passed.text.contains("in this clone too"), "\(passed.text)")
      #expect(try onegate("test", "--all", in: folder).text.contains("src already passed on Linux"))
      let noted = try onegate("passed", in: folder)
      #expect(noted.end == .exited(0), "\(noted.text)")
      let times = try onegate("times", in: folder)
      #expect(times.text.contains(": src/inside"), "\(times.text)")
      try inFolder { target in
        let given = try onegate("shipped", target, in: folder)
        #expect(given.end == .exited(0), "\(given.text)")
        #expect(try String(contentsOfFile: "\(target)/out/app", encoding: .utf8) == "app\n")
      }
    }
  }
#endif

/// Work under way runs a part or a step by its name, whatever passed, and leaves no pass behind it.
@Test func aPartOrAStepIsRunByHandAndNoPassIsRecorded() throws {
  try inRepository([
    "src/a": "1", ".gitignore": "ran\n",
    "onegate.json": described(
      [step("unit", "echo unit >> ran"), step("more", "echo more >> ran")].joined(separator: ",\n")),
  ]) { folder in
    func ran() -> String { (try? String(contentsOfFile: "\(folder)/ran", encoding: .utf8)) ?? "" }
    #expect(try onegate("test", in: folder).end == .exited(0))
    #expect(ran() == "unit\nmore\n")
    let one = try onegate("test", "--step", "src/more", in: folder)
    #expect(one.end == .exited(0), "\(one.text)")
    #expect(one.text.contains("src/more alone, on this machine and in no container"))
    #expect(one.text.contains("src/more passed, by hand, in "), "\(one.text)")
    #expect(ran() == "unit\nmore\nmore\n")
    #expect(try onegate("test", "src", in: folder).end == .exited(0))
    #expect(ran() == "unit\nmore\nmore\nunit\nmore\n")

    // a step that passed by hand alone runs again in the gate's own run
    try write(["src/a": "2"], in: folder)
    #expect(try onegate("test", "src", in: folder).end == .exited(0))
    #expect(try onegate("test", in: folder).text.contains("src: passed unit more"))

    for (words, why) in [
      (["test", "server"], "onegate.json has no part server: name one of src"),
      (
        ["test", "--step", "src/unti"],
        "onegate.json has no step src/unti: name one of src/unit, src/more"
      ),
      (["test", "--step", "src/unit", "--filter", "a"], "src/unit is none: leave it out"),
      (["test", "--filter", "a"], "--step <part>/<step> and after it --filter <text>"),
      (["test", "src", "--all"], "and was given src --all"),
    ] {
      let refused = try attempt(
        [try besideTheTests("onegate")] + words, in: folder)
      #expect(refused.end == .exited(1))
      #expect(refused.text.contains(why), "\(refused.text)")
    }
  }
}

@Test func thisMachinesPassOfTheFilesAsTheyAreIsAskedFor() throws {
  try inRepository(["src/a": "1", "onegate.json": described(step("unit", "true"))]) { folder in
    let none = try onegate("passed", "--here", in: folder)
    #expect(none.end == .exited(1))
    #expect(none.text.contains("recorded no pass of every step for the files as they are"))
    let all = try onegate("test", "--all", in: folder, environment: ["ONEGATE_CONTAINER": "a test"])
    #expect(all.end == .exited(0), "\(all.text)")
    let passed = try onegate("passed", "--here", in: folder)
    #expect(passed.end == .exited(0), "\(passed.text)")
    try write(["src/a": "2"], in: folder)
    #expect(try onegate("passed", "--here", in: folder).end == .exited(1))
  }
}
