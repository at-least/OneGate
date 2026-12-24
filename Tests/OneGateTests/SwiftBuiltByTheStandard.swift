import Foundation
import OneGateFixtures

@testable import OneGateSteps

/// The words that build Swift files as the standard has every target built, warnings as errors.
private let swiftcOfTheStandard = [
  "swiftc", "-swift-version", "6", "-warnings-as-errors", "-strict-memory-safety",
  "-enable-upcoming-feature", "ExistentialAny", "-enable-upcoming-feature",
  "MemberImportVisibility", "-enable-upcoming-feature", "InternalImportsByDefault",
]

/// Builds the files `named`, of `folder`, by the standard's settings and `options`, for the program `main` there. What
/// the compiler refuses, a warning too, is thrown with its words.
func buildByTheStandard(
  _ named: [String] = ["main.swift"], options: [String] = [], in folder: String
) throws {
  _ = try answer(swiftcOfTheStandard + options + named + ["-o", "main"], in: folder)
}

#if os(Linux)
  /// Builds a file of tests with the macros of the toolchain, whose place on macOS is Xcode's to say.
  func buildTestsByTheStandard(_ text: String, in folder: String) throws {
    struct Target: Decodable {
      struct Paths: Decodable { let runtimeResourcePath: String }
      let paths: Paths
    }
    let target = try JSONDecoder().decode(
      Target.self, from: Data(try answer(["swiftc", "-print-target-info"]).utf8))
    try write(["tests.swift": text], in: folder)
    try buildByTheStandard(
      ["tests.swift"],
      options: [
        "-parse-as-library", "-emit-library", "-plugin-path",
        "\(target.paths.runtimeResourcePath)/host/plugins/testing",
      ], in: folder)
  }
#endif
