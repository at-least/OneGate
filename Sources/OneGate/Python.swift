import Foundation

/// The version every script is checked for: Debian 13's, the oldest that runs them; a Mac's is newer.
private let pythonVersion = "3.13"

/// The suffixes of Python's files, which a file's name has in any case.
let pythonSuffixes = [".py", ".pyi", ".pyw"]

func isPython(_ path: String) -> Bool {
  pythonSuffixes.contains { path.lowercased().hasSuffix($0) }
}

/// Every stable rule of ruff's on, and off only what is said here.
private let ruffConfiguration = """
  target-version = "py\(pythonVersion.replacingOccurrences(of: ".", with: ""))"
  line-length = 120

  [lint]
  select = ["ALL"]
  ignore = [
    # basedpyright reports the same, or more of it
    "ANN", "ARG", "SLF",
    # the layout's, which ruff format decides
    "COM812", "COM819", "D206", "D300", "E1", "E501", "ISC002", "Q", "W191",
    # a doc comment's shape and a license line
    "CPY", "D",
    # how long or branched a function is, a bare number, a flag given by position
    "C901", "FBT", "PLR09", "PLR2004",
    # a script prints, asserts, has no package around it, and keeps a note of what is to be done
    "FIX", "INP001", "S101", "T20", "TD",
    # Chinese text's own punctuation, taken for a mistyped Latin one
    "RUF001", "RUF002", "RUF003",
    # what it suspects for being there, whatever is done about it: a program started, a URL opened, a random number
    "S310", "S311", "S404", "S603", "S607",
    # an f-string of SQL, a constant table's name too, which no other form but a dodge writes
    "S608",
    # prose with a code-like line, taken for code left in a comment
    "ERA001",
    # where a raise's message and a return of a try stand
    "EM", "TRY003", "TRY300", "TRY301",
    # an import in a function is there for what it costs: a model loaded at its first use, a package one system alone has
    "PLC0415",
    # pytest's way for a test of unittest's
    "PT009", "PT027",
  ]
  """

/// basedpyright's checks, every one on (`all`) but those named here.
private let pyrightChecksLeftOut = [
  // ruff reports the same and rewrites it
  "reportUnusedImport", "reportUnusedVariable", "reportDeprecated",
  // a result nobody reads (`list.pop()`) is seldom a fault, and one of a coroutine has a check of its own
  "reportUnusedCallResult",
  // a long message is written over lines; two strings on one line are ruff's to find
  "reportImplicitStringConcatenation",
  // the type is inferred, and an unknown one is reported
  "reportUnannotatedClassAttribute",
]

func pythonWrittenByHand(repository: String, frozen: Set<String>) throws -> [String] {
  try scripts(
    endingIn: pythonSuffixes, runBy: ["python"], repository: repository, frozen: frozen)
}

/// Refuses Python that turns a check off in its file, that is not laid out as ruff does, that ruff reports, or that
/// basedpyright does.
func refusePythonOffTheStandard(repository: String, frozen: Set<String>) throws {
  let written = try pythonWrittenByHand(repository: repository, frozen: frozen)
  if written.isEmpty { return }
  let python = try written.filter { try textInUTF8(ofFile: "\(repository)/\($0)") != nil }
  try refuseTogether([
    {
      let unread = written.filter { !python.contains($0) }
      if !unread.isEmpty {
        throw Refused(
          "\(unread.joined(separator: " ")) is no text in UTF-8, and was checked for nothing else: write it in UTF-8"
        )
      }
    },
    { try refuseExceptionsInPython(python, repository: repository) },
    { try refuseWhatRuffReports(python, repository: repository) },
    { try refuseWhatBasedpyrightReports(python, repository: repository) },
  ])
}

private func refuseExceptionsInPython(_ python: [String], repository: String) throws {
  let directive =
    /#\s*(?:noqa|type:\s*ignore|(?:based)?pyright:|ruff:|flake8:|fmt:|yapf:|isort:|mypy:|pylint:|ty:|pyrefly:)/
  let excepted = try python.flatMap {
    try lines(matching: directive, inFile: $0, repository: repository)
  }
  let unchecked = try python.flatMap {
    try lines(
      matching: /no_type_check|not\s+(?:typing\.)?TYPE_CHECKING/, inFile: $0, repository: repository
    )
  }
  if !unchecked.isEmpty {
    throw Refused(
      "\((unchecked + excepted).joined(separator: "\n"))\nthe standard takes no exception written in a file, and no code "
        + "kept from the type checker: delete each above and mend what is then reported")
  }
  if !excepted.isEmpty {
    throw Refused(
      "\(excepted.joined(separator: "\n"))\nthe standard takes no exception written in a file: delete each comment above "
        + "and mend what ruff or basedpyright then reports; a rule that fights the design is OneGate's configuration to "
        + "change")
  }
}

