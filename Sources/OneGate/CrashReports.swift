import Foundation

/// The program macOS starts to write the report of a crash, and only for as long as it writes it.
private let reportWriter = "ReportCrashService"
private let secondsForAReport = 60

/// The newest reports of macOS, of a crash since `start` of a process that held one of the test bundles built in
/// `derivedData`, by the file of each. A process that crashes as it exits, after its last test, is told by its report
/// alone: xcodebuild ends with 0, and neither its lines nor its result bundle name the crash. `say` is told where the
/// reports were not yet whole.
func reportsOfCrashes(inTestsBuiltIn derivedData: String, since start: Date, say: (String) -> Void)
  throws -> [String]
{
  let limit = ContinuousClock.now + .seconds(secondsForAReport)
  while try answer(["ps", "-axo", "comm="], stoppingAfter: 60).contains(reportWriter) {
    guard ContinuousClock.now < limit else {
      say(
        "macOS was still writing the report of a crash after \(secondsForAReport) s: whether a process of these tests "
          + "crashed as it exited is not known")
      break
    }
    usleep(100_000)
  }
  let reports = try crashReports(
    in: "\(NSHomeDirectory())/Library/Logs/DiagnosticReports", since: start)
  if reports.isEmpty { return [] }
  let bundles = testBundles(in: "\(derivedData)/Build/Products")
  if bundles.isEmpty { return [] }
  let ids = buildIdentifiers(
    printedByDwarfdump: try answer(["xcrun", "dwarfdump", "--uuid"] + bundles, stoppingAfter: 60))
  return reports.filter { report in
    // one may be put away meanwhile
    let text = (try? String(contentsOfFile: report, encoding: .utf8))?.lowercased() ?? ""
    return ids.contains { text.contains($0) }
  }
}

/// The files of `folder` that hold a crash and were written since `start`. A Mac that never wrote one has no such folder.
func crashReports(in folder: String, since start: Date) throws -> [String] {
  let files = FileManager.default
  guard files.fileExists(atPath: folder) else { return [] }
  return try files.contentsOfDirectory(atPath: folder).filter { $0.hasSuffix(".ips") }.map {
    "\(folder)/\($0)"
  }.filter { path in
    // one may be put away meanwhile
    guard let written = try? files.attributesOfItem(atPath: path)[.modificationDate] as? Date
    else { return false }
    return written >= start
  }.sorted()
}

/// The program of each test bundle in `folder`, the one of an app that hosts its tests inside that app: of all a test
/// process loads, this alone is no other project's too, as each loads Xcode's own libraries.
private func testBundles(in folder: String) -> [String] {
  let paths = FileManager.default.enumerator(atPath: folder)?.compactMap { $0 as? String } ?? []
  return paths.filter { $0.hasSuffix(".xctest") }.compactMap {
    Bundle(path: "\(folder)/\($0)")?.executablePath
  }.sorted()
}

/// By which a report names a program it was built as, for each processor it was built for: the path beside it is cut
/// short, as `/Users/USER/*/ProbeTests`.
func buildIdentifiers(printedByDwarfdump text: String) -> [String] {
  text.split(separator: "\n").compactMap { line in
    line.firstMatch(of: /^UUID: ([0-9A-F-]{36})\s/).map { $0.output.1.lowercased() }
  }
}
