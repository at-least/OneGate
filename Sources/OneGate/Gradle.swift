import Foundation

/// detekt's configuration of every Kotlin project, read on top of detekt's defaults (`--build-upon-default-config`):
/// each rule it changes, with the reason, as the /style skill chose them.
let detektConfiguration = #"""
  # OneGate's detekt 2.0.0-alpha.8 configuration of every Kotlin project, run on top of detekt's default rules
  # (--build-upon-default-config): each rule below is turned on or off against that default, with its reason. No project
  # holds one of its own: gradle(_:) and detekt(reading:...) give this file to detekt.
  #
  # Every rule set reports nothing of a *.generated.kt file, OneRPC's output, in OneRPC's own layout and held by
  # OneRPC's tests: detekt still reads it, or the hand-written files' expressions of the API's types resolve to nothing,
  # and its rules that resolve types then report a call that cannot fail as one that never returns. A rule set with no
  # other setting is here for its excludes; a rule with excludes of its own names the generated files again, as its
  # excludes replace its rule set's.
  comments:
    excludes: ['**/*.generated.kt']
  coroutines:
    excludes: ['**/*.generated.kt']
    InjectDispatcher:
      active: true
      # a test leaves its virtual-time dispatcher for a real one on purpose; the one type that provides the dispatchers
      # takes them as its constructor's defaults, which the rule allows
      excludes: ['**/*.generated.kt', '**/test/**', '**/androidTest/**', '**/androidHostTest/**']
  empty-blocks:
    excludes: ['**/*.generated.kt']
  performance:
    excludes: ['**/*.generated.kt']
  exceptions:
    excludes: ['**/*.generated.kt']
    SwallowedException:
      active: true
      # the default also lets `catch (_: E)` pass
      allowedExceptionNameRegex: 'ignore.*|expected.*'
    TooGenericExceptionCaught:
      active: true
      # RuntimeException is caught on purpose: Android throws it across IPC, and an exception leaving a library's thread
      # ends the host app; a test may catch anything to assert on it
      exceptionNames: ['Error', 'Exception', 'Throwable']
      excludes: ['**/*.generated.kt', '**/test/**', '**/androidTest/**']
    ThrowingExceptionsWithoutMessageOrCause:
      active: false # no source asks for it
  potential-bugs:
    excludes: ['**/*.generated.kt']
    ExitOutsideMain:
      active: true
  standard-library:
    excludes: ['**/*.generated.kt']
    DoubleMutabilityForCollection:
      active: false # no source asks for it
    UseOrEmpty:
      active: false # no source asks for it
  naming:
    excludes: ['**/*.generated.kt']
    FunctionNaming:
      active: true
      # a test's name may hold underscores and spaces between backticks; a composable is named as the type it draws
      ignoreAnnotated: ['Composable']
      excludes: ['**/*.generated.kt', '**/test/**', '**/androidTest/**']
    ObjectPropertyNaming:
      active: true
      # the default lets a camelCase const pass
      constantPattern: '[A-Z][_A-Z0-9]*'
  complexity:
    excludes: ['**/*.generated.kt']
    TooManyFunctions:
      active: false # a threshold
    LongParameterList:
      active: false # a threshold
    LongMethod:
      active: false # a threshold
    LargeClass:
      active: false # a threshold
    CyclomaticComplexMethod:
      active: false # a threshold
  style:
    excludes: ['**/*.generated.kt']
    BracesOnIfStatements:
      active: true
      singleLine: 'consistent'
      multiLine: 'always'
    ForbiddenMethodCall:
      active: true
      # System.out.println is left to review: its rule would name java.io.PrintStream.println, which also refuses the
      # System.err line a library may write for each failure
      methods:
        - reason: 'code here writes to no standard output; a test reports through its assertions'
          value: 'kotlin.io.print'
        - reason: 'code here writes to no standard output; a test reports through its assertions'
          value: 'kotlin.io.println'
    OptionalUnit:
      active: true
    RangeUntilInsteadOfRangeTo:
      active: true
    UnusedImport:
      active: true
    WildcardImport:
      active: true
      # the default lets java.util.* pass
      excludeImports: []
    ReturnCount:
      active: false # a threshold
    ThrowsCount:
      active: false # a threshold
    MagicNumber:
      active: false # HTTP statuses and unit factors, and no source asks that each number be named
    MaxLineLength:
      # 100 columns, ktfmt's width under --kotlinlang-style: ktfmt breaks code and wraps a comment's words, and
      # leaves past them what it cannot break (a long string, one long word in a comment), which this rule holds; a
      # comment line ending in a URL past them neither tool reports (detekt exempts it)
      active: true
      maxLineLength: 100
      excludeCommentStatements: false
    FunctionOnlyReturningConstant:
      active: false # no source asks for it
    DestructuringDeclarationWithTooManyEntries:
      active: false # a threshold
  """#

/// What Gradle runs first, given by `gradle(_:)`: OneGate's detekt configuration and compiler options set on every
/// project after its own build file, so a project neither sets nor overrides them.
private let gradleInitScript = #"""
  // OneGate's standard, set on every project of the build once every project's own build file and afterEvaluate have
  // run, each value then held so a later change fails the build: detekt reads OneGate's configuration alone, on top of
  // detekt's default rules, with no baseline, no finding let pass and nothing excluded, and every Kotlin compilation
  // reports every warning as an error.
  def detektConfig = "CONFIG"
  def isKotlinCompile = { t ->
    t.hasProperty("compilerOptions") && t.class.name.contains("Kotlin") && t.class.name.contains("Compil")
  }
  def isDetekt = { t -> t.class.name.startsWith("dev.detekt.gradle.Detekt") && !t.class.name.contains("Baseline") }
  def hold = { property, value -> property.set(value); property.disallowChanges() }
  def silencing = { arg ->
    arg == "-nowarn" || arg.startsWith("-Xsuppress-warning") || arg.startsWith("-Xwarning-level")
  }
  gradle.projectsEvaluated {
    gradle.rootProject.allprojects { project ->
      project.tasks.matching(isDetekt).configureEach { task ->
        task.config.setFrom(project.files(detektConfig))
        task.config.disallowChanges()
        hold(task.buildUponDefaultConfig, true)
        hold(task.disableDefaultRuleSets, false)
        hold(task.allRules, false)
        hold(task.autoCorrect, false)
        hold(task.ignoreFailures, false)
        hold(task.failOnSeverity, task.failOnSeverity.get().class.enumConstants.find { it.name() == "Error" })
        task.baseline.set((File) null)
        task.baseline.disallowChanges()
        task.setExcludes([])
      }
      project.tasks.matching(isKotlinCompile).configureEach { task ->
        def options = task.compilerOptions
        hold(options.allWarningsAsErrors, true)
        hold(options.extraWarnings, true)
        hold(options.suppressWarnings, false)
        hold(options.freeCompilerArgs, options.freeCompilerArgs.get().findAll { !silencing(it) })
      }
    }
  }
  """#

/// The files `gradle(_:)` and `detekt(reading:classpath:jdkHome:jvmTarget:)` give the tools, one folder for each version,
/// written once: a path that stays the same keeps Gradle's configuration cache.
private func standardFile(_ name: String, holding text: String) throws -> String {
  let folder = "\(NSHomeDirectory())/.cache/onegate/\(oneGateVersion)"
  let file = "\(folder)/\(name)"
  if FileManager.default.contents(atPath: file) == Data(text.utf8) { return file }
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  try Data(text.utf8).write(to: URL(fileURLWithPath: file), options: .atomic)
  return file
}

/// The words that run Gradle by the project's wrapper in the folder they start in, with OneGate's init script first:
/// `passing(gradle([":app:detektDebug"]), in: "android", fix: …)`. A gate starts Gradle no other way.
public func gradle(_ arguments: [String]) throws -> [String] {
  if let other = arguments.first(where: initScriptGiven) {
    throw Refused(
      "gradle(_:) takes no init script of the gate's own (\(other)): OneGate's is the one, and a later one could set "
        + "the project's settings back; leave it out")
  }
  let configuration = try standardFile("detekt.yml", holding: detektConfiguration)
  let script = try standardFile(
    "onegate.gradle",
    holding: gradleInitScript.replacingOccurrences(of: "\"CONFIG\"", with: "\"\(configuration)\""))
  return ["./gradlew", "--init-script", script] + arguments
}

/// The words that run detekt's own program, for a project no app builds with Gradle (a library an app takes as source):
/// OneGate's configuration, every rule resolving types against `classpath`, by the JDK at `jdkHome`.
public func detekt(reading input: String, classpath: String, jdkHome: String, jvmTarget: String)
  throws
  -> [String]
{
  [
    "java", "-jar", try Jar.detekt.fetched(into: "\(NSHomeDirectory())/.cache/onegate/jars"),
    "--input", input,
    "--analysis-mode", "full", "--config",
    try standardFile("detekt.yml", holding: detektConfiguration),
    "--build-upon-default-config", "--classpath", classpath, "--jdk-home", jdkHome, "--jvm-target",
    jvmTarget,
  ]
}

private func initScriptGiven(_ word: String) -> Bool {
  word == "-I" || word == "--init-script" || word.hasPrefix("--init-script=")
    || (word.hasPrefix("-I") && word.count > 2)
}

/// The program the words start, past `env` and what it is given (`NAME=value`, `-u NAME`), with its index.
private func program(of words: [String]) -> Int? {
  guard var at = words.indices.first else { return nil }
  if (words[at] as NSString).lastPathComponent == "env" {
    at += 1
    while at < words.count, words[at].contains("=") || words[at].hasPrefix("-") {
      at += words[at] == "-u" ? 2 : 1
    }
  }
  return at < words.count ? at : nil
}

/// A Gradle started by its own words would take the project's settings, and detekt's program its own configuration:
/// refused, naming `gradle(_:)` and `detekt(reading:classpath:jdkHome:jvmTarget:)`.
func gradleRefusal(_ words: [String]) -> String? {
  guard let at = program(of: words) else { return nil }
  let name = (words[at] as NSString).lastPathComponent
  let rest = Array(words[(at + 1)...])
  let shown = words.joined(separator: " ")
  let byGradle =
    "start it by gradle(_:), which gives every project OneGate's detekt configuration and compiler options, as "
    + "passing(gradle([\":app:detektDebug\"]), in: \"android\", fix: …)"
  if ["sh", "bash", "zsh", "dash"].contains(name), rest.contains("-c"),
    rest.contains(where: { $0.contains("gradlew") || $0.contains("gradle ") })
  {
    return "\(shown) starts Gradle in a shell, with the project's own settings: \(byGradle)"
  }
  if ["gradlew", "gradle"].contains(name) {
    let script =
      (try? standardFile(
        "onegate.gradle",
        holding: gradleInitScript.replacingOccurrences(of: "\"CONFIG\"", with: "\"\(detektFile)\"")))
    guard rest.count >= 2, rest[0] == "--init-script", rest[1] == script,
      !rest.dropFirst(2).contains(where: initScriptGiven)
    else { return "\(shown) starts Gradle with the project's own settings: \(byGradle)" }
    return nil
  }
  if name == "java", let jar = rest.firstIndex(of: "-jar").map({ $0 + 1 }), jar < rest.count,
    (rest[jar] as NSString).lastPathComponent.hasPrefix("detekt-cli")
  {
    let configs = rest.indices.filter { rest[$0] == "--config" }.compactMap {
      $0 + 1 < rest.count ? rest[$0 + 1] : nil
    }
    guard configs == [detektFile], !rest.contains("--baseline") else {
      return
        "\(shown) runs detekt with a configuration or baseline other than OneGate's alone: run it by "
        + "detekt(reading:classpath:jdkHome:jvmTarget:), adding nothing to its words"
    }
  }
  return nil
}

/// Where OneGate's detekt configuration is kept for this version.
private var detektFile: String {
  "\(NSHomeDirectory())/.cache/onegate/\(oneGateVersion)/detekt.yml"
}
