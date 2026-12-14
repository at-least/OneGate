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
      # a line's width shapes text for a reader, and ktfmt lays out every line: it writes past 100 columns what it
      # cannot break (a long string, a trailing comma after one), which this rule would refuse
      active: false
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

/// Where the files `gradle(_:)` and `detekt(reading:classpath:jdkHome:jvmTarget:)` give the tools are kept, one
/// folder for each version: a path that stays the same keeps Gradle's configuration cache.
private var standardFolder: String { "\(NSHomeDirectory())/.cache/onegate/\(oneGateVersion)" }
private var detektFile: String { "\(standardFolder)/detekt.yml" }
private var initScriptFile: String { "\(standardFolder)/onegate.gradle" }

/// Writes the files words name that are OneGate's, as a program is started with them: the words are made before,
/// with nothing to fail.
func writeStandardFiles(namedIn words: [String]) throws {
  let files = [
    detektFile: detektConfiguration,
    initScriptFile: gradleInitScript.replacingOccurrences(
      of: "\"CONFIG\"", with: "\"\(detektFile)\""),
  ]
  for (file, text) in files
  where words.contains(file) || (file == detektFile && words.contains(initScriptFile)) {
    if FileManager.default.contents(atPath: file) == Data(text.utf8) { continue }
    try FileManager.default.createDirectory(
      atPath: standardFolder, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: URL(fileURLWithPath: file), options: .atomic)
  }
}

/// The words that run Gradle by the project's wrapper with OneGate's init script first. `./gradlew` is the folder's
/// own, so the words start in the Gradle project's folder: `passing(gradle([":app:detektDebug"]), in: "android",
/// fix: …)`, never `-p` from elsewhere. A gate starts Gradle no other way, and gives it no init script of its own.
public func gradle(_ arguments: [String]) -> [String] {
  ["./gradlew", "--init-script", initScriptFile] + arguments
}

/// The words that run detekt's own program, for a project no app builds with Gradle (a library an app takes as source):
/// OneGate's configuration, every rule resolving types against `classpath`, by the JDK at `jdkHome`. `input` and
/// `classpath` each take several paths separated by `:`, read in that order: a source set that declares what another
/// declares (a runtime source set and main) is read as Gradle compiles them, in runs of its own.
public func detekt(reading input: String, classpath: String, jdkHome: String, jvmTarget: String)
  throws
  -> [String]
{
  [
    "java", "-jar", try Jar.detekt.fetched(into: "\(NSHomeDirectory())/.cache/onegate/jars"),
    "--input", input,
    "--analysis-mode", "full", "--config",
    detektFile,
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
    guard rest.count >= 2, rest[0] == "--init-script", rest[1] == initScriptFile else {
      return "\(shown) starts Gradle with the project's own settings: \(byGradle)"
    }
    if let other = rest.dropFirst(2).first(where: initScriptGiven) {
      return
        "\(shown) gives Gradle an init script of the gate's own (\(other)) after OneGate's, which could set the "
        + "project's settings back: leave it out of gradle(_:)'s arguments"
    }
    return nil
  }
  if name == "java", let jar = rest.firstIndex(of: "-jar").map({ $0 + 1 }), jar < rest.count,
    (rest[jar] as NSString).lastPathComponent.hasPrefix("detekt-cli")
  {
    // detekt(reading:…)'s words, each value in its place; any other word (--excludes, --baseline, a second
    // --config, --all-rules, a compiler argument) changes what detekt checks
    let shape = [
      "-jar", nil, "--input", nil, "--analysis-mode", "full", "--config", detektFile,
      "--build-upon-default-config",
      "--classpath", nil, "--jdk-home", nil, "--jvm-target", nil,
    ]
    guard rest.count == shape.count, zip(rest, shape).allSatisfy({ $1 == nil || $0 == $1 }) else {
      return
        "\(shown) runs detekt otherwise than OneGate's configuration alone has it: run it by "
        + "detekt(reading:classpath:jdkHome:jvmTarget:), adding nothing to its words"
    }
  }
  return nil
}

/// What a Java runtime here answers when asked, once for the process: nil when one runs. Gradle and detekt's program
/// need one, and a Mac with none has a `java` that only says so, which a task's failure would otherwise stand for.
private let javaHere: String? = {
  if let home = ProcessInfo.processInfo.environment["JAVA_HOME"] {
    return FileManager.default.isExecutableFile(atPath: "\(home)/bin/java")
      ? nil : "JAVA_HOME \(home) holds no bin/java"
  }
  guard let (end, text) = try? attempt(["java", "-version"]) else {
    return "no java is on the PATH"
  }
  return end == .exited(0) ? nil : text
}()

/// Gradle or detekt's program started where no Java runtime runs: refused before it starts, as the gate's fix for a
/// failed task would point the wrong way.
func javaRefusal(_ words: [String], java: @autoclosure () -> String? = javaHere) -> String? {
  guard let first = words.first else { return nil }
  let name = (first as NSString).lastPathComponent
  let detekt =
    name == "java" && words.contains { ($0 as NSString).lastPathComponent.hasPrefix("detekt-cli") }
  guard name == "gradlew" || detekt, let answer = java() else { return nil }
  return
    "\(words.joined(separator: " ")) needs a Java runtime, and none runs here (\(answer)): run this part where Java "
    + "is (Android and Kotlin build on lab), or skip it on this system"
}
