// Removed in 0.11.0, kept until every gate has moved past it: the standard lays out every repository's Swift and Kotlin, so a gate neither lists the files nor
// calls a formatter. Kept one version so the compiler names the fix where a gate calls one.

@available(*, unavailable, message: "gate test holds the files to the standard: delete this check")
public func refuseFilesSwiftFormatWouldChange(_ files: [String], fix: String) throws {}

@available(
  *, unavailable,
  message: "gate format lays out the files: delete this, and the command that ran it"
)
public func rewriteBySwiftFormat(_ files: [String]) throws {}

@available(*, unavailable, message: "gate test holds the files to the standard: delete this check")
public func refuseFilesKtfmtWouldChange(
  _ files: [String], jarFolder: String, options: [String] = [], fix: String
) throws {}

@available(
  *, unavailable,
  message: "gate format lays out the files: delete this, and the command that ran it"
)
public func rewriteByKtfmt(_ files: [String], jarFolder: String, options: [String] = []) throws {}

@available(
  *, unavailable,
  message:
    "OneGate holds the one detekt configuration, which gradle(_:) and detekt(reading:…) give: delete this check"
)
public func refuseADetektConfigurationOtherThan(shared: String, project: String) throws {}
