import Foundation
import OneGate
import OneGateFixtures
import Testing

@Test func aDetektConfigurationOtherThanTheSharedOneIsRefused() throws {
  try inFolder { folder in
    let shared = "\(folder)/shared.yml"
    let project = "\(folder)/detekt.yml"
    try Data("style:\n  active: true\n".utf8).write(to: URL(fileURLWithPath: shared))
    try Data("style:\n  active: true\n".utf8).write(to: URL(fileURLWithPath: project))
    try refuseADetektConfigurationOtherThan(shared: shared, project: project)

    // é composed and decomposed: equal as Strings, not as bytes
    try Data("style:\n  active: true # \u{E9}\n".utf8).write(to: URL(fileURLWithPath: shared))
    try Data("style:\n  active: true # e\u{301}\n".utf8).write(to: URL(fileURLWithPath: project))
    #expect {
      try refuseADetektConfigurationOtherThan(shared: shared, project: project)
    } throws: {
      "\($0)"
        == "\(project) is not \(shared) byte for byte: copy the shared file over it, and put a rule "
        + "of this project's alone in detekt-local.yml beside it, with its reason"
    }

    #expect {
      try refuseADetektConfigurationOtherThan(shared: "\(folder)/none.yml", project: project)
    } throws: {
      "\($0)".hasPrefix(
        "\(folder)/none.yml, the detekt configuration of every project, cannot be read")
    }
  }
}

@Test func aDetektThatReportsThePlantedPrintlnPasses() throws {
  try inFolder { folder in
    var planted = ""
    try refuseADetektThatMissesThePlant(package: "app.gate", in: folder) { plant in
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

@Test func aDetektThatPassedWithThePlantIsRefusedAsSilent() throws {
  try inFolder { folder in
    #expect {
      try refuseADetektThatMissesThePlant(package: "app.gate", in: folder) { _ in (.exited(0), "") }
    } throws: {
      "\($0)"
        == "detekt passed with a println and a Java platform type planted in \(folder)/DetektPlant.kt: its "
        + "type-resolving rules are silent, as they are without the build's classpath and JDK, or detekt.yml turns "
        + "ForbiddenMethodCall or HasPlatformType off; give detekt both, and keep the rules on"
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
      try refuseADetektThatMissesThePlant(package: "app.gate", in: folder) { _ in
        (.exited(1), "BUILD FAILED")
      }
    } throws: {
      "\($0)"
        == "BUILD FAILED\ndetekt ended with exit status 1 without reporting both plants in "
        + "\(folder)/DetektPlant.kt, the println as ForbiddenMethodCall at 4:5 and the Java platform type as "
        + "HasPlatformType at 7:1: mend what the lines above say"
    }
    for output in others {
      #expect(throws: Refused.self, "\(output)") {
        try refuseADetektThatMissesThePlant(package: "app.gate", in: folder) { _ in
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
      try refuseADetektThatMissesThePlant(package: "app.gate", in: folder) { _ in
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
      try refuseADetektThatMissesThePlant(package: "app.gate", in: folder) { _ in
        throw Refused("interrupted")
      }
    }
    #expect(!FileManager.default.fileExists(atPath: "\(folder)/DetektPlant.kt"))
  }
}

@Test func aPlantOfNoPackageIsRefusedBeforeDetektRuns() {
  #expect {
    try refuseADetektThatMissesThePlant(package: "", in: "/nonexistent") { _ in (.exited(1), "") }
  } throws: {
    "\($0)"
      == "the plant's package is empty: give the package of the sources detekt reads, as app.api"
  }
}
