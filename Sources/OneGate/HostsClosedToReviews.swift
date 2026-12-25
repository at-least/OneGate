import Foundation

/// What keeps a review in its sandbox from the hosts that the repository closes to every review: the sandbox's /etc/hosts is a
/// file of the review's own, by which the system's resolver gives each of them an address on which nothing answers.
struct ClosedHosts: Equatable {
  /// Their names, one at the least.
  let hosts: [String]
  /// Origin's default branch and its last commit, where the list was read, as `refs/remotes/origin/main at 0123456789ab`.
  let readAt: String
  /// The bytes of the sandbox's /etc/hosts.
  let file: Data

  /// What a reviewer is told of them, whatever it reviews, a paragraph of its prompt.
  var told: String {
    """
    These hosts are closed to every review of this repository, by "\(DescriptionKey.hostsClosedToReviews.rawValue)" of \
    \(descriptionFile) on its default branch: \(hosts.joined(separator: ", ")). In your sandbox nothing answers at their names, by \
    intent: that is no fault of what you review. Run no test and no script against them in another way either, as by an \
    address, by a DNS server that you ask yourself, or through a host in between. A point that only a request to one of them \
    could settle is reported as not checked, with that reason.
    """
  }
}

/// The hosts that `clone`'s repository closes to its reviews, for a review that is about to begin there, once origin was
/// fetched: nil where it closes none. The list is read at origin's default branch as it is now, never at the commit under
/// review, which could take a host out for its own review. Refused, so that no review begins, where it cannot be read or is
/// written wrong, as that is a fault of the default branch and none of what is to be reviewed, whose failure would be noted
/// on origin and wait a day though the list was mended; and where this machine's resolver would not go by the sandbox's file.
/// `machinesHosts` and `lookupOrder` are the machine's own files.
func closedHosts(
  of clone: String, machinesHosts: String = "/etc/hosts",
  lookupOrder: String = "/etc/nsswitch.conf"
) throws -> ClosedHosts? {
  let (branch, tip) = try defaultBranch(of: clone)
  let readAt = "\(branch) at \(tip.prefix(12))"
  let hosts: [String]
  do { hosts = try hostsClosedToReviews(at: tip, in: clone) } catch {
    try refuseIfInterrupted()
    throw Refused(
      "which hosts are closed to the reviews of \(clone) is not known, so none is begun, as \(descriptionFile) of \(readAt) "
        + "does not say: \(error)\nmend it on that branch and push it, then run the command again")
  }
  guard !hosts.isEmpty else { return nil }
  let order = try bytesWhereItStands(lookupOrder).map { String(decoding: $0, as: UTF8.self) }
  if let why = whyTheHostsFileIsNotAskedFirst(by: order) {
    throw Refused(
      "\(readAt) closes \(hosts.joined(separator: ", ")) to the reviews of \(clone), by the file /etc/hosts of a review's "
        + "sandbox, and on this machine that would hold nothing, so none is begun: \(lookupOrder) \(why): write its line of hosts "
        + "with files first and no [ ] after it, as hosts: files dns")
  }
  return ClosedHosts(
    hosts: hosts, readAt: readAt,
    file: hostsFile(of: try bytesWhereItStands(machinesHosts) ?? Data(), closing: hosts))
}

/// The list as `commit` of `clone` has it, none where that has no `one-gate.json`.
private func hostsClosedToReviews(at commit: String, in clone: String) throws -> [String] {
  // it fails where the clone lacks the tree, of which a git rev-parse says as of a file that is not there
  let listed = try answer(
    git(["ls-tree", "--format=%(objecttype)", commit, "--", descriptionFile]), in: clone)
  if listed.isEmpty { return [] }
  guard listed == "blob" else { throw Refused("\(descriptionFile) is a \(listed) and no file") }
  let text = try answer(git(["cat-file", "blob", "\(commit):\(descriptionFile)"]), in: clone)
  return try hostsClosedToReviews(ofTheDescription: Data(text.utf8))
}

/// The bytes of a file of the machine, nil where there is none.
private func bytesWhereItStands(_ path: String) throws -> Data? {
  guard FileManager.default.fileExists(atPath: path) else { return nil }
  return try Data(contentsOf: URL(fileURLWithPath: path))
}

/// Why a resolver that goes by `order`, the text of /etc/nsswitch.conf, may give a host of /etc/hosts another address than that
/// file does; nil where the file is asked before anything else and what it answers is the end of it. Whatever stands before it
/// could answer first, and an action in brackets after it can have the next be asked all the same.
func whyTheHostsFileIsNotAskedFirst(by order: String?) -> String? {
  guard let order else { return "is not there" }
  let lines = order.split(whereSeparator: \.isNewline).map {
    $0.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces)
  }.filter { $0.wholeMatch(of: /hosts\s*:.*/) != nil }
  if lines.isEmpty { return "has no line of hosts" }
  // of several each, so that it is all one which of them the resolver goes by
  let wrong = lines.first { line in
    let asked = line.drop { $0 != ":" }.dropFirst().replacing("[", with: " [")
      .split(whereSeparator: \.isWhitespace)
    return asked.first != "files" || asked.dropFirst().first?.hasPrefix("[") == true
  }
  return wrong.map { "says \($0)" }
}

/// The machine's /etc/hosts, `machines`, with `hosts` closed: its lines as they are, but for the names of those hosts, as the
/// resolver gives the address of an earlier line too; and after them each host at 0.0.0.0 and at ::. The name stands there with
/// a dot at its end too, by which it is the same host, and which the resolver looks for as it is written.
func hostsFile(of machines: Data, closing hosts: [String]) -> Data {
  let closed = Set(hosts.flatMap { [$0, "\($0)."] })
  let lineEnd = UInt8(ascii: "\n")
  var made = Data()
  // by bytes, as a comment may be of any encoding
  for line in machines.split(separator: lineEnd, omittingEmptySubsequences: false) {
    guard let kept = withoutNames(closed, in: line) else { continue }
    made.append(kept)
    made.append(lineEnd)
  }
  // what follows the last line's end is no line
  if machines.isEmpty || machines.last == lineEnd { made.removeLast() }
  for host in hosts {
    for address in ["0.0.0.0", "::"] { made.append(Data("\(address) \(host) \(host).\n".utf8)) }
  }
  return made
}

/// `line` of a hosts file without the names that are `closed`, in letters of either case: as it is where it has none of them, nil
/// where it gives no other name.
private func withoutNames(_ closed: Set<String>, in line: Data) -> Data? {
  let end = line.firstIndex(of: UInt8(ascii: "#")) ?? line.endIndex
  // the C library's isspace
  let words = line[..<end].split { $0 == 32 || (9...13).contains($0) }
  let names = words.dropFirst()
  let kept = names.filter { !closed.contains(String(decoding: $0, as: UTF8.self).lowercased()) }
  if kept.count == names.count { return line }
  guard !kept.isEmpty else { return nil }
  let comment = line[end...]
  return Data((words.prefix(1) + kept).joined(separator: [32]))
    + (comment.isEmpty ? comment : [32] + comment)
}
