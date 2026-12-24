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
