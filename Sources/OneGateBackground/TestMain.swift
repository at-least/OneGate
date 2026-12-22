import Foundation
package import OneGate

/// `onegate test-main`, given its own words: one look at every repository of the machine, for a schedule to start.
/// `home` is the user's home folder.
package func testMain(_ words: [String], home: String, say: (Line) -> Void = say) -> Int32 {
  let background: Background
  do {
    // refused words are told at once, before taking the lock or installing process-wide signal handlers
    background = try Background(
      words: words, folder: "\(home)/\(backgroundFolderInHome)", onegate: try ownProgram())
    // before the first file is opened: on a Mac an open on another volume may not return while macOS asks on its screen
    // whether a program may, and the run then stands there with nothing more said
    say(
      .passed(
        "onegate test-main: onegate \(oneGateVersion) begins as process \(getpid()), for \(background.projects); it opens "
          + "its files in \(home)/.cache/onegate next, and where no line follows this one, that has not returned: on a "
          + "Mac, look at its screen for a question that waits for an answer"))
    // from before the wait for the lock, as another schedule's run may take hours and this one is at work all the while
    try background.giveSigns()
  } catch {
    say(.failed("onegate: \(error)"))
    return 1
  }
  return saidWhenSignalled(say: say) {
    do {
      // one started by hand beside the timer's would reset the worktree it runs in; the program `gate`, of the
      // versions before 0.36, holds the same lock, so one whole gate of the two runs at a time
      try holdTheGateLock(
        named: "gate-test-main", in: "\(home)/\(locksFolderInHome)", say: say)
      try background.run()
      return 0
    } catch {
      if let status = interruptedStatus { return status }
      say(.failed("onegate: \(error)"))
      return 1
    }
  }
}
