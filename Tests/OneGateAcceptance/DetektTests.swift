import Foundation
import OneGate
import OneGateFixtures
import Testing

@Test func aDetektThatReportsThePlantedPrintlnPasses() throws {
  try inFolder { folder in
    var planted = ""
    try refuseADetektThatMissesThePlant(package: "app.gate", in: folder, linesByHand: "type this") {
      plant in
      #expect(plant == "\(folder)/DetektPlant.kt")
      planted = try String(contentsOfFile: plant, encoding: .utf8)
      return (
        .exited(2),
        "\(folder)/DetektPlant.kt:4:5 The method println is forbidden. [ForbiddenMethodCall]\n"
          + "\(folder)/DetektPlant.kt:7:1 detektPlantOfJava has a platform type. [HasPlatformType]"
      )
    }
    #expect(
      planted.split(separator: "\n", omittingEmptySubsequences: false)[3]
        == "    println(\"plant\")")
    #expect(
      planted.split(separator: "\n", omittingEmptySubsequences: false)[6]
        == "fun detektPlantOfJava() = System.getProperty(\"plant\")")
    #expect(planted.hasPrefix("package app.gate\n"))
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/DetektPlant.kt"))
  }
}

/// detekt reports the plant though its analysis could not resolve some lines, whose rules then check nothing.
/// The plant's run reads the sources beside it, so a finding of theirs is refused there, and they are read once.
@Test func aFindingBesideThePlantIsRefused() throws {
  _ = try inFolder { folder in
    #expect {
      try refuseADetektThatMissesThePlant(package: "app.gate", in: folder, linesByHand: "type this")
      { _ in
        (
          .exited(2),
          "\(folder)/DetektPlant.kt:4:5 The method println is forbidden. [ForbiddenMethodCall]\n"
            + "\(folder)/DetektPlant.kt:7:1 detektPlantOfJava has a platform type. [HasPlatformType]\n"
            + "\(folder)/Api.kt:12:3 The caught exception is too generic. [TooGenericExceptionCaught]"
        )
      }
    } throws: {
      "\($0)"
        == "\(folder)/Api.kt:12:3 The caught exception is too generic. [TooGenericExceptionCaught]\n"
        + "detekt reported the lines above beside the plant: mend each as its rule asks"
    }
  }
}

@Test func aDetektWhoseAnalysisFoundCompilerErrorsIsRefused() throws {
  _ = try inFolder { folder in
    #expect {
      try refuseADetektThatMissesThePlant(package: "app.gate", in: folder, linesByHand: "type this")
      { _ in
        (
          .exited(2),
          "There were 30 compiler errors found during analysis. This affects accuracy of reporting.\n"
            + "\(folder)/DetektPlant.kt:4:5 The method println is forbidden. [ForbiddenMethodCall]\n"
            + "\(folder)/DetektPlant.kt:7:1 detektPlantOfJava has a platform type. [HasPlatformType]"
        )
      }
    } throws: {
      "\($0)".hasPrefix(
        "There were 30 compiler errors found during analysis. This affects accuracy of reporting.\n"
          + "detekt's type-resolving rules are blind on the lines it could not resolve")
    }
  }
}

/// The println is not resolved where the Kotlin library is missing, so the plant is not reported either.
@Test func aBlindDetektThatPassedWithThePlantIsRefusedWithTheLinesToMend() throws {
  try inFolder { folder in
    let refused = #expect(throws: Refused.self) {
      try refuseADetektThatMissesThePlant(
        package: "app.gate", in: folder, linesByHand: "type this"
      ) { _ in
        (
          .exited(0),
          "Loaded extensions:\n/src/A.kt:4:5: error: unresolved reference 'println'.\n"
            + "There were 1 compiler errors found during analysis."
        )
      }
    }
    let said = refused?.description ?? ""
    #expect(said.hasPrefix("/src/A.kt:4:5: error: unresolved reference 'println'.\nThere were 1 "))
    #expect(said.hasSuffix("\ntype this"))
  }
}

@Test func aDetektThatPassedWithThePlantIsRefusedAsSilent() throws {
  try inFolder { folder in
    #expect {
      try refuseADetektThatMissesThePlant(package: "app.gate", in: folder, linesByHand: "type this")
      { _ in (.exited(0), "") }
    } throws: {
      "\($0)"
        == "detekt passed with a println and a Java platform type planted in \(folder)/DetektPlant.kt: its "
        + "type-resolving rules are silent, as they are without the build's classpath and JDK, or detekt is not given "
        + "OneGate's configuration; give detekt both, by the \"jars\" of a \"detekt\", or by the task of the "
        + "Gradle build that compiles them"
    }
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/DetektPlant.kt"))
  }
}

@Test func aDetektThatFailedWithoutReportingThePlantIsRefused() throws {
  let others = [
    "DetektPlant.kt:4:5 The magic number. [MagicNumber]",
    "DetektPlant.kt:4:5: The method println is forbidden. [ForbiddenMethodCall]",  // 1.23's format
    "OtherFile.kt:4:5 The method println is forbidden. [ForbiddenMethodCall]",
    "BUILD FAILED",
    // the platform type unreported: the JDK is not detekt's
    "DetektPlant.kt:4:5 The method println is forbidden. [ForbiddenMethodCall]",
  ]
  try inFolder { folder in
    #expect {
      try refuseADetektThatMissesThePlant(package: "app.gate", in: folder, linesByHand: "type this")
      { _ in
        (.exited(1), "BUILD FAILED")
      }
    } throws: {
      afterTheFileNamed(in: "\($0)")
        == "BUILD FAILED\ndetekt ended with exit status 1 without reporting both plants in "
        + "\(folder)/DetektPlant.kt, the println as ForbiddenMethodCall at 4:5 and the Java platform type as "
        + "HasPlatformType at 7:1: mend what the lines above say"
    }
    for output in others {
      #expect(throws: Refused.self, "\(output)") {
        try refuseADetektThatMissesThePlant(
          package: "app.gate", in: folder, linesByHand: "type this"
        ) { _ in
          (.exited(1), output)
        }
      }
    }
  }
}

@Test func aFolderThatHoldsDetektPlantAlreadyIsRefusedAndKeepsItsFile() throws {
  try inFolder { folder in
    let file = "\(folder)/DetektPlant.kt"
    try Data("a file of the project's\n".utf8).write(to: URL(fileURLWithPath: file))
    var ran = false
    #expect {
      try refuseADetektThatMissesThePlant(package: "app.gate", in: folder, linesByHand: "type this")
      { _ in
        ran = true
        return (.exited(1), "")
      }
    } throws: {
      "\($0)"
        == "\(file) is there already, and the plant is written there and removed: rename that file, or plant "
        + "in another folder"
    }
    #expect(!ran)
    #expect(try String(contentsOfFile: file, encoding: .utf8) == "a file of the project's\n")
  }
}

@Test func thePlantIsRemovedWhenDetektThrows() throws {
  try inFolder { folder in
    #expect(throws: Refused.self) {
      try refuseADetektThatMissesThePlant(package: "app.gate", in: folder, linesByHand: "type this")
      { _ in
        throw Refused("interrupted")
      }
    }
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/DetektPlant.kt"))
  }
}

@Test func aPlantOfNoPackageIsRefusedBeforeDetektRuns() {
  #expect {
    try refuseADetektThatMissesThePlant(package: "", in: "/nonexistent", linesByHand: "type this") {
      _ in (.exited(1), "")
    }
  } throws: {
    "\($0)"
      == "the plant's package is empty: give the package of the sources detekt reads, as app.api"
  }
}
