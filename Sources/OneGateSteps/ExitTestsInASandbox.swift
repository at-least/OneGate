import Foundation

/// How XCTest fails an exit test of Swift Testing's (`#expect(processExitsWith:)`) where the process of the tests is in a
/// sandbox, as Xcode 27.2 was seen to on 2026-12-25: "Exit tests are not supported when the test host is sandboxed.",
/// beside an end that the test never had. `swift test` runs the same test there.
private let runsNoExitTest = "com.apple.XCTestErrorDomain Code=109 "

/// What the test is failed by beside it, as no process of its own ran.
private let endThatItNeverHad = "Expectation failed: expected exit status "

/// Whether this process runs in a sandbox of macOS's, as every program that it starts then does; false on a system that has
/// none, and nil where macOS does not answer.
package func isInASandbox() -> Bool? {
  #if os(macOS)
    typealias Check = @convention(c) (pid_t, UnsafePointer<CChar>?, Int32) -> Int32
    // -2 is <dlfcn.h>'s RTLD_DEFAULT, which Swift does not import
    guard let check = unsafe dlsym(UnsafeMutableRawPointer(bitPattern: -2), "sandbox_check") else {
      return nil
    }
    return unsafe unsafeBitCast(check, to: Check.self)(getpid(), nil, 0) != 0
  #else
    return false
  #endif
}

/// The same for a test to ask, on one line, as a refusal gives it to paste: `nonisolated`, as a trait's condition is on no
/// actor and a target may have all of its own on the main one. A test builds it by the standard's settings and
/// runs it.
let isInASandboxWritten =
  "nonisolated func isInASandbox() -> Bool { typealias Check = @convention(c) (pid_t, UnsafePointer<CChar>?, Int32) -> Int32; "
  + "guard let check = unsafe dlsym(UnsafeMutableRawPointer(bitPattern: -2), \"sandbox_check\") else { return false }; "
  + "return unsafe unsafeBitCast(check, to: Check.self)(getpid(), nil, 0) != 0 }"

extension XcodeTestsRan {
  /// Whether each failure is of an exit test that was not run, so that nothing else is to be mended.
  var failedForExitTestsNotRunAlone: Bool {
    failuresOfNoTest.isEmpty && !failed.isEmpty
      && failed.allSatisfy { test in
        let texts = failures[test] ?? []
        return texts.contains { $0.contains(runsNoExitTest) }
          && texts.allSatisfy { $0.contains(runsNoExitTest) || $0.hasPrefix(endThatItNeverHad) }
      }
  }

  /// Why the exit tests among those that failed were not run, and what to write; nil where there is none. `isInASandbox` is
  /// of OneGate itself, nil where that is not known.
  func exitTestsNotRun(isInASandbox: Bool?) -> String? {
    let tests = failed.filter { test in
      (failures[test] ?? []).contains { $0.contains(runsNoExitTest) }
    }
    if tests.isEmpty { return nil }
    let ofAnAppsSandbox =
      "is an app with the App Sandbox (com.apple.security.app-sandbox in its entitlements)"
    let whose =
      switch isInASandbox {
      case true?:
        "OneGate itself runs in one here, which xcodebuild and the tests it starts are then in too: outside a sandbox the "
          + "test holds as it is written"
      case false?: "OneGate runs in none, so the tests' host \(ofAnAppsSandbox)"
      case nil:
        "either OneGate itself runs in one, which macOS did not answer, or the tests' host \(ofAnAppsSandbox)"
      }
    return
      "\(tests.joined(separator: ", ")) failed as xcodebuild runs no exit test (#expect(processExitsWith:)) in a sandbox, "
      + "and \(whose). Write the test in a target that swift test runs, which runs an exit test in a sandbox too, or, "
      + "where it needs the app, have it skipped in a sandbox with the reason: "
      + "@Test(.disabled(if: isInASandbox(), \"xcodebuild runs no exit test in a sandbox\")), with import Foundation and "
      + "once in the tests \(isInASandboxWritten)"
  }
}
