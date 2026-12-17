import Foundation

/// The build settings every target of an Xcode project resolves to, in every configuration: the standard's Swift
/// settings in Xcode's names, as `standardSwiftSettings` are SwiftPM's.
let standardXcodeSettings: KeyValuePairs = [
  "SWIFT_VERSION": "6.0",
  "SWIFT_TREAT_WARNINGS_AS_ERRORS": "YES",
  "SWIFT_UPCOMING_FEATURE_EXISTENTIAL_ANY": "YES",
  "SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY": "YES",
  "SWIFT_UPCOMING_FEATURE_INTERNAL_IMPORTS_BY_DEFAULT": "YES",
  "SWIFT_STRICT_MEMORY_SAFETY": "YES",
]

/// The settings as a project.yml writes them once, for every target, the text a refusal gives to paste.
let standardXcodeSettingsWritten =
  "settings:\n  base:\n"
  + standardXcodeSettings.map {
    "    \($0.key): \($0.key == "SWIFT_VERSION" ? "\"\($0.value)\"" : $0.value)"
  }
  .joined(separator: "\n")

/// The settings that decide how Swift is compiled, which no condition (`[sdk=…]`), xcodebuild word or environment
/// sets apart from the spec.
let guardedXcodeSettings =
  standardXcodeSettings.map(\.key) + ["SWIFT_SUPPRESS_WARNINGS", "OTHER_SWIFT_FLAGS", "SWIFT_EXEC"]
  + lowestSystemSettings.map(\.setting)

/// The setting that holds the lowest system a target runs on, and the platform whose targets it is of.
private let lowestSystemSettings = [
  (system: "macOS", setting: "MACOSX_DEPLOYMENT_TARGET", platform: "macosx"),
  (system: "iOS", setting: "IPHONEOS_DEPLOYMENT_TARGET", platform: "iphoneos"),
]

private func lowest(_ system: String) -> Int {
  lowestSystems.first { $0.key == system }?.value ?? 0
}

private func deploymentFix(_ system: String) -> String {
  "delete it there, and write the version once, at the top of the project.yml, this one or newer:\n"
    + "options:\n  deploymentTarget:\n    \(system): \"\(lowest(system)).0\""
}

/// Why OTHER_SWIFT_FLAGS is off the standard: it holds Xcode's own flags (a test bundle's `-plugin-path` and
/// `-module-alias`) and compilation conditions (`-D NAME`) alone, as a flag may take back what the settings give.
private func flagsOffTheStandard(_ flags: String) -> [String] {
  var off: [String] = []
  var words = flags.split(whereSeparator: \.isWhitespace).map(String.init)[...]
  while let word = words.popFirst() {
    if word == "$(inherited)" || (word.hasPrefix("-D") && word.count > 2) { continue }
    if ["-plugin-path", "-module-alias", "-D"].contains(word) {
      _ = words.popFirst()
      continue
    }
    off.append(word)
  }
  return off
}

/// The settings a target resolved to in a configuration, as `xcodebuild -showBuildSettings -json` gives them.
struct ResolvedXcodeTarget: Equatable {
  let target: String
  let configuration: String
  let settings: [String: String]
}

/// Why each target of a project is not built to the standard, as `target (configuration): reason`.
func xcodeTargetsOffTheStandard(_ targets: [ResolvedXcodeTarget]) -> [String] {
  targets.flatMap { resolved in
    let named = "target \(resolved.target) (\(resolved.configuration))"
    var reasons = standardXcodeSettings.compactMap { setting -> String? in
      let value = resolved.settings[setting.key]
      let meets =
        setting.key == "SWIFT_VERSION" ? ["6", "6.0"].contains(value) : value == setting.value
      return meets
        ? nil : "\(named) resolves \(setting.key) to \(value ?? "nothing"), not \(setting.value)"
    }
    // any value but Xcode's default NO, as no spelling of it is the standard's
    if let suppress = resolved.settings["SWIFT_SUPPRESS_WARNINGS"], !["", "NO"].contains(suppress) {
      reasons.append("\(named) sets SWIFT_SUPPRESS_WARNINGS: delete it")
    }
    let off = flagsOffTheStandard(resolved.settings["OTHER_SWIFT_FLAGS"] ?? "")
    if !off.isEmpty {
      reasons.append(
        "\(named) gives OTHER_SWIFT_FLAGS \(off.joined(separator: " ")): delete them, as it holds compilation "
          + "conditions (-D NAME) alone")
    }
    let platforms = (resolved.settings["SUPPORTED_PLATFORMS"] ?? "").split(separator: " ")
    for (system, setting, platform) in lowestSystemSettings
    where platforms.contains(Substring(platform)) {
      let version = resolved.settings[setting]
      if !isAtLeast(lowest(system), version) {
        reasons.append(
          "\(named) is for \(system) \(version ?? "of no version"): \(deploymentFix(system))")
      }
    }
    if let exec = resolved.settings["SWIFT_EXEC"], !exec.isEmpty {
      reasons.append("\(named) compiles Swift by SWIFT_EXEC \(exec): delete it")
    }
    return reasons
  }
}

