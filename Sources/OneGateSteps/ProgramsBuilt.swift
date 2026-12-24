import Foundation

/// The programs, libraries and bundles that a build for tests left, by which a report of a crash is told to be of it: a
/// process may crash in any of them, and one of this build may hold no test bundle, as a tool of its own.
struct ProgramsBuilt {
  /// The UUID of each, for each processor it was built for, in small letters, as a report names what a process had loaded.
  private var ids: Set<String> = []
  /// Those of the programs of the test bundles among them.
  private var idsOfTheTests: Set<String> = []
  /// The names of those of which not every processor's UUID is known: a crash in one is told by the name alone.
  private var namesOfThoseWithNone: Set<String> = []
  /// The names of all.
  private(set) var names: Set<String> = []

  /// Of the build in `derivedData`. It throws where a test bundle has no program or its program no UUID, as nothing tells
  /// then whether a crash was of it, and where one cannot be read.
  init(in derivedData: String) throws {
    let products = "\(derivedData)/Build/Products"
    let files = FileManager.default
    let paths = files.enumerator(atPath: products)?.compactMap { $0 as? String } ?? []
    let bundles = paths.filter { $0.hasSuffix(".xctest") }
    if bundles.isEmpty { throw Refused("\(products) holds no test bundle, \(Self.isTold)") }
    for path in paths where !isXcodesRunner(path, holding: bundles) {
      let file = "\(products)/\(path)"
      guard try files.attributesOfItem(atPath: file)[.type] as? FileAttributeType == .typeRegular,
        let program = try identifiers(ofTheProgram: file)
      else { continue }
      let name = (path as NSString).lastPathComponent
      names.insert(name)
      ids.formUnion(program.ids)
      if program.lacksOne { namesOfThoseWithNone.insert(name) }
    }
    for bundle in bundles {
      guard let program = Bundle(path: "\(products)/\(bundle)")?.executablePath else {
        throw Refused("\(products)/\(bundle) holds no program, \(Self.isTold)")
      }
      guard let read = try identifiers(ofTheProgram: program), !read.lacksOne else {
        throw Refused(
          "\(program) names no UUID, or none for one of the processors it is for, \(Self.isTold)")
      }
      idsOfTheTests.formUnion(read.ids)
    }
  }

  private static let isTold = "by which a report is told to be of these tests or not"

  /// Whether a process that had `image` loaded ran something of this build.
  func hold(_ image: CrashReport.Image) -> Bool {
    if let id = image.uuid?.lowercased(), ids.contains(id) { return true }
    return image.name.map(namesOfThoseWithNone.contains) ?? false
  }

  /// Whether `image` is the program of a test bundle, and so whether the process that had it loaded held tests.
  func isOfTheTests(_ image: CrashReport.Image) -> Bool {
    image.uuid.map { idsOfTheTests.contains($0.lowercased()) } ?? false
  }
}

/// Whether `path` is the program of the app `<target>-Runner.app` that runs the UI tests of the bundle `<target>.xctest` in
/// it: Xcode's own XCTRunner under another name, and so of one UUID in each repository's build, as was seen with Xcode 27.2
/// for macOS and for the iOS simulator. A crash in what it runs is told by the bundle.
private func isXcodesRunner(_ path: String, holding bundles: [String]) -> Bool {
  let suffix = "-Runner"
  let name = (path as NSString).lastPathComponent
  guard name.hasSuffix(suffix),
    let app = ["\(name).app/\(name)", "\(name).app/Contents/MacOS/\(name)"].first(where: {
      path.hasSuffix($0)
    }).map({ "\(path.dropLast($0.count))\(name).app/" })
  else { return false }
  let bundle = "/PlugIns/\(name.dropLast(suffix.count)).xctest"
  return bundles.contains { $0.hasPrefix(app) && $0.hasSuffix(bundle) }
}

/// How much of a program its load commands may take, by far more than any has: past it they are not read.
private let bytesOfLoadCommandsRead = 1 << 20

