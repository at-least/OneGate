#if os(Linux)
  import Foundation
  import Testing

  /// The machine's file gives a second reviewer, `other`, before `fake`, which is given the variable `OTHER_KEY`
  /// from the command's `KEY_OF_OTHER` and runs `script`; one that a call before gave is replaced.
  func withASecondReviewer(_ script: String, in home: String) throws {
    let file = URL(fileURLWithPath: "\(home)/.config/onegate/review.json")
    let read = try JSONSerialization.jsonObject(with: try Data(contentsOf: file))
    var object = try #require(read as? [String: Any])
    let reviewers = try #require(object["reviewers"] as? [[String: Any]])
    let fake = try #require(reviewers.last)
    var other = fake
    other["name"] = "other"
    other["program"] = "\(home)/other.sh"
    other["environment"] = ["OTHER_KEY": "KEY_OF_OTHER"]
    object["reviewers"] = [other, fake]
    try JSONSerialization.data(withJSONObject: object).write(to: file)
    try write(["other.sh": "#!/bin/sh\n\(script)\n"], in: home)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o755], ofItemAtPath: "\(home)/other.sh")
  }
#endif