func refuseWhatRuffReports(_ python: [String], repository: String) throws {
  struct Finding: Decodable {
    struct Place: Decodable { let row: Int }
    struct Fix: Decodable { let message: String? }
    let filename: String
    let location: Place
    let code: String?
    let message: String
    let fix: Fix?
  }
  if python.isEmpty { return }
  let root = try answer(["pwd", "-P"], in: repository).trimmingCharacters(in: .newlines)
  try withConfiguration(ruffConfiguration, named: "ruff.toml") { configuration in
    let ruff = try PinnedTool.ruff.fetched()
    let files = python.map(asAPath)
    let (end, output, errors) = try attemptWithErrorsApart(
      withoutVariables(startingWith: "RUFF_") + [
        ruff, "check", "--config", configuration, "--no-cache", "--ignore-noqa", "--quiet",
        "--output-format=json",
      ] + files, in: repository)
    guard let start = output.firstIndex(of: "["),
      let findings = try? JSONDecoder().decode([Finding].self, from: Data(output[start...].utf8)),
      !findings.isEmpty || end == .exited(0)
    else {
      throw Refused(
        "\(output)\n\(errors)\nruff ended with \(end) and no finding it reports as JSON")
    }
    var said = findings.map { finding in
      let file =
        finding.filename.hasPrefix("\(root)/")
        ? String(finding.filename.dropFirst(root.count + 1)) : finding.filename
      return "\(file):\(finding.location.row): \(finding.message) [\(finding.code ?? "syntax")]"
        + (finding.fix?.message.map { "\n  fix: \($0)" } ?? "")
    }.sorted()
    if !said.isEmpty {
      said.append(
        "ruff reports the above; one-gate format sorts the imports (I001), and each other rule is explained at "
          + "https://docs.astral.sh/ruff/rules/<rule>")
    }
    do {
      let (laidOut, changed) = try attemptLayout(
        by: "ruff",
        withoutVariables(startingWith: "RUFF_") + [
          ruff, "format", "--check", "--quiet", "--output-format=concise", "--config",
          configuration, "--no-cache",
        ] + files, files: files.count, in: repository)
      switch laidOut {
      case .exited(0): break
      case .exited(1):
        said.append(
          "\(withoutThePath(changed))\nruff would change the layout of the files above: one-gate format rewrites it"
        )
      default:
        said.append("\(withoutThePath(changed))\nruff cannot read a file above: mend it there")
      }
    } catch let refused as Refused {
      // beside its findings, which stand though this run did not read each file
      said.append(refused.description)
    }
    if !said.isEmpty { throw Refused(said.joined(separator: "\n")) }
  }
}

