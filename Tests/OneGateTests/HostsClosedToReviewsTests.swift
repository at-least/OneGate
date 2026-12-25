import Foundation
import OneGateFixtures
import Testing

@testable import OneGate
@testable import OneGateSteps

private func description(closing list: String) -> String {
  "{\n  \"systems\": [\"linux\"],\n  \"hosts-closed-to-reviews\": \(list)\n}\n"
}

private func closing(_ list: String) throws -> [String] {
  try hostsClosedToReviews(ofTheDescription: Data(description(closing: list).utf8))
}

/// A mistaken entry closes nothing, as the file that a sandbox finds a host by knows names alone, each whole, so it is refused
/// with the text to write.
@Test(
  arguments: [
    (
      "API.Example.com", "in small letters, with no scheme, port or path: write \"api.example.com\""
    ),
    ("https://api.example.com", "with no scheme, port or path: write \"api.example.com\""),
    ("https://me@api.example.com:8443/v1?a=b", "path: write \"api.example.com\""),
    ("api.example.com:443", "path: write \"api.example.com\""),
    ("api.example.com/v1", "path: write \"api.example.com\""),
    ("api.example.com.", "path: write \"api.example.com\""),
    (" api.example.com", "path: write \"api.example.com\""),
    ("*.example.com", "knows no *: write each host that it stands for by its whole name"),
    ("*", "knows no *: write each host"),
    ("203.0.113.7", "which is an address, and"), ("203.0.113.7:443", "which is an address, and"),
    ("https://203.0.113.7/v1", "which is an address, and"), ("127.1", "which is an address, and"),
    ("0x7f000001", "which is an address, and"), ("2001:db8::7", "which is an address, and"),
    ("https://[2001:db8::7]:443", "which is an address, and"),
    ("localhost", "which is the sandbox itself"), ("localhost:8080", "which is the sandbox itself"),
    ("api example.com", "write its name as DNS has it"), ("api..example.com", "write its name as"),
    ("-api.example.com", "write its name as DNS has it"), ("kité.example", "write its name as"),
    ("https://", "write its name as DNS has it"),
    (String(repeating: "a", count: 64) + ".example", "write its name as DNS has it"),
  ])
func anEntryThatIsNoHostsNameIsRefusedWithTheTextToWrite(entry: String, said: String) throws {
  let refused = #expect(throws: Refused.self) { _ = try closing("[\"\(entry)\"]") }
  let text = refused?.description ?? ""
  #expect(
    text.hasPrefix("one-gate.json:3: \"hosts-closed-to-reviews\" of the file names \"\(entry)\", "),
    "\(text)")
  #expect(text.contains(said), "\(text)")
}

/// An entry given twice, and a list that is none, are refused, each at its own line and all at once.
@Test(arguments: [
  (
    "[\n\"a.example\",\n\"b.example\",\n\"a.example\"]",
    "one-gate.json:6: \"hosts-closed-to-reviews\" of the file names \"a.example\" twice: delete one"
  ),
  ("[]", "one-gate.json:3: \"hosts-closed-to-reviews\" of the file is a list, empty, and takes"),
  ("\"a.example\"", "is the string \"a.example\", and takes a list that is not empty: write it as"),
  ("[\"a.example\", \"\"]", "holds the string \"\", empty, and takes a list of hosts' names"),
  ("[1,\n\"localhost\"]", "holds the number 1, and takes a list of hosts' names, none empty"),
  ("[1,\n\"localhost\"]", "\none-gate.json:4: "),
])
func aListOfHostsWrittenWrongIsRefused(list: String, said: String) throws {
  let refused = #expect(throws: Refused.self) { _ = try closing(list) }
  #expect(refused?.description.contains(said) == true, "\(refused?.description ?? "")")
}

/// The gate's own reader refuses what the reviews do, so that no such list comes to a default branch by a gate that passed.
@Test func theGateRefusesAMistakenHostToo() {
  let text = description(closing: "[\"*.example.com\"]")
  let refused = #expect(throws: Refused.self) {
    _ = try OneGateSteps.description(reading: Data(text.utf8), files: [])
  }
  #expect(
    refused?.description.contains("one-gate.json:3: \"hosts-closed-to-reviews\" of the file names ")
      == true, "\(refused?.description ?? "")")
}

