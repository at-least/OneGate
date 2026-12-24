/// What `log show --style ndjson` prints of one crash, as it was recorded on macOS 27.3.1 on 2026-12-25 of programs made to
/// crash: three lines of the hundred and more that the ReportCrashService of a crash writes, whole but for the names, the
/// numbers, the times and the identifiers, which are made up. `writer` is the number of that ReportCrashService, `second` the
/// one of the crash after 14:01 on 2126-12-24, and `result` what came of the report, nil where none is said yet, as where
/// macOS still writes it. The user of an exit test's crash was 0.
package func linesOfTheLog(
  ofACrashOf process: String, _ number: Int32, writtenBy writer: Int32, of user: UInt32 = 501,
  at second: String = "01.100000",
  result: String? = "FAILED: Log limit exceeded"
) -> [String] {
  let service =
    #"\/System\/Library\/PrivateFrameworks\/OSAnalyticsPrivate.framework\/XPCServices\/ReportCrashService.xpc\/Contents\/MacOS\/ReportCrashService"#
  func line(_ format: String, _ message: String, from sender: String) -> String {
    #"{"timezoneName":"","messageType":"Default","eventType":"logEvent","source":null,"launchPersonaName":"","formatString":"\#(format)","userID":\#(user),"activityIdentifier":0,"subsystem":"","category":"","personaType":-1,"threadID":4100,"launchPersonaType":-1,"senderImageUUID":"2C9A5B0E-7D41-3F6A-8E15-60B1C4D7F2A3","launchPersonaID":4294967295,"backtrace":{"frames":[{"imageOffset":39200,"imageUUID":"2C9A5B0E-7D41-3F6A-8E15-60B1C4D7F2A3"}]},"bootUUID":"91E4D7A2-3B58-4C06-9F1D-A7250C8E6B34","processImagePath":"\#(service)","senderImagePath":"\#(sender)","personaID":4294967295,"timestamp":"2126-12-24 14:01:\#(second)+0800","machTimestamp":7001,"personaName":"","eventMessage":"\#(message)","processImageUUID":"2C9A5B0E-7D41-3F6A-8E15-60B1C4D7F2A3","traceID":7002,"processID":\#(writer),"senderProgramCounter":39200,"parentActivityIdentifier":0}"#
  }
  let begun = line(
    "Parsing corpse data for pid %d", "Parsing corpse data for pid \(number)", from: service)
  guard let result else { return [begun] }
  return [
    begun,
    line(
      "client log create type %{public}@ result %@: %{public}@",
      "client log create type 309 result \(result.replacing("/", with: #"\/"#))",
      from:
        #"\/System\/Library\/PrivateFrameworks\/OSAnalytics.framework\/Versions\/A\/OSAnalytics"#),
    line(
      "logGenerationTiming: RCS elapsedTime=%.3f for %{public}@[%{public}@]",
      "logGenerationTiming: RCS elapsedTime=0.097 for \(process)[309]", from: service),
  ]
}

/// All that it prints, with the line it ends by where it was not cut short.
package func answerOfTheLog(_ lines: [String]) -> String {
  (lines + [#"{"count":\#(lines.count),"finished":1}"#]).joined(separator: "\n") + "\n"
}