/// basedpyright reads each file with the packages of the nearest folder above it that holds a pyproject.toml, and with
/// none but Python's own where none does, so that what it finds is the same on every machine. It reads a copy of the
/// Python git lists, as a module git ignores is in no other checkout.
private func refuseWhatBasedpyrightReports(_ python: [String], repository: String) throws {
  let root = try answer(["pwd", "-P"], in: repository).trimmingCharacters(in: .newlines)
  let projects = Set(try files(named: "pyproject.toml", repository: repository).map(folder(of:)))
  let locks = Set(try files(named: "uv.lock", repository: repository).map(folder(of:)))
  let byProject = Dictionary(grouping: python) { nearest(of: projects, above: $0) }
  var said: [String] = []
  // a lock's packages are installed, or refused, once for all the projects that share it
  var locksInstalled: [String: Bool] = [:]
  try inFolder { scratch in
    // as the paths of its findings start: every link followed, macOS's /private too
    let scratch = try answer(["pwd", "-P"], in: scratch).trimmingCharacters(in: .newlines)
    let copy = "\(scratch)/files"
    try FileManager.default.createDirectory(atPath: copy, withIntermediateDirectories: true)
    let modules = try files(under: ["."], endingIn: "", repository: repository).filter(isPython)
    // a secret of git-crypt's is copied nowhere
    let secrets = try secretsOfGitCrypt(among: modules, repository: repository)
    for file in Set(modules + python).subtracting(secrets) {
      let to = URL(fileURLWithPath: "\(copy)/\(file)")
      try FileManager.default.createDirectory(
        at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(contentsOf: URL(fileURLWithPath: "\(root)/\(file)")).write(to: to)
    }
    for (project, files) in byProject.sorted(by: { ($0.key ?? "") < ($1.key ?? "") }) {
      var environment: String?
      var workspace: [String] = []
      if let project {
        guard let lock = nearest(of: locks, above: "\(project)/a") else {
          let place = project.isEmpty ? "the repository's root" : project
          said.append(
            "\(project.isEmpty ? "" : "\(project)/")pyproject.toml has no uv.lock beside it or above, so which packages it "
              + "means is not written: run uv lock in \(place) and commit it")
          continue
        }
        if locksInstalled[lock] == nil {
          do {
            try installPythonPackages(ofLockIn: lock, repository: repository)
            locksInstalled[lock] = true
          } catch {
            try refuseIfInterrupted()
            said.append("\(error)")
            locksInstalled[lock] = false
          }
        }
        if locksInstalled[lock] == false { continue }
        environment = lock.isEmpty ? root : "\(root)/\(lock)"
        workspace = projects.filter { nearest(of: locks, above: "\($0)/a") == lock }.sorted()
      }
      said += try basedpyright(
        files, project: project, workspace: workspace, environment: environment, copy: copy,
        scratch: scratch)
    }
  }
  if !said.isEmpty {
    throw Refused("\(said.sorted().joined(separator: "\n"))\nbasedpyright reports the above")
  }
}

private func files(named name: String, repository: String) throws -> [String] {
  try files(under: ["."], endingIn: name, repository: repository)
    .filter { $0.split(separator: "/").last.map(String.init) == name }
}

/// The folder a path from the repository's root is in, "" the root. NSString's deletingLastPathComponent ends the process
/// on a path of one letter, on Linux.
private func folder(of path: String) -> String {
  path.split(separator: "/").dropLast().joined(separator: "/")
}

private func nearest(of folders: Set<String>, above file: String) -> String? {
  var above = file
  while !above.isEmpty {
    above = folder(of: above)
    if folders.contains(above) { return above }
  }
  return nil
}

private func basedpyright(
  _ files: [String], project: String?, workspace: [String], environment: String?, copy: String,
  scratch: String
) throws -> [String] {
  struct Report: Decodable {
    struct Finding: Decodable {
      struct Range: Decodable { let start: Place }
      struct Place: Decodable { let line: Int }
      let file: String
      let message: String
      let rule: String?
      let range: Range?
    }
    struct Summary: Decodable { let filesAnalyzed: Int }
    let generalDiagnostics: [Finding]
    let summary: Summary
  }
  func inCopy(_ folder: String) -> String { folder.isEmpty ? copy : "\(copy)/\(folder)" }
  let top = inCopy(project ?? "")
  // the project's own first, and a workspace's others, which are not installed
  let modules = ([project ?? ""] + workspace.filter { $0 != project }).map(inCopy)
    .flatMap { [$0, "\($0)/src"] }
  // an environment that holds no package, as the machine's own python would give its
  let none = "\(scratch)/none/lib/python\(pythonVersion)/site-packages"
  try FileManager.default.createDirectory(atPath: none, withIntermediateDirectories: true)
  try Data("version = \(pythonVersion)\n".utf8).write(
    to: URL(fileURLWithPath: "\(scratch)/none/pyvenv.cfg"))
  // Python finds a script's neighbours in the script's folder, the deepest folder named first as the first that holds
  // the file is taken
  let folders = Set(files.map { inCopy(folder(of: $0)) })
    .sorted { ($0.count, $0) > ($1.count, $1) }
  var configuration: [String: Any] = [
    "typeCheckingMode": "all", "pythonVersion": pythonVersion, "enableTypeIgnoreComments": false,
    "include": files.map { "\(copy)/\($0)" }, "exclude": [String](),
    "venvPath": environment ?? scratch, "venv": environment == nil ? "none" : ".venv",
    "stubPath": "\(top)/typings",
    "executionEnvironments": folders.map { ["root": $0, "extraPaths": modules] },
  ]
  for check in pyrightChecksLeftOut { configuration[check] = "none" }
  let file = "\(scratch)/pyrightconfig.json"
  try JSONSerialization.data(withJSONObject: configuration).write(to: URL(fileURLWithPath: file))
  let (end, output, errors) = try attemptWithErrorsApart(
    [
      "node", try PinnedTool.basedpyright.fetched(), "--project", file, "--outputjson",
      "--warnings",
    ], in: scratch)
  guard let start = output.firstIndex(of: "{"),
    let report = try? JSONDecoder().decode(Report.self, from: Data(output[start...].utf8)),
    !report.generalDiagnostics.isEmpty || end == .exited(0)
  else {
    throw Refused(
      "\(output)\n\(errors)\nbasedpyright ended with \(end) and no finding it reports as JSON")
  }
  guard report.summary.filesAnalyzed >= files.count else {
    throw Refused(
      "basedpyright read \(report.summary.filesAnalyzed) of the \(files.count) files it was given, so some were not "
        + "checked\n\(files.joined(separator: "\n"))")
  }
  // a package of another system's has its types in typings/ alone
  let written = Set(
    ((try? FileManager.default.contentsOfDirectory(atPath: "\(top)/typings")) ?? []).map {
      $0.hasSuffix(".pyi") ? String($0.dropLast(4)) : $0
    })
  let findings = report.generalDiagnostics.filter { finding in
    guard finding.rule == "reportMissingModuleSource" else { return true }
    let name = finding.message.split(separator: "\"").dropFirst().first?.split(separator: ".").first
    return !written.contains(name.map(String.init) ?? "")
  }
  // a type nobody wrote makes every use of the value unknown too, so those are said once their cause is mended
  let causes = findings.filter { !($0.rule ?? "").hasPrefix("reportUnknown") }
  let isCaused = causes.contains { causesOfTheUnknown.contains($0.rule ?? "") }
  let left = isCaused ? findings.count - causes.count : 0
  let said = isCaused ? causes : findings
  let untold =
    left == 0
    ? []
    : [
      "\(project.map { $0.isEmpty ? "." : $0 } ?? "."): \(left) findings of an unknown type (reportUnknown…) are not listed, "
        + "as most come from the types missing above: they are, once those are written"
    ]
  return said.map { finding in
    let name =
      finding.file.hasPrefix("\(copy)/")
      ? String(finding.file.dropFirst(copy.count + 1)) : finding.file
    let message = finding.message.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    return
      "\(name):\((finding.range?.start.line ?? -1) + 1): \(message) [\(finding.rule ?? "syntax")]"
      + (finding.rule.flatMap { pyrightFixes[$0] }.map { "\n  fix: \($0)" } ?? "")
  } + untold
}

private let causesOfTheUnknown = [
  "reportAny", "reportMissingImports", "reportMissingModuleSource", "reportMissingParameterType",
  "reportMissingTypeArgument", "reportMissingTypeStubs",
]

/// What mends a finding whose message does not say it.
private let pyrightFixes = [
  "reportMissingImports":
    "a package is named in the pyproject.toml above the file (uv add <package>, and an extra's in its dev group too, "
    + "uv add --dev <package>), or, for one of another system's, its types are written in typings/ beside it; a file of the repository is imported "
    + "by its path from the script's folder or the pyproject.toml's",
  "reportMissingModuleSource":
    "name the package in the pyproject.toml above the file: uv add <package>",
  "reportMissingTypeStubs":
    "the package has no types: write those of the names used in typings/<package>/__init__.pyi beside the pyproject.toml",
  "reportAny":
    "say the type where the value comes in, once: data = cast(\"dict[str, int]\", json.loads(text)), cast from typing",
  "reportMissingParameterType": "write the parameter's type",
  "reportMissingTypeArgument": "write what it holds: dict[str, int], not dict",
  "reportUnknownParameterType": "write the parameter's type, whole: dict[str, int], not dict",
  "reportImplicitOverride": "@override, from typing, on the line above",
]

/// The packages of uv.lock in the .venv beside it, which is never replaced when it is there: one that is not what the
/// lock names is refused, and `uv sync` is the writer's to run. The projects themselves are left out, as building one
/// writes into its folder, and their files are read as they are.
private func installPythonPackages(ofLockIn lock: String, repository: String) throws {
  let folder = lock.isEmpty ? repository : "\(repository)/\(lock)"
  let named = lock.isEmpty ? "" : "\(lock)/"
  let place = lock.isEmpty ? "the repository's root" : lock
  let uv = withoutVariables(
    startingWith: "UV_", but: ["UV_CACHE_DIR", "UV_PYTHON_INSTALL_DIR", "UV_OFFLINE"])
  // an environment of the shell's is not the project's
  let environment = ProgramEnvironment.ofThisProcess(adding: ["VIRTUAL_ENV": ""])
  // extras are alternatives a user picks from, and may exclude each other
  let sync = ["uv", "sync", "--locked", "--all-packages", "--all-groups", "--no-install-workspace"]
  if FileManager.default.fileExists(atPath: "\(folder)/.venv") {
    // packages beside the lock's are the writer's, an extra's or the project itself
    let (end, output) = try attempt(
      uv + sync + ["--inexact", "--check"], in: folder, environment: environment)
    if end == .exited(0) { return }
    let install = "\(sync.joined(separator: " ")) --inexact in \(place)"
    // uv sync says the same of a lock to make again and of a package that is not there
    let (lockEnd, lockSaid) = try attempt(
      uv + ["uv", "lock", "--check"], in: folder, environment: environment)
    switch lockEnd {
    case .exited(0):
      throw Refused(
        "\(output.asOneLog)\n\(named).venv lacks what \(named)uv.lock names, which is what its pyproject.toml asks for: run "
          + install)
    case .exited(1):
      throw Refused(
        "\(lockSaid.asOneLog)\n\(named)uv.lock is not what its pyproject.toml asks for: run uv lock and then \(install)"
      )
    default:
      throw Refused(
        "\(lockSaid.asOneLog)\nwhether \(named).venv is what \(named)uv.lock names is not known, as uv lock --check ended with "
          + "\(lockEnd): mend what uv says above, in \(place)")
    }
  }
  guard try attempt(git(["check-ignore", "--quiet", ".venv/a"]), in: folder).end == .exited(0)
  else {
    throw Refused(
      "\(named).venv is not in .gitignore: add .venv/ there, as the gate installs the packages whose types it reads"
    )
  }
  try installingWhole("\(folder)/.venv", named: "\(named).venv") {
    try passing(
      uv + sync, in: folder, environment: environment,
      fix: "the packages of \(named)uv.lock were not installed, for what uv says above")
  }
  say(
    .passed(
      "gate: installed \(named).venv, which was not there, from its uv.lock, the repository's own projects left out"
    ))
}

func layOutPython(_ files: [String], repository: String) throws {
  if files.isEmpty { return }
  try withConfiguration(ruffConfiguration, named: "ruff.toml") { configuration in
    let ruff = try PinnedTool.ruff.fetched()
    let words = ["--config", configuration, "--no-cache"] + files.map(asAPath)
    let clean = withoutVariables(startingWith: "RUFF_")
    // a finding it cannot mend is one-gate test's to say, and a file it cannot read is the layout's, next
    _ = try attempt(clean + [ruff, "check", "--select", "I", "--fix"] + words, in: repository)
    try layOut(
      by: "ruff", clean + [ruff, "format"] + words, files: files.count, in: repository,
      fix: "it laid out every file it can read: mend those above")
  }
}

/// The tables of a pyproject.toml, a setup.cfg or a tox.ini that configure a tool OneGate holds the configuration of, or
/// one beside it.
func refusePythonToolsConfigured(repository: String) throws {
  // no \b after the name, as Swift's takes ruff.lint for one word
  let table =
    /^\s*\[+\s*tool\.(?:ruff|black|isort|flake8|pylint|mypy|pyright|basedpyright|ty|pyrefly|yapf)[.\]\s]/
  let section = /^\s*\[(?:flake8|mypy|isort|pylint|pycodestyle|yapf)[\]\-.:]/
  let found =
    try files(named: "pyproject.toml", repository: repository).flatMap {
      try lines(matching: table, inFile: $0, repository: repository)
    }
    + (files(named: "setup.cfg", repository: repository)
    + files(named: "tox.ini", repository: repository)).flatMap {
      try lines(matching: section, inFile: $0, repository: repository)
    }
  if !found.isEmpty {
    throw Refused(
      "\(found.joined(separator: "\n"))\nOneGate holds the one configuration of every repository: delete the tables above"
    )
  }
}
