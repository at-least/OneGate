import Foundation

/// A question for a permission that macOS has put on the Mac's screen and that nobody has answered. While one waits, each
/// program that asks for a permission of the same user stands still behind it, with no word of why.
struct PermissionQuestion: Equatable {
  /// as the log writes the time
  let since: String
  /// the program's identifier, as `com.example.app`
  let program: String
  /// macOS's name of the permission, as `kTCCServiceSystemPolicyRemovableVolumes`
  let permission: String
}

/// Those that `log show --style compact` has a prompt of and no result after it.
func permissionQuestionsWaiting(inLog log: String) -> [PermissionQuestion] {
  var waiting: [(id: Substring, question: PermissionQuestion)] = []
  for line in log.split(separator: "\n") {
    if let asked = line.firstMatch(
      of: /^(\S+ \S+)\s.*AUTHREQ_PROMPTING: msgID=([^,]+), service=([^,]+), subject=Sub:\{([^}]*)\}/
    ) {
      let question = PermissionQuestion(
        since: String(asked.1), program: String(asked.4), permission: String(asked.3))
      waiting.append((asked.2, question))
    } else if let answered = line.firstMatch(of: /AUTHREQ_RESULT: msgID=([^,]+),/) {
      waiting.removeAll { $0.id == answered.1 }
    }
  }
  return waiting.map(\.question)
}

/// The same since this Mac was started, as its log tells, which takes some 15 seconds for a day's.
func permissionQuestionsWaiting() throws -> [PermissionQuestion] {
  let asked =
    "subsystem == \"com.apple.TCC\" AND (eventMessage BEGINSWITH \"AUTHREQ_PROMPTING\" "
    + "OR eventMessage BEGINSWITH \"AUTHREQ_RESULT\")"
  return permissionQuestionsWaiting(
    inLog: try answer(
      ["log", "show", "--last", "boot", "--style", "compact", "--predicate", asked],
      stoppingAfter: 60))
}

/// Why simctl does not answer, as far as this Mac tells, and what to do: said of one that was stopped at its bound.
func whySimctlHangs() -> String {
  let anew =
    "Apple's CoreSimulatorService may answer nobody any more: it starts anew once launchctl kickstart -k "
    + "user/$(id -u)/com.apple.CoreSimulator.CoreSimulatorService ended it, which ends every running simulator too"
  let waiting: [PermissionQuestion]
  do { waiting = try permissionQuestionsWaiting() } catch {
    return
      "\(anew); whether macOS waits for an answer on this Mac's screen, behind which that service stands still, is not "
      + "known, as its log was not read: \(error)"
  }
  if waiting.isEmpty {
    return "\(anew); macOS's log tells of no question that waits on this Mac's screen"
  }
  let questions = waiting.map {
    "since \($0.since) whether \($0.program) may have \($0.permission)"
  }
  return
    "macOS asks on this Mac's screen, \(questions.joined(separator: ", and ")), and nobody has answered: until someone "
    + "does, at the screen, Apple's CoreSimulatorService may stand still behind it, as it does where the simulators' folder "
    + "is on another volume, and starting it anew does not help"
}
