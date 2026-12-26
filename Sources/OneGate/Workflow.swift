import Foundation
import Yams

/// The file by which GitHub's machines run a public repository's gate on Linux. `one-gate due` names no run on Linux of a
/// repository that has it, so one that calls another workflow would leave Linux with no full run at all; macOS's is run
/// on a Mac of one's own, as `one-gate due` names it, whatever the repository has.
let gateWorkflow = ".github/workflows/gate.yml"

/// What gate-on-github.yml takes under `with:`. GitHub refuses a call that names another before it begins a job, so no
/// note of a failure is left either.
let inputsOfGateOnGitHub = ["systems", "minutes"]

/// What gate-on-github.yml takes under `secrets:`, held to it as the inputs are.
let secretsOfGateOnGitHub = ["package-key"]

/// The address of OneGate's workflow, which the gate's call names with `@` and a branch or a tag after it.
private let gateOnGitHub = "\(addressOnGitHub)\(workflowInOneGate)"
private let formerGateOnGitHub = "\(formerAddressOnGitHub)\(workflowInOneGate)"
private let workflowInOneGate = "/.github/workflows/gate-on-github.yml"

/// The jobs that call the workflow at `address`, as GitHub reads the workflow `workflow`. Another job's `with:` (an
/// action's) is no input of OneGate's workflow.
private func gateCalls(at address: String, in workflow: Node?) -> [Node] {
  guard case .mapping(let jobs) = yamlValue(of: "jobs", in: workflow) else { return [] }
  return entries(of: jobs).map(\.value).filter { job in
    yamlString(yamlValue(of: "uses", in: job))?.hasPrefix("\(address)@") == true
  }
}

/// The systems the gate's call gives, `systems: '["Linux"]'` (a repository on an older OneGate may give macOS too): none where the workflow calls no
/// gate-on-github.yml, or calls it by OneGate's former address, by which GitHub begins no run. Refused where the workflow does not parse, which `refuseAGateWorkflowOffTheStandard` refuses too.
func systemsOfTheGateCall(_ workflow: String) throws -> [GateSystem] {
  let parsed: Node?
  do throws(YAMLNotParsed) {
    parsed = try parsedYAML(workflow, by: .default)
  } catch {
    throw Refused(notParsedRefusal(error))
  }
  let given =
    yamlString(
      yamlValue(
        of: "systems", in: yamlValue(of: "with", in: gateCalls(at: gateOnGitHub, in: parsed).first))
    ) ?? ""
  return GateSystem.allCases.filter { given.contains("\"\($0.rawValue)\"") }
}

private func notParsedRefusal(_ error: YAMLNotParsed) -> String {
  "\(gateWorkflow) does not parse as YAML (\(error.said)), so neither OneGate nor GitHub can read it: mend it there"
}

/// The names of the events that start a workflow: its `on:` as one name, a list of names, or a mapping of them.
private func events(_ workflow: Node?) -> [String] {
  switch yamlValue(of: "on", in: workflow) {
  case .scalar(let event): [event.string]
  case .sequence(let events): events.compactMap(yamlString)
  case .mapping(let events): entries(of: events).map(\.name)
  case .alias, nil: []
  }
}

/// The repository's `gateWorkflow`, nil where it has none. One that is there and is not read, as in a folder that may not be
/// looked into, is an error and not none.
private func textOfTheGateWorkflow(in repository: String) throws(NotRead) -> String? {
  try textIfThere(ofFile: "\(repository)/\(gateWorkflow)")
}

