/// A repository's description of its gate, at its root.
package let descriptionFile = "onegate.json"

/// What holds keys in `onegate.json`.
enum DescribedPlace: String, CaseIterable, Sendable {
  case file = "the file"
  case part = "a part"
  case check = "a check"
  case step = "a step"
  case ships = "\"ships\""
}

/// Each key `onegate.json` takes, the places it stands in and how it is written. The reader knows no key but by this
/// table, so one that is not here is refused.
enum DescriptionKey: String, CaseIterable, Sendable {
  case systems
  case lock
  case frozen
  case simulatorKeepers = "simulator-keepers"
  case parts

  case part
  case checks
  case steps

  case check
  case step
  case run
  case inFolder = "in"
  case environment
  case stopsAfter = "stops-after"
  case stopsWhenSilent = "stops-when-silent"
  case onlyOn = "only-on"
  case onlyInAll = "only-in-all"
  case reads
  case alwaysRuns = "always-runs"
  case ships
  case needs
  case testedBy = "tested-by"
  case simulator
  case under
  case mustFail = "must-fail"
  case prints
  case leavesUnchanged = "leaves-unchanged"
  case says
  case why
  case fix

  case files

  var places: Set<DescribedPlace> {
    switch self {
    case .systems, .lock, .frozen, .simulatorKeepers, .parts: [.file]
    case .part, .checks, .steps: [.part]
    case .check: [.check]
    case .step, .onlyInAll, .reads, .alwaysRuns, .ships, .needs: [.step]
    case .run, .inFolder, .environment, .stopsAfter, .stopsWhenSilent, .simulator, .under,
      .mustFail, .prints,
      .leavesUnchanged, .says, .fix:
      [.check, .step]
    case .onlyOn, .why: [.part, .check, .step]
    case .testedBy: [.check, .step, .ships]
    case .files: [.ships]
    }
  }

  /// The key with a value of its type, as a refusal shows what to write.
  var example: String {
    switch self {
    case .systems: #""systems": ["linux", "macOS"]"#
    case .lock: #""lock": "example""#
    case .frozen: #""frozen": { "server/migrations/0001.sql": "<its SHA-256>" }"#
    case .simulatorKeepers: #""simulator-keepers": ["scripts/simulators.sh"]"#
    case .parts: #""parts": [{ "part": "server", "steps": [ … ] }]"#
    case .part: #""part": "server""#
    case .checks:
      #""checks": [{ "check": "build", "run": ["swift", "build"], "fix": "mend the errors above" }]"#
    case .steps:
      #""steps": [{ "step": "unit", "run": ["scripts/test.sh"], "reads": ["server"], "fix": "mend the test" }]"#
    case .check: #""check": "build""#
    case .step: #""step": "unit""#
    case .run: #""run": ["scripts/test.sh", "--all"]"#
    case .inFolder: #""in": "server""#
    case .environment: #""environment": { "TZ": "UTC" }"#
    case .stopsAfter: #""stops-after": 600"#
    case .stopsWhenSilent: #""stops-when-silent": 600"#
    case .onlyOn: #""only-on": "linux""#
    case .onlyInAll: #""only-in-all": true"#
    case .reads: #""reads": ["server", "README.md"]"#
    case .alwaysRuns: #""always-runs": true"#
    case .ships: #""ships": { "files": ["server/.build/release/server"], "tested-by": ["smoke"] }"#
    case .needs: #""needs": ["release-build"]"#
    case .testedBy: #""tested-by": ["unit"]"#
    case .simulator: #""simulator": "iPhone 17""#
    case .under: #""under": ["scripts/with-database.sh"]"#
    case .mustFail: #""must-fail": true"#
    case .prints: #""prints": ["error: no such member"]"#
    case .leavesUnchanged: #""leaves-unchanged": ["server/API.generated.swift"]"#
    case .says: #""says": "news: ""#
    case .why: #""why": "its tests read README.md's example""#
    case .fix: #""fix": "mend what the compiler says above""#
    case .files: #""files": ["server/.build/release/server"]"#
    }
  }

  static func taken(in place: DescribedPlace) -> [DescriptionKey] {
    allCases.filter { $0.places.contains(place) }
  }
}

/// The name nearest to `written` among `names`, nil where none is near: a letter left out, added or changed, or a few in
/// a long name.
func nearest(to written: String, among names: [String]) -> String? {
  let near = names.map { (name: $0, distance: distance(from: written, to: $0)) }
    .min { $0.distance < $1.distance }
  guard let near, near.distance <= max(1, near.name.count / 3) else { return nil }
  return near.name
}

/// How many letters are added, taken out or changed to make one of the other, the case aside.
private func distance(from one: String, to other: String) -> Int {
  let (one, other) = (Array(one.lowercased()), Array(other.lowercased()))
  var row = Array(0...other.count)
  for (i, letter) in one.enumerated() {
    var before = row[0]
    row[0] = i + 1
    for (j, against) in other.enumerated() {
      let changed = before + (letter == against ? 0 : 1)
      before = row[j + 1]
      row[j + 1] = min(changed, row[j] + 1, before + 1)
    }
  }
  return row[other.count]
}