/// The machine's lines stay as they are, in whatever encoding, but for a closed host's name, whose address there the resolver
/// would give beside the one that closes it: of a line that gives other names too those stay.
@Test func theHostsFileOfASandboxHasTheMachinesLinesAndClosesEachHost() {
  let machines =
    Data(
      """
      # the machine's own
      127.0.0.1\tlocalhost
      ::1 localhost ip6-localhost

      192.0.2.1  API.Example.com   other  other.example # api.example.com stands here
      192.0.2.2 api.example.com
      192.0.2.3 api.example.com.
      192.0.2.4 not-api.example.com api.example.com.other

      """.utf8) + [0x23, 0xE9, 0x0A] + Data("192.0.2.5\tb.example\r".utf8)
  let made = hostsFile(of: machines, closing: ["api.example.com", "b.example"])
  let wanted =
    Data(
      """
      # the machine's own
      127.0.0.1\tlocalhost
      ::1 localhost ip6-localhost

      192.0.2.1 other other.example # api.example.com stands here
      192.0.2.4 not-api.example.com api.example.com.other

      """.utf8) + [0x23, 0xE9, 0x0A]
    + Data(
      """
      0.0.0.0 api.example.com api.example.com.
      :: api.example.com api.example.com.
      0.0.0.0 b.example b.example.
      :: b.example b.example.

      """.utf8)
  #expect(made == wanted, "\(String(decoding: made, as: UTF8.self))")
}

/// A machine's file with no end of its last line, one with, and none at all: nothing of it is joined to a line that closes.
@Test(arguments: [("192.0.2.1 a", "192.0.2.1 a\n"), ("192.0.2.1 a\n", "192.0.2.1 a\n"), ("", "")])
func theLinesThatCloseAHostStandAlone(machines: String, kept: String) {
  let made = hostsFile(of: Data(machines.utf8), closing: ["b.example"])
  #expect(
    String(decoding: made, as: UTF8.self)
      == "\(kept)0.0.0.0 b.example b.example.\n:: b.example b.example.\n")
}

/// The file holds a host only where nothing else is asked before it, nor after it once it answered.
@Test(
  arguments: [
    ("hosts: files dns", nil),
    ("  hosts :\tfiles mdns4_minimal [NOTFOUND=return] dns # dns first", nil),
    ("passwd: files\nhosts: files\n", nil),
    ("hosts: dns files", "says hosts: dns files"),
    ("hosts: resolve [!UNAVAIL=return] files dns", "says hosts: resolve"),
    ("hosts: files [SUCCESS=continue] dns", "says hosts: files ["),
    ("hosts: files[SUCCESS=continue] dns", "says hosts: files["),
    ("hosts: files dns\nhosts: dns files", "says hosts: dns files"),
    ("hosts:", "says hosts:"), ("hosts: # files", "says hosts:"),
    ("#hosts: files dns\nnetworks: files", "has no line of hosts"), (nil, "is not there"),
  ] as [(String?, String?)])