/// Refuses a `gateWorkflow` that does not call OneGate's of the branch `released` for Linux, that gives it what it
/// does not take, or that a stranger's pull request starts, and one of a gate that names no Linux.
func refuseAGateWorkflowOffTheStandard(repository: String, systems: [GateSystem]) throws {
  guard let text = try textOfTheGateWorkflow(in: repository) else { return }
  guard systems.contains(.linux) else {
    throw Refused(
      "\(gateWorkflow) is of a gate that names no Linux, and GitHub's machines run Linux alone, as the full gate of "
        + "macOS runs on a Mac of one's own, where one-gate due names it: delete it (git rm \(gateWorkflow))"
    )
  }
  let workflow: Node?
  do throws(YAMLNotParsed) {
    workflow = try parsedYAML(text, by: .default)
  } catch {
    throw Refused(notParsedRefusal(error))
  }
  var refused: [String] = []
  let merges = workflow.map(linesOfMergeKeys(in:)) ?? []
  if !merges.isEmpty {
    refused.append(
      "\(gateWorkflow) merges a mapping by <<, on line \(merges.map(String.init).joined(separator: ", ")), which "
        + "OneGate does not read, as GitHub's reader of a workflow and YAML 1.1's parsers do not agree on it: write its "
        + "keys where it stands"
    )
  }
  let named = "\"\(GateSystem.linux.rawValue)\""
  let formerCalls = gateCalls(at: formerGateOnGitHub, in: workflow)
  let presentCall = gateCalls(at: gateOnGitHub, in: workflow).first
  let call = presentCall ?? formerCalls.first
  // no repository names a version of OneGate, so GitHub runs the one that is released
  let version = "released"
  for former in formerCalls {
    let uses = yamlValue(of: "uses", in: former)
    refused.append(
      "\(gateWorkflow):\(uses?.mark?.line ?? 0): uses: \(yamlString(uses) ?? "") names the address OneGate had before it "
        + "was renamed, which GitHub sends on for no workflow, so it begins no run: "
        + (presentCall == nil
          ? "write uses: \(gateOnGitHub)@\(version)"
          : "delete that job, as another job calls OneGate by its address of now, and one runs the gate")
    )
  }
  // the call's own permissions, or with none the workflow's, are those GitHub gives the called workflow
  let permissions =
    yamlValue(of: "permissions", in: call) ?? yamlValue(of: "permissions", in: workflow)
  let missing = [
    (
      "uses: \(gateOnGitHub)@\(version)",
      // of the former address its line above tells
      (presentCall == nil && call != nil)
        || yamlString(yamlValue(of: "uses", in: call)) == "\(gateOnGitHub)@\(version)"
    ),
    (
      "systems: '[\(named)]'",
      yamlString(yamlValue(of: "systems", in: yamlValue(of: "with", in: call))) == "[\(named)]"
    ),
    ("contents: write", yamlString(yamlValue(of: "contents", in: permissions)) == "write"),
  ].filter { !$0.1 }.map(\.0)
  if !missing.isEmpty {
    // a job's own permissions: are all it gets, so contents: write under the workflow's would give it nothing
    let whereContents =
      yamlValue(of: "permissions", in: call) == nil
      ? "under the workflow's permissions:" : "under that job's own permissions:"
    refused.append(
      "\(gateWorkflow) lacks what it is to have, for GitHub to run this gate with the OneGate "
        + "that is released on Linux, its "
        + "one system there: write \(missing.joined(separator: " and ")) in the job that calls "
        + "gate-on-github.yml (contents: write \(whereContents))")
  }
  if events(workflow).contains(where: { $0.contains("pull_request") }) {
    refused.append(
      "\(gateWorkflow) names pull_request, so a stranger's code would run with a token that writes to the repository: "
        + "start it by push to main or by a schedule alone")
  }
  for (key, taken) in [("with", inputsOfGateOnGitHub), ("secrets", secretsOfGateOnGitHub)] {
    switch yamlValue(of: key, in: call) {
    case nil:
      continue
    case .scalar(let given) where given.string.isEmpty:
      continue
    case .scalar(let given) where key == "secrets" && given.string == "inherit":
      refused.append(
        "\(gateWorkflow) gives every secret of the repository by secrets: inherit: name the one that is needed, "
          + "as secrets: and under it package-key: ${{ secrets.<its name in the repository> }}")
    case .mapping(let given):
      let unknown = entries(of: given).map(\.name).filter { !taken.contains($0) }
      if unknown.isEmpty { continue }
      refused.append(
        "\(gateWorkflow) gives \(unknown.joined(separator: ", ")) under \(key):, which gate-on-github.yml of OneGate "
          + "\(oneGateVersion) does not take, so GitHub would begin no run: it takes "
          + taken.joined(separator: ", "))
    case let given?:
      refused.append(
        "\(gateWorkflow) gives \(key): \(yamlWritten(given)), where GitHub takes a mapping of names: write \(key): and "
          + "under it each name it gives")
    }
  }
  if !(try readsNamed(repository: repository)).isEmpty {
    refused.append(
      "\(gateWorkflow) runs the gate on Linux on GitHub's machines, which have no file git ignores, and \(containerFile) "
        + "has LABEL \(labelOfReads), whose files a full run needs: drop the workflow, so one-gate due names its runs for "
        + "the Linux machine that holds them, or the label"
    )
  }
  if !refused.isEmpty { throw Refused(refused.joined(separator: "\n")) }
}

