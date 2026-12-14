import Foundation

/// A jar a gate runs by java, fetched once at its pinned version and kept only when it is the file its sha256 names:
/// a run after the first needs no network, and the project's build gains no plugin. A fetch runs curl and sha256sum.
public struct Jar: Sendable {
  public let url: String
  public let sha256: String

  public init(url: String, sha256: String) {
    self.url = url
    self.sha256 = sha256
  }

  public static let ktfmt = Jar(
    url:
      "https://github.com/Kotlin/ktfmt/releases/download/v0.65.1/ktfmt-0.65.1-with-dependencies.jar",
    sha256: "97caf2a7f78fe4d129e96b53d6df238d00540c2fc35cb930a86548ebfeb36da1")

  public static let detekt = Jar(
    url:
      "https://github.com/detekt/detekt/releases/download/v2.0.0-alpha.8/detekt-cli-2.0.0-alpha.8-all.jar",
    sha256: "ccd64e300167dea08270c51b67d5aee0cf1d5f89b1be9f03da8a9dfd4f7dcc4c")

  /// Its path in `folder`, under the last part of its URL, fetched there first when it is not there yet. A file kept
  /// there was checked when it was kept; a fetch is kept in place of one another run kept meanwhile.
  public func fetched(into folder: String) throws -> String {
    let kept = "\(folder)/\(url.split(separator: "/").last ?? "")"
    if FileManager.default.fileExists(atPath: kept) { return kept }
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    let part = "\(kept).\(UUID().uuidString)"
    defer { try? FileManager.default.removeItem(atPath: part) }
    let fetch = try attempt(["curl", "-fsSL", "-o", part, url])
    guard fetch.end == .exited(0) else {
      throw Refused(
        "\(fetch.text)\n\(url) was not fetched into \(folder): the first run needs the network, or put the "
          + "file there")
    }
    let sum = try answer(["sha256sum", part]).prefix { $0 != " " }
    guard sum == sha256 else {
      throw Refused(
        "\(url) is not the file its sha256 names, \(sha256), but \(sum): give the Jar the sha256 of the file at that URL, from its release page"
      )
    }
    guard unsafe rename(part, kept) == 0 else {
      throw Refused(unsafe "\(kept) cannot be kept: \(String(cString: strerror(errno)))")
    }
    return kept
  }
}