func aResolverThatAsksAnythingBeforeTheHostsFileIsTold(order: String?, said: String?) {
  let why = whyTheHostsFileIsNotAskedFirst(by: order)
  if let said { #expect(why?.hasPrefix(said) == true, "\(why ?? "")") } else { #expect(why == nil) }
}

/// `work` is given a clone whose origin has `files` on its default branch, and a folder for the machine's own files.
private func withAClone(
  of files: [String: String], _ work: (_ clone: String, _ folder: String) throws -> Void
) throws {
  try inRepository(files.merging(["README.md": "a\n"]) { $1 }) { clone in
    let folder = "\(clone)/.."
    let origin = "\(folder)/origin.git"
    try git(["clone", "--quiet", "--bare", clone, origin], in: clone)
    try git(["remote", "add", "origin", origin], in: clone)
    try git(["fetch", "--quiet", "origin"], in: clone)
    try git(["remote", "set-head", "origin", "main"], in: clone)
    try write(["hosts": "192.0.2.1 a.example kite\n", "order": "hosts: files dns\n"], in: folder)
    try work(clone, folder)
  }
}

/// A repository that closes no host is reviewed as before, whatever the machine's resolver asks.
@Test(arguments: [[:], ["one-gate.json": "{\n  \"systems\": [\"linux\"]\n}\n"]])
func aRepositoryWithNoListClosesNoHost(files: [String: String]) throws {
  try withAClone(of: files) { clone, folder in
    try write(["order": "hosts: dns files\n"], in: folder)
    #expect(try closedHosts(of: clone, lookupOrder: "\(folder)/order") == nil)
  }
}

/// The list is origin's default branch's: what the checkout's files and its own commits say, of which one may be under review,
/// counts for nothing. The reviewer is told the hosts, that nothing answers by intent, and what to do with a point that hangs on
/// one.
@Test func theHostsAreThoseOfOriginsDefaultBranch() throws {
  try withAClone(of: ["one-gate.json": description(closing: "[\"a.example\", \"b.example\"]")]) {
    clone, folder in
    try write(["one-gate.json": description(closing: "[\"b.example\"]")], in: clone)
    try commit("A host is taken out", in: clone)
    let closed = try #require(
      try closedHosts(
        of: clone, machinesHosts: "\(folder)/hosts", lookupOrder: "\(folder)/order"))
    #expect(closed.hosts == ["a.example", "b.example"])
    #expect(closed.readAt.hasPrefix("refs/remotes/origin/main at "))
    #expect(
      String(decoding: closed.file, as: UTF8.self)
        == "192.0.2.1 kite\n0.0.0.0 a.example a.example.\n:: a.example a.example.\n"
        + "0.0.0.0 b.example b.example.\n:: b.example b.example.\n")
    for said in [
      "on its default branch: a.example, b.example. ", "nothing answers at their names, by intent",
      "Run no test and no script against them in another way", "is reported as not checked",
    ] { #expect(closed.told.contains(said), "\(closed.told)") }
  }
}

/// On a machine whose resolver asks DNS first the sandbox's file would hold nothing, so no review begins there.
@Test(arguments: ["hosts: dns files\n", nil])
func aMachineWhoseResolverDoesNotAskTheFilesFirstBeginsNoSuchReview(order: String?) throws {
  try withAClone(of: ["one-gate.json": description(closing: "[\"a.example\"]")]) { clone, folder in
    let file = "\(folder)/order"
    try FileManager.default.removeItem(atPath: file)
    if let order { try write(["order": order], in: folder) }
    let refused = #expect(throws: Refused.self) {
      _ = try closedHosts(of: clone, lookupOrder: file)
    }
    let text = refused?.description ?? ""
    #expect(
      text.contains("so none is begun: \(file) \(order == nil ? "is not" : "says")"), "\(text)")
    #expect(text.contains("closes a.example to the reviews of \(clone)"), "\(text)")
    #expect(text.contains("as hosts: files dns"), "\(text)")
  }
}

/// A file of the machine at a place that a review has a mount of its own for is bound no more, as systemd would take one of the
/// two and say nothing.
@Test func aSandboxHasOneFileOfHostsItsOwnWhereHostsAreClosed() throws {
  func words(_ mounts: [Mount]) throws -> [String] {
    try ReviewSandbox(
      unit: "one-gate-review-1-a", home: "/home/kite", mounts: mounts, workdir: "/",
      path: "/usr/bin",
      variables: [], ofTheManager: [], bound: 60
    ).words(["fake"])
  }
  func holding(_ words: [String]) -> [String] { words.filter { $0.contains("/etc/hosts") } }
  let machines = try #require(holding(try words([])).first)
  #expect(machines.hasPrefix("BindReadOnlyPaths=/usr "))
  #expect(machines.contains(" -/etc/hosts "))
  let own = Mount(on: "/a/hosts", at: "/etc/hosts", readOnly: true)
  #expect(holding(try words([own])) == ["BindReadOnlyPaths=/a/hosts:/etc/hosts"])
  #expect(try words([own]).contains(machines.replacing(" -/etc/hosts", with: "")))
}