/// An Xcode project or workspace git holds: refused, as a project is written as XcodeGen's project.yml alone, which
/// OneGate generates to read. Of the files the standard reads (`filesWrittenByHand`), as each list below.
func xcodeProjectsHeld(repository: String, frozen: Set<String>) throws -> [String] {
  try filesWrittenByHand(
    endingIn: ["/project.pbxproj", "/contents.xcworkspacedata"], repository: repository,
    frozen: frozen
  )
  .map { path in
    let parts = path.split(separator: "/")
    let bundle =
      parts.firstIndex { $0.hasSuffix(".xcodeproj") || $0.hasSuffix(".xcworkspace") } ?? parts
      .endIndex - 1
    return parts[...bundle].joined(separator: "/")
  }
  .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
}

#if os(macOS)
  /// Each target of the project `spec` (a project.yml, its path whole) resolves to, in every configuration: generated
  /// by xcodegen into a folder of the run's own, the spec read where it is so its paths hold, then read by xcodebuild
  /// with its derived data in that folder too. A Swift file's own compiler flags, which no target's settings show, are
  /// refused.
  func resolvedXcodeTargets(spec: String) throws -> [ResolvedXcodeTarget] {
    try inFolder { folder in
      try run(["xcodegen", "generate", "--quiet", "--spec", spec, "--project", folder])
      let project = try FileManager.default.contentsOfDirectory(atPath: folder).filter {
        $0.hasSuffix(".xcodeproj")
      }
      guard let project = project.first.map({ "\(folder)/\($0)" }) else {
        throw Refused("xcodegen made no project of \(spec): give it a project.yml that names one")
      }
      let pbxproj = try packagesFoundFrom(
        (spec as NSString).deletingLastPathComponent,
        in: try String(contentsOfFile: "\(project)/project.pbxproj", encoding: .utf8))
      try pbxproj.write(toFile: "\(project)/project.pbxproj", atomically: true, encoding: .utf8)
      let flagged = pbxproj.split(separator: "\n").filter {
        $0.contains(".swift in ") && $0.contains("COMPILER_FLAGS")
      }
      if !flagged.isEmpty {
        throw Refused(
          "\(spec) gives a Swift file compiler flags of its own (compilerFlags), which take it off the standard: "
            + "delete them")
      }
      let derived = ["-IDECustomDerivedDataLocation=\(folder)/derived"]
      let listed = try answer(["xcodebuild", "-list", "-json", "-project", project] + derived)
      guard let list = try JSONSerialization.jsonObject(with: Data(listed.utf8)) as? [String: Any],
        let configurations = (list["project"] as? [String: Any])?["configurations"] as? [String],
        !configurations.isEmpty
      else { throw Refused("xcodebuild -list gave no configurations of \(spec): \(listed)") }
      return try configurations.flatMap { configuration in
        let shown = try answer(
          [
            "xcodebuild", "-showBuildSettings", "-json", "-project", project, "-alltargets",
            "-configuration",
            configuration,
          ] + derived)
        guard
          let entries = try JSONSerialization.jsonObject(with: Data(shown.utf8))
            as? [[String: Any]],
          !entries.isEmpty
        else {
          throw Refused(
            "xcodebuild -showBuildSettings gave no targets of \(spec) in \(configuration): \(shown)"
          )
        }
        return try entries.map { entry in
          guard let target = entry["target"] as? String,
            let settings = entry["buildSettings"] as? [String: String]
          else {
            throw Refused(
              "xcodebuild -showBuildSettings gave a target of \(spec) OneGate cannot read: \(entry)"
            )
          }
          return ResolvedXcodeTarget(
            target: target, configuration: configuration, settings: settings)
        }
      }
      // xcodebuild lists a target once for each scheme that builds it
      .reduce(into: [ResolvedXcodeTarget]()) { if !$0.contains($1) { $0.append($1) } }
    }
  }
