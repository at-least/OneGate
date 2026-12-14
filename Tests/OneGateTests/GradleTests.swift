import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

/// A Gradle started by its own words would build with the project's own detekt configuration and compiler options.
/// A Gradle started by its own words would build with the project's own detekt configuration and compiler options.
@Test func gradleIsStartedByGradleAlone() throws {
  let ours = gradle([":app:detektDebug"])
  for words in [
    ["./gradlew", ":app:detektDebug"], ["android/gradlew", "test"], ["gradle", "build"],
    ["env", "JAVA_HOME=/j", "./gradlew", "build"], ["env", "-u", "GIT_DIR", "./gradlew", "build"],
    [
      "./gradlew", "--init-script", "/elsewhere/.cache/onegate/\(oneGateVersion)/onegate.gradle",
      "build",
    ],
    ["sh", "-c", "cd android && ./gradlew build"], ["bash", "-c", "gradle build"],
  ] {
    #expect(gradleRefusal(words)?.contains("start it by gradle(_:)") == true, "\(words)")
    #expect(throws: Refused.self) { try attempt(words) }
  }
  #expect(gradleRefusal(ours) == nil)
  // a word that names gradlew is no start of it
  for words in [
    ["swift", "build"], ["git", "grep", "-n", "x", "--", ":!*/gradlew"],
    ["git", "ls-files", "--", "android/gradle"],
    ["shellcheck", "android/gradlew"],
  ] {
    #expect(gradleRefusal(words) == nil, "\(words)")
  }
  for later in [
    ["-I", "/elsewhere/later.gradle", "build"], ["--init-script=/elsewhere/later.gradle"],
  ] {
    #expect(
      gradleRefusal(gradle(later))?.hasSuffix(
        "after OneGate's, which could set the project's settings back: leave it out of gradle(_:)'s arguments"
      )
        == true)
  }
}

/// detekt's own program is run with OneGate's configuration alone, and no baseline.
@Test func detektsProgramIsRunWithOneGatesConfigurationAlone() throws {
  let configuration = "\(NSHomeDirectory())/.cache/onegate/\(oneGateVersion)/detekt.yml"
  let jar = "/home/x/.cache/onegate/jars/detekt-cli-2.0.0-alpha.8-all.jar"
  let run = [
    "java", "-jar", jar, "--input", "src", "--analysis-mode", "full", "--config", configuration,
    "--build-upon-default-config", "--classpath", "a.jar", "--jdk-home", "/jdk", "--jvm-target",
    "17",
  ]
  #expect(gradleRefusal(run) == nil)
  // detekt(reading:…)'s own words are the shape allowed
  #expect(
    gradleRefusal(try detekt(reading: "src", classpath: "a.jar", jdkHome: "/jdk", jvmTarget: "17"))
      == nil)
  for words in [
    ["java", "-jar", jar, "--input", "src", "--config", "detekt.yml"],
    ["java", "-jar", jar, "--input", "src"],
    run + ["--config", "detekt-local.yml"], run + ["--baseline", "baseline.xml"],
    run + ["--excludes", "**/A.kt"],
    run + ["--all-rules"], run + ["-Xplugin=x.jar"], Array(run.dropLast(2)),
  ] {
    #expect(
      gradleRefusal(words)?.contains("detekt(reading:classpath:jdkHome:jvmTarget:)") == true,
      "\(words)")
  }
}

/// The tests that read or remove OneGate's files in the cache, one at a time.
@Suite(.serialized) struct StandardFiles {
  /// gradle(_:)'s words name the init script, which is written as they start a program.
  @Test func theInitScriptIsWrittenAsGradleIsStarted() throws {
    let script = gradle([])[2]
    try? FileManager.default.removeItem(atPath: script)
    let (end, _) = try attempt(["test", "-f", script])
    #expect(end == .exited(0))
  }

  @Test func gradlesInitScriptGivesOneGatesDetektConfiguration() throws {
    let words = gradle(["build"])
    // the words name the files, written as the words start a program
    try writeStandardFiles(namedIn: words)
    #expect(words.first == "./gradlew")
    #expect(words.last == "build")
    let script = try String(contentsOfFile: words[2], encoding: .utf8)
    let configuration = words[2].replacingOccurrences(of: "onegate.gradle", with: "detekt.yml")
    #expect(script.contains("def detektConfig = \"\(configuration)\""))
    #expect(FileManager.default.contents(atPath: configuration) == Data(detektConfiguration.utf8))
    // each value held, so a project's later change fails the build
    for held in [
      "hold(options.allWarningsAsErrors, true)", "hold(options.extraWarnings, true)",
      "hold(options.suppressWarnings, false)", "hold(task.ignoreFailures, false)",
      "hold(task.disableDefaultRuleSets, false)", "hold(task.buildUponDefaultConfig, true)",
      "task.baseline.disallowChanges()", "task.config.disallowChanges()", "task.setExcludes([])",
      "it.name() == \"Error\"", "-Xsuppress-warning",
    ] {
      #expect(script.contains(held), "\(held)")
    }
  }
}

