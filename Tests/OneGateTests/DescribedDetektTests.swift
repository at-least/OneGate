import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// A run of detekt with no detekt and no Java: OneGate's jar is in the run's own home, and `java` a script that reports
/// the plant and each `println` it is given, as detekt would.
@Test func eachSourceSetIsReadByDetektAndThePlantIsFound() throws {
  let java = """
    #!/bin/sh
    while [ $# -gt 0 ]; do [ "$1" = --input ] && input=$2; shift; done
    status=0
    for folder in $(echo "$input" | tr : ' '); do
      for file in $(find "$folder" -name '*.kt'); do
        case $file in
          */DetektPlant.kt)
            echo "$file:4:5 The method println is forbidden. [ForbiddenMethodCall]"
            echo "$file:7:1 It has a platform type. [HasPlatformType]"; status=2 ;;
          *) if grep -q println "$file"; then
            echo "$file:1:1 The method println is forbidden. [ForbiddenMethodCall]"; status=2; fi ;;
        esac
      done
    done
    exit $status

    """
  let entry = #"""
    {"step": "detekt", "reads": ["sdk"], "detekt": {"source-sets": [["sdk/main"], ["sdk/test"]], "jvm-target": "17",
      "jars": [{"url": "https://example.org/a.jar", "sha256": "00", "file": "sdk/build.gradle", "holds": "a:a:1"}],
      "plant": {"kotlin-package": "a", "folder": "sdk/main"}}}
    """#
  try inRepository([
    "sdk/main/A.kt": "val a = 1\n", "sdk/test/B.kt": "val b = 1\n",
    "sdk/build.gradle": "implementation 'a:a:1'\n",
    "onegate.json":
      "{\"systems\": [\"linux\", \"macOS\"], \"parts\": [{\"part\": \"p\", \"steps\": [\(entry)]}]}",
  ]) { folder in
    let home = "\(folder)/../home"
    try write(
      [
        "bin/java": java, ".cache/onegate/jars/detekt-cli-\(Jar.detektVersion)-all.jar": "",
        ".cache/onegate/jars/00/a.jar": "",
      ], in: home)
    try run(["chmod", "+x", "\(home)/bin/java"])
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    func detekt() throws -> (end: End, text: String) {
      try attempt(
        [try besideTheTests("onegate"), "test", "p"], in: folder,
        environment: ["CFFIXED_USER_HOME": home, "HOME": home, "PATH": "\(home)/bin:\(path)"])
    }
    let passed = try detekt()
    #expect(passed.end == .exited(0), "\(passed.text)")
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/sdk/main/DetektPlant.kt"))

    // beside the plant, whose set is read in a copy: the file is named where it is mended
    try write(["sdk/main/A.kt": "println(1)\n"], in: folder)
    let found = try detekt()
    #expect(found.end == .exited(1))
    #expect(
      found.text.contains(
        "sdk/main/A.kt:1:1 The method println is forbidden. [ForbiddenMethodCall]\ndetekt reported the lines above beside the plant"
      ), "\(found.text)")
    #expect(!found.text.contains("/detekt-"), "\(found.text)")

    try write(["sdk/main/A.kt": "val a = 1\n", "sdk/test/B.kt": "println(1)\n"], in: folder)
    let other = try detekt()
    #expect(other.end == .exited(1))
    #expect(other.text.contains("sdk/test/B.kt:1:1 The method println"), "\(other.text)")
  }
}