/// The UUIDs a linker gave a program, library or bundle.
struct IdentifiersOfAProgram: Equatable {
  /// One for each processor it is for, in small letters.
  var ids: [String] = []
  /// Whether it has none for some processor, or that cannot be read, as of a file cut short.
  var lacksOne = false
}

/// The UUIDs of the program, library or bundle in `file`; nil for any other file, an object file among them, which no
/// process loads.
///
/// They are read as <mach-o/loader.h> and <mach-o/fat.h> have them, and not asked of dwarfdump, so that no answer is
/// waited for, and each file is told apart from one that it says nothing of.
func identifiers(ofTheProgram file: String) throws -> IdentifiersOfAProgram? {
  let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: file))
  defer { try? handle.close() }
  func bytes(_ count: Int, at offset: UInt64) throws -> [UInt8]? {
    try handle.seek(toOffset: offset)
    let read = try handle.read(upToCount: count) ?? Data()
    return read.count == count ? [UInt8](read) : nil
  }
  func number(_ bytes: some Collection<UInt8>) -> UInt64 {
    bytes.reduce(0) { $0 << 8 | UInt64($1) }
  }
  /// The program for one processor that begins at `start`, its UUID nil where it has none or is cut short; nil of what is
  /// no program.
  func identifier(at start: UInt64) throws -> (isLoaded: Bool, id: String?)? {
    guard let magic = try bytes(4, at: start) else { return (true, nil) }
    guard [0xfeed_facf, 0xfeed_face].contains(number(magic.reversed())) else { return nil }
    guard let header = try bytes(28, at: start) else { return (true, nil) }
    func field(_ index: Int) -> UInt64 { number(header[index * 4..<index * 4 + 4].reversed()) }
    let sizeOfHeader: UInt64 = field(0) == 0xfeed_facf ? 32 : 28
    // a program, a dynamic library and a bundle
    guard [2, 6, 8].contains(field(3)) else { return (false, nil) }
    let size = Int(field(5))
    guard size <= bytesOfLoadCommandsRead, let commands = try bytes(size, at: start + sizeOfHeader)
    else { return (true, nil) }
    var at = 0
    while at + 8 <= commands.count {
      let kind = number(commands[at..<at + 4].reversed())
      let length = Int(number(commands[at + 4..<at + 8].reversed()))
      guard length >= 8, at + length <= commands.count else { break }
      if kind == 0x1b, length >= 24 {
        let hex = commands[at + 8..<at + 24].map { byte in
          String(byte >> 4, radix: 16) + String(byte & 15, radix: 16)
        }
        let parts = [0..<4, 4..<6, 6..<8, 8..<10, 10..<16]
        return (true, parts.map { hex[$0].joined() }.joined(separator: "-"))
      }
      at += length
    }
    return (true, nil)
  }
  // a file that holds less is no program, and what a table names is one, though it be cut short before it
  guard try bytes(4, at: 0) != nil else { return nil }
  var starts: [UInt64] = [0]
  if let head = try bytes(8, at: 0) {
    let magic = number(head[0..<4])
    if magic == 0xcafe_babe || magic == 0xcafe_babf {
      let count = Int(number(head[4..<8]))
      // a Java class begins alike, with its version there, which is 45 at the least
      guard count < 45 else { return nil }
      // of each, the bytes of its entry, and of the offset it has there after two numbers of the processor
      let (size, width) = magic == 0xcafe_babe ? (20, 4) : (32, 8)
      guard let table = try bytes(count * size, at: 8) else {
        return IdentifiersOfAProgram(lacksOne: true)
      }
      starts = (0..<count).map { number(table[($0 * size + 8)..<($0 * size + 8 + width)]) }
    }
  }
  let found = try starts.compactMap(identifier(at:)).filter(\.isLoaded)
  if found.isEmpty { return nil }
  return IdentifiersOfAProgram(
    ids: found.compactMap(\.id), lacksOne: found.contains { $0.id == nil })
}