@Test func aRuleSuppressedInAFileIsRefusedInEveryWayItIsWrittenAndACompilerWarningIsNot() throws {
  let text = """
    @file:Suppress("detekt:MagicNumber", "DEPRECATION")
    package app
    class A {
        @Suppress("TooGenericExceptionCaught")
        fun f() {}
        @Suppress(
            "SwallowedException",
            "UNCHECKED_CAST",
        )
        fun g() {}
        @get:Suppress("FunctionNaming") val h = 1
        @kotlin.Suppress(names = ["LongMethod"]) fun i() {}
        @[Suppress("ReturnCount")] fun j() {}
        @Suppress(RULE) fun k() {}
        @SuppressWarnings("unused") fun l() {}
        @Suppress("DEPRECATION") @Suppress("MagicNumber") fun m() {}
        @Suppress(names = ["DEPRECATION"]) fun n() {}
        // @Suppress("InAComment")
        /* @Suppress("InABlock") */
        val suppress = 1
    }
    """
  #expect(
    suppressions(in: text) == [
      "1: detekt:MagicNumber", "4: TooGenericExceptionCaught", "6: SwallowedException",
      "11: FunctionNaming",
      "12: LongMethod", "13: ReturnCount", "14: a name given by RULE", "15: unused",
      "16: MagicNumber",
    ])
  _ = try inRepository([
    "app/A.kt": "fun f() {\n    @Suppress(\"TooGenericExceptionCaught\")\n    val a = 1\n}\n",
    "app/Api.generated.kt":
      "// Code generated by OneRPC. DO NOT EDIT.\n@file:Suppress(\"MagicNumber\")\n",
  ]) { folder in
    #expect {
      try refuseWhatIsNotTheStandard(repository: folder)
    } throws: {
      "\($0)".hasPrefix(
        "app/A.kt:2: TooGenericExceptionCaught\nthe standard takes no rule suppressed in a file")
    }
  }
}

/// detekt's configuration leaves out a file by its name, so a file of that name is a generator's.
@Test func aFileNamedGeneratedThatSaysNothingOfItIsRefused() throws {
  _ = try inRepository(["app/Api.generated.kt": "package app\n"]) { folder in
    #expect {
      try refuseWhatIsNotTheStandard(repository: folder)
    } throws: {
      "\($0)".hasPrefix("app/Api.generated.kt: a file named .generated.kt is a generator's")
    }
  }
}

/// A run of detekt's program is refused for a finding, and for an analysis that could not resolve some lines though
/// it found nothing; a clean run passes.
@Test func aDetektRunIsRefusedForAFindingAndForABlindAnalysis() {
  #expect(detektRunRefusal(end: .exited(0), text: "") == nil)
  #expect(
    detektRunRefusal(end: .exited(2), text: "A.kt:1:1 println is forbidden. [ForbiddenMethodCall]")?
      .hasSuffix(
        "detekt ended with exit status 2, reporting the lines above: mend each as its rule asks")
      == true)
  #expect(
    detektRunRefusal(end: .exited(0), text: "There were 3 compiler errors found during analysis.")?
      .hasPrefix(
        "There were 3 compiler errors found during analysis.\ndetekt's type-resolving rules are blind"
      ) == true)
}

/// Where no Java runs, Gradle and detekt's program are refused as they start, naming that, and nothing else is.
@Test func gradleWhereNoJavaRunsIsRefusedNamingIt() {
  let none = "The operation couldn't be completed. Unable to locate a Java Runtime."
  #expect(
    javaRefusal(gradle(["lintDebug"]), java: none)?.contains(
      "needs a Java runtime, and none runs here (The operation couldn't be completed. Unable to locate a Java Runtime.)"
    )
      == true)
  #expect(javaRefusal(["java", "-jar", "/j/detekt-cli-2.0.0-alpha.8-all.jar"], java: none) != nil)
  #expect(javaRefusal(gradle(["lintDebug"]), java: nil) == nil)
  #expect(javaRefusal(["java", "-version"], java: none) == nil)
  #expect(javaRefusal(["swift", "build"], java: none) == nil)
}
