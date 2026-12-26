import Foundation

/// How much of its command a holder says of itself, counted once its keys are told by their kinds.
package let charactersOfAHoldersCommand = 300

/// Who holds a lock of OneGate's, by the words that the holder itself wrote: `FilesOfALock.theHolder()` answers one for as long as it
/// lives and holds the lock, and none after.
struct HolderOfALock: Codable, Equatable, Sendable {
  /// What it does as it writes this, and since when.
  struct Work: Codable, Equatable, Sendable {
    /// `in the step app/unit`, `after the check app/build`.
    let text: String
    let since: Date
    /// The file in which a gate that the holder started says what that one does.
    let inside: String?

    /// What each gate that goes on for the holder says of itself, the one in a container within that of the one that started
    /// it: ` (there, in the run in the container gate-7-a (there, in the step app/unit))`.
    var saidInside: String {
      guard let inside else { return "" }
      return [inside, placeFurtherIn(than: inside)].compactMap {
        firstLines(ofFile: $0).first.map { onOneLineWithoutKeys(String($0)) }
      }.reversed().reduce("") { " (there, \($1)\($0))" }
    }
  }

  /// As it was typed, with no variable of the environment, each key in it told by its kind, and cut where it is long.
  let command: String
  let process: Int32
  /// The set of numbers that `process` is one of (`numbersOfProcesses`).
  let numbers: String
  /// The one it is in, each key in its path told by its kind too.
  let folder: String
  /// When it took the lock.
  let since: Date
  let work: Work?

  /// This process, which took the lock at `since`.
  static func thisProcess(since: Date, work: Work?) -> HolderOfALock {
    let (command, leavesOut) = cutWithoutKeys(
      onOneLineWithoutKeys(typedInAShell(wordsOfTheGate)),
      to: .firstCharacters(charactersOfAHoldersCommand))
    return HolderOfALock(
      command: leavesOut ? "\(command) …" : command, process: getpid(),
      numbers: numbersOfProcesses(), folder: onOneLineWithoutKeys(folderOfTheGate), since: since,
      work: work)
  }

  /// Whether its process's number names it here too.
  var isNumberedAsHere: Bool { numbers == numbersOfProcesses() && numbers != numbersNotKnown }

  /// What stands beside that number, which says nothing outside the container or the sandbox that counts by it.
  private var ofItsNumber: String {
    switch numbers {
    case numbersNotKnown: " (it may be a number of a container or sandbox of its own)"
    case numbersOfTheMachine:
      isNumberedAsHere ? "" : " (a number of the machine's own, and not of this run's sandbox)"
    default:
      isNumberedAsHere
        ? " (a number of the container or sandbox that it and this run are in)"
        : " (a number of the container or sandbox it runs in, and none of here)"
    }
  }

  /// As a line says it at `now`: `since 2026-12-24T07:00:00Z, 90s ago, by one-gate test in /a/folder, process 7; for 12s it
  /// has been in the step app/unit`.
  func said(at now: Date) -> String {
    func seconds(_ since: Date) -> String { "\(Int64(max(0, now.timeIntervalSince(since))))s" }
    let does = work.map {
      "; for \(seconds($0.since)) it has been \($0.text)\($0.saidInside)"
    }
    return
      "since \(since.formatted(.iso8601)), \(seconds(since)) ago, by \(command) in \(folder), process "
      + "\(process)\(ofItsNumber)\(does ?? "")"
  }
}

/// Where a gate that has ended stood, by the `file` it said its place in: `, as its gate was in the step app/unit`, and what
/// the one that it started itself said. A file that cannot be read is said in that place, as this stands in a refusal that
/// tells more than it.
package func saidOfThePlace(in file: String) -> String {
  let place: String
  do throws(NotRead) {
    guard let text = try textIfThere(ofFile: file) else {
      return ", before its gate said what it was doing"
    }
    place = text
  } catch {
    return ", and what its gate was doing is not known, as \(file) cannot be read: \(error.why)"
  }
  let work = HolderOfALock.Work(text: place, since: Date(), inside: placeFurtherIn(than: file))
  return ", as its gate was \(onOneLineWithoutKeys(place))\(work.saidInside)"
}

/// What `numbersOfProcesses` answers where the system does not say.
let numbersNotKnown = "not known"

/// What `numbersOfProcesses` answers outside every container and sandbox: on Linux the kernel gives the machine's first set
/// this name always (PROC_PID_INIT_INO).
private let numbersOfTheMachine: String = {
  #if os(Linux)
    "pid:[4026531836]"
  #else
    "the machine's"
  #endif
}()

/// Names the set that this process's number is one of, as each container and most sandboxes on Linux have a set of their own,
/// and a number of one names another process, or none, in the next. macOS has one for all.
func numbersOfProcesses() -> String {
  #if os(Linux)
    (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/ns/pid"))
      ?? numbersNotKnown
  #else
    numbersOfTheMachine
  #endif
}

/// The numbers of the process that started this one, of the one that started that, and so on, as far as this process sees
/// them: to the first of its container or sandbox at the most, which is process 1 there and may be a gate. The system's
/// answer for one that started outside of that is 0, which is no process. `starter` is the one that started this, and
/// `starterOf` says who started another.
func processesAbove(
  from starter: Int32 = getppid(), startedBy starterOf: (Int32) -> Int32? = starter(of:)
) -> [Int32] {
  var above: [Int32] = []
  var next = starter
  while next > 0, !above.contains(next) {
    above.append(next)
    guard let starter = starterOf(next) else { break }
    next = starter
  }
  return above
}

/// The process that started `process`, or that took it over once its starter had ended; nil where the system does not say.
private func starter(of process: Int32) -> Int32? {
  #if canImport(Darwin)
    var told = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard unsafe proc_pidinfo(process, PROC_PIDTBSDINFO, 0, &told, size) == size else { return nil }
    return Int32(told.pbi_ppid)
  #else
    // <number> (<name>) <state> <its starter's number> …, and the name may hold a ) and spaces
    guard let told = try? String(contentsOfFile: "/proc/\(process)/stat", encoding: .utf8),
      let end = told.lastIndex(of: ")")
    else { return nil }
    let words = told[told.index(after: end)...].split(separator: " ")
    return words.count > 1 ? Int32(words[1]) : nil
  #endif
}