#endif

/// The project with each local package's path made whole from the spec's folder: xcodegen writes the path as the
/// spec gives it, which from the folder the project is generated in names nothing.
func packagesFoundFrom(_ folder: String, in pbxproj: String) throws -> String {
  // a path given from where the run is (gate test reads ".") is made whole first
  let base = URL(fileURLWithPath: folder, isDirectory: true).standardizedFileURL
  guard let begin = pbxproj.range(of: "/* Begin XCLocalSwiftPackageReference section */"),
    let end = pbxproj.range(
      of: "/* End XCLocalSwiftPackageReference section */",
      range: begin.upperBound..<pbxproj.endIndex)
  else { return pbxproj }
  let section = String(pbxproj[begin.upperBound..<end.lowerBound])
  let path = try NSRegularExpression(pattern: #"relativePath = "?([^";]*)"?;"#)
  var whole = section
  for match in path.matches(in: section, range: NSRange(section.startIndex..., in: section))
    .reversed()
  {
    guard let given = Range(match.range(at: 1), in: section),
      let line = Range(match.range, in: whole)
    else { continue }
    // a path the spec gives whole stays as it is
    let found = URL(fileURLWithPath: String(section[given]), relativeTo: base).standardizedFileURL
      .path
    whole.replaceSubrange(line, with: "relativePath = \"\(found)\";")
  }
  return pbxproj.replacingCharacters(in: begin.upperBound..<end.lowerBound, with: whole)
}

/// Why a spec's text is off the standard, on every system and before xcodegen runs it: the settings are this one
/// file's, so it includes no other, names no xcconfig, runs no command and reads no environment (`${…}`), compiles
/// Swift by no build rule, and sets no guarded setting under a condition (`[sdk=…]`) or to another setting's value
/// (`$(…)`), which `xcodebuild -showBuildSettings` resolves for the default platform alone.
func xcodeSpecOffTheStandard(_ text: String) -> [String] {
  let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  var reasons: [String] = []
  for (number, line) in lines.enumerated() {
    // a # in quotes (a colour, "#fff") starts no comment
    let code = yamlCode(line[...])
    let keys = yamlKeys(in: code)
    let at = "line \(number + 1)"
    if keys.contains(where: { $0.key == "include" && $0.atLineStart && $0.indent == 0 }) {
      reasons.append("\(at) includes another spec: write its settings here")
    }
    if keys.contains(where: { $0.key == "configFiles" }) {
      reasons.append("\(at) names an xcconfig: write its settings here")
    }
    if keys.contains(where: { ["preGenCommand", "postGenCommand"].contains($0.key) }) {
      reasons.append("\(at) runs a command as the project is generated: delete it")
    }
    if keys.contains(where: { $0.key == "buildRules" }) {
      reasons.append("\(at) gives a build rule: delete it")
    }
    if code.contains("${") { reasons.append("\(at) reads the environment (${…}): write the value") }
    for key in keys {
      if key.key == "deploymentTarget", !key.value.isEmpty, !keys.contains(where: isSystem) {
        reasons.append(
          "\(at) gives a target a deploymentTarget of its own, whose system it does not name: write its system's "
            + "version once, under options, or where this target alone needs a newer one, settings: "
            + "IPHONEOS_DEPLOYMENT_TARGET (MACOSX_… for a Mac's)")
      }
      let system = lowestSystemSettings.first {
        $0.setting == key.key
          || $0.system == key.key && isUnderDeploymentTarget(number, key, lines: lines, keys: keys)
      }?.system
      let version = key.value.trimmingCharacters(in: ["\"", "'"])
      var versionRefused = false
      if let system, !version.contains("$(") {
        if !version.contains(/^\d+(?:\.\d+)*$/) {
          versionRefused = true
          reasons.append(
            "\(at) gives \(key.key) no version on its line (\(key.value)): write it there, as \(key.key): "
              + "\"\(lowest(system)).0\"")
        } else if !isAtLeast(lowest(system), version) {
          reasons.append("\(at) is for \(system) \(version): \(deploymentFix(system))")
        }
      }
      for setting in guardedXcodeSettings where key.key.hasPrefix("\(setting)[") {
        reasons.append("\(at) sets \(setting) under a condition: set it once, unconditioned")
      }
      // a deployment target with no version on its line is refused above, for that
      guard guardedXcodeSettings.contains(key.key), !versionRefused else { continue }
      if !isWholeOnItsLine(key, below: lines[(number + 1)...]) {
        reasons.append(
          "\(at) gives \(key.key) a value that is not whole on its line (\(key.value)): write it there, a list as "
            + "[$(inherited), -DX]")
      } else if key.value.replacingOccurrences(of: "$(inherited)", with: "").contains("$(") {
        reasons.append(
          "\(at) gives \(key.key) another setting's value (\(key.value)): write the value")
      }
    }
  }
  return reasons
}

/// Whether a setting's value is all on its key's line, where it is read: YAML lets a value go on under the key (a list,
/// a block scalar, a plain or quoted value or a flow list over lines), and a key in a flow mapping that the line does
/// not close lets its value go on to the next line.
private func isWholeOnItsLine(_ key: YAMLKey, below: ArraySlice<String>) -> Bool {
  let value = key.value
  if value.isEmpty || value.hasPrefix("|") || value.hasPrefix(">")
    || value.filter({ $0 == "[" }).count != value.filter({ $0 == "]" }).count
  {
    return false
  }
  if !key.atLineStart { return !key.endsTheLine }
  let next = below.lazy.map { yamlCode($0[...]) }.first { !$0.allSatisfy(\.isWhitespace) }
  return (next?.prefix { $0 == " " }.count ?? 0) <= key.indent
}

private func isSystem(_ key: YAMLKey) -> Bool {
  lowestSystemSettings.contains { $0.system == key.key }
}

/// Whether the key is an entry of a `deploymentTarget`: in its flow mapping on the line, or the line's parent.
private func isUnderDeploymentTarget(
  _ number: Int, _ key: YAMLKey, lines: [String], keys: [YAMLKey]
) -> Bool {
  if !key.atLineStart { return keys.contains { $0.key == "deploymentTarget" } }
  let parent = lines[..<number].last { line in
    let code = line.prefix { $0 != "#" }
    return !code.allSatisfy(\.isWhitespace) && code.prefix { $0 == " " }.count < key.indent
  }
  return yamlKeys(in: parent ?? "").first?.key == "deploymentTarget"
}

/// A key a line of YAML writes, its quotes taken off, with the value after it on that line: one at the line's start
/// (past its indent and a list's `- `), and each in a flow mapping (`{key: value, …}`).
private struct YAMLKey {
  let key: String
  let value: String
  let atLineStart: Bool
  let indent: Int
  /// The value runs to the line's end: no `,` or `}` ends it there.
  let endsTheLine: Bool
}

private func yamlKeys(in code: String) -> [YAMLKey] {
  let indent = code.prefix { $0 == " " }.count
  // a key at the line's start or after { or ,: quoted, then a colon; or plain, then a colon and a blank or the end
  let key =
    #/(?<lead>^\s*(?:-\s+)?|[{,]\s*)(?:"(?<double>[^"]*)"\s*:|'(?<single>[^']*)'\s*:|(?<plain>[^\s"'{},:#][^{},:#]*?)\s*:(?=\s|$))/#
  return code.matches(of: key).compactMap { match in
    guard let name = match.output.double ?? match.output.single ?? match.output.plain else {
      return nil
    }
    let rest = code[match.range.upperBound...]
    return YAMLKey(
      key: String(name), value: valueOf(rest),
      atLineStart: match.range.lowerBound == code.startIndex && !match.output.lead.contains("{")
        && !match.output.lead.contains(","),
      indent: indent, endsTheLine: endOfValue(rest) == rest.endIndex)
  }
}

/// The value at the start of `text`: up to a `,`, `{` or `}` outside brackets, or the line's end.
private func valueOf(_ text: Substring) -> String {
  text[..<endOfValue(text)].trimmingCharacters(in: .whitespaces)
}

private func endOfValue(_ text: Substring) -> Substring.Index {
  var depth = 0
  return text.firstIndex { character in
    switch character {
    case "[": depth += 1
    case "]": depth -= 1
    case ",", "{", "}": return depth <= 0
    default: break
    }
    return false
  } ?? text.endIndex
}

/// Why the Xcode projects of the repository are off the standard: each spec's text, and on macOS its targets as
/// they resolve; elsewhere only macOS has Xcode.
func xcodeProjectsOffTheStandard(repository: String, frozen: Set<String>) throws -> [String] {
  let specs = try xcodeSpecs(repository: repository, frozen: frozen)
  let written = try specs.flatMap { spec in
    xcodeSpecOffTheStandard(try String(contentsOfFile: "\(repository)/\(spec)", encoding: .utf8))
      .map {
        "\(spec): \($0)"
      }
  }
  guard written.isEmpty else { return written }
  #if os(macOS)
    return try specs.flatMap { spec in
      xcodeTargetsOffTheStandard(try resolvedXcodeTargets(spec: "\(repository)/\(spec)")).map {
        "\(spec): \($0)"
      }
    }
  #else
    return []
  #endif
}

/// A spec of XcodeGen's named otherwise than project.yml: refused, as OneGate reads that name alone.
func xcodeSpecsMisnamed(repository: String, frozen: Set<String>) throws -> [String] {
  try filesWrittenByHand(endingIn: [".yml", ".yaml"], repository: repository, frozen: frozen)
    .filter { path in
      (path as NSString).lastPathComponent != "project.yml"
    }
    .filter { path in
      let lines =
        (try? String(contentsOfFile: "\(repository)/\(path)", encoding: .utf8))?
        .split(separator: "\n") ?? []
      return lines.contains { $0.hasPrefix("targets:") } && lines.contains { $0.hasPrefix("name:") }
    }
}

/// The project.yml files git lists that `filesWrittenByHand` gives.
func xcodeSpecs(repository: String, frozen: Set<String>) throws -> [String] {
  try filesWrittenByHand(endingIn: ["project.yml"], repository: repository, frozen: frozen)
    .filter { path in
      (path as NSString).lastPathComponent == "project.yml"
    }
}

/// An xcodebuild given a setting, an xcconfig or `XCODE_XCCONFIG_FILE` would build apart from the spec the standard
/// read, and one in a shell's line by words OneGate does not read: refused.
func xcodebuildRefusal(_ words: [String], environment: [String: String]) -> String? {
  let shown = words.joined(separator: " ")
  let starts = started(words)
  let startsXcodebuild = starts.contains {
    if case .program("xcodebuild", _, _) = $0 { return true }
    return false
  }
  for each in starts {
    switch each {
    // a shell's line that sets the variable for the words it runs (`export XCODE_XCCONFIG_FILE=…; exec "$@"`)
    case .command(let line) where startsXcodebuild && line.contains("XCODE_XCCONFIG_FILE"):
      return
        "\(shown) sets XCODE_XCCONFIG_FILE in a shell before xcodebuild, apart from the project.yml the standard "
        + "reads: delete it, and give a setting in the project.yml, where it is held"
    case .command(let line) where programsNamed(in: line).contains("xcodebuild"):
      return
        "\(shown) starts xcodebuild in a shell, whose words OneGate does not read: start it by its own words, as "
        + "[\"xcodebuild\", …]"
    case .program("xcodebuild", let rest, let setting):
      let given = rest.filter { word in
        word == "-xcconfig"
          || guardedXcodeSettings.contains { word.hasPrefix("\($0)=") || word.hasPrefix("\($0)[") }
      }
      let environed = ["XCODE_XCCONFIG_FILE"].filter {
        environment[$0] != nil || environmentOfTheGate[$0] != nil
          || setting[$0] != nil
      }
      guard given.isEmpty, environed.isEmpty else {
        return
          "\(shown) builds with \((given + environed).joined(separator: " ")), apart from the project.yml the "
          + "standard reads: delete it, and give a setting in the project.yml, where it is held"
      }
    default:
      continue
    }
  }
  return nil
}