/// A private repository's full gate runs on machines of one's own alone, Linux's and macOS's, as `one-gate due` names it,
/// as GitHub's minutes for it are paid for: its `gateWorkflow` is refused. Whether origin is private is GitHub's to say at each
/// run, as `privateRepositories` lists it; where it cannot, as on GitHub's machines, the check says so and passes. A run
/// in a container does not ask it: the gate that starts the container did.
package func refuseAWorkflowOfAPrivateRepository(
  repository: String, say: (Line) -> Void,
  privateRepositories listed: () throws -> [PrivateRepository] = privateRepositoriesGitHubGives
) throws {
  guard try textOfTheGateWorkflow(in: repository) != nil else { return }
  guard let name = try originOnGitHub(of: repository) else {
    return say(.passed("gate: \(gateWorkflow) stands, and origin is no repository on GitHub"))
  }
  let privateRepositories: [PrivateRepository]
  do {
    privateRepositories = try listed()
  } catch {
    try refuseIfInterrupted()
    return say(
      .passed(
        "gate: whether \(name), whose \(gateWorkflow) stands, is private is not known, as GitHub did not say: "
          + saidOfAnEnd(by: error)
      ))
  }
  guard let itself = try privateRepository(named: name, among: privateRepositories) else {
    return say(
      .passed(
        "gate: \(name), whose \(gateWorkflow) stands, is not among the private repositories GitHub listed"
      ))
  }
  throw Refused(
    "\(gateWorkflow) is of \(name), a private repository"
      + (itself.saidOfAFormerName(name).map { " (\($0))" } ?? "")
      + ", whose full gate runs on machines of one's own alone, on Linux and on macOS, where one-gate due names it, as "
      + "GitHub's minutes for it are paid for: delete it (git rm \(gateWorkflow))"
  )
}

/// What a public repository with no `gateWorkflow` is told to write: a test holds it to the README's.
let gateWorkflowToWrite = """
  name: gate
  on:
    push:
      branches: [main]
  permissions:
    contents: write
  jobs:
    gate:
      uses: at-least/one-gate/.github/workflows/gate-on-github.yml@released
      with:
        systems: '["Linux"]'

  """

/// A public repository's full gate on Linux runs on GitHub's machines, by a `gateWorkflow` of its own: one on GitHub that
/// is not among the private ones GitHub lists, whose gate names Linux and that has none, is refused with the file to
/// write. A gate whose full run needs files git ignores (`LABEL one-gate.reads`) is left out, as GitHub's machines have
/// none of them. GitHub is asked last, where its answer decides alone; each way the check passes over a repository is
/// said.
func refuseAPublicRepositoryWithNoWorkflow(
  repository: String, systems: [GateSystem], say: (Line) -> Void,
  privateRepositories listed: () throws -> [PrivateRepository]
) throws {
  guard try textOfTheGateWorkflow(in: repository) == nil else { return }
  func passedOver(_ why: String) {
    say(.passed("gate: no \(gateWorkflow) stands, and none is asked for, as \(why)"))
  }
  guard let name = try originOnGitHub(of: repository) else {
    return passedOver("origin is no repository on GitHub")
  }
  guard systems.contains(.linux) else {
    return passedOver("the gate names no Linux, the one system GitHub's machines run (\(name))")
  }
  guard try readsNamed(repository: repository).isEmpty else {
    return passedOver(
      "\(containerFile) has LABEL \(labelOfReads), whose files a full run needs and GitHub's machines lack: \(name)'s "
        + "full gate on Linux runs on a machine of one's own, where one-gate due names it")
  }
  let privateRepositories: [PrivateRepository]
  do {
    privateRepositories = try listed()
  } catch {
    try refuseIfInterrupted()
    return say(
      .passed(
        "gate: no \(gateWorkflow) stands, and whether \(name) is public, so that it is to have one, is not known, as "
          + "GitHub did not say: \(saidOfAnEnd(by: error))"))
  }
  if let itself = try privateRepository(named: name, among: privateRepositories) {
    return passedOver(
      "\(itself.said(of: name)): its full gate on Linux runs on a machine of one's own, where one-gate due names "
        + "it")
  }
  throw Refused(
    "\(name) is not among the private repositories GitHub lists for the account gh is logged in as, so it is taken for a "
      + "public one, whose full gate on Linux runs on GitHub's machines, and it has no \(gateWorkflow).\n"
      + "Where it is private all the same, write no such file: origin has an address from before it moved (git remote "
      + "set-url origin <its address now>), or that account does not see it (gh auth status).\n"
      + "Where it is public, write \(gateWorkflow), as\n\(gateWorkflowToWrite)"
      + "A gate whose packages come from a private repository gives package-key too, and one whose full run needs files git "
      + "ignores names them by LABEL \(labelOfReads) in \(containerFile) and has no such workflow: "
      + "https://github.com/at-least/one-gate#where-the-full-gate-runs"
  )
}

/// `listed`, asked at its first call alone: the later ones are given what it answered, or the error it threw.
func askedOnce(
  _ listed: @escaping () throws -> [PrivateRepository]
) -> () throws -> [PrivateRepository] {
  var answer: Result<[PrivateRepository], any Error>?
  return {
    let known = answer ?? Result { try listed() }
    answer = known
    return try known.get()
  }
}
