import Foundation

/// By bytes: a String comparison would take a composed and a decomposed letter for one.
public func refuseADetektConfigurationOtherThan(shared: String, project: String) throws {
  guard let sharedBytes = FileManager.default.contents(atPath: shared) else {
    throw Refused(
      "\(shared), the detekt configuration of every project, cannot be read: clone or pull the repository that "
        + "holds it")
  }
  guard FileManager.default.contents(atPath: project) == sharedBytes else {
    throw Refused(
      "\(project) is not \(shared) byte for byte: copy the shared file over it, and put a rule of this project's "
        + "alone in detekt-local.yml beside it, with its reason")
  }
}

public func refuseADetektThatMissesThePlant(
  package: String, in folder: String, detekt: (_ plant: String) throws -> (end: End, text: String)
) throws {
  guard !package.isEmpty else {
    throw Refused(
      "the plant's package is empty: give the package of the sources detekt reads, as app.api")
  }
  let plant = "\(folder)/\(detektPlantFile)"
  guard !FileManager.default.fileExists(atPath: plant) else {
    throw Refused(
      "\(plant) is there already, and the plant is written there and removed: rename that file, or plant in "
        + "another folder")
  }
  let planted = """
    package \(package)

    internal fun detektPlant() {
        println("plant")
    }

    fun detektPlantOfJava() = System.getProperty("plant")

    """
  try Data(planted.utf8).write(to: URL(fileURLWithPath: plant))
  let ran = Result { try detekt(plant) }
  do {
    try FileManager.default.removeItem(atPath: plant)
  } catch {
    throw Refused("\(plant), the plant, cannot be removed: \(error); remove it")
  }
  let (end, text) = try ran.get()
  guard end != .exited(0) else {
    let said =
      "detekt passed with a println and a Java platform type planted in \(plant): its type-resolving rules are "
      + "silent, as they are without the build's classpath and JDK, or detekt.yml turns ForbiddenMethodCall or "
      + "HasPlatformType off; give detekt both, and keep the rules on"
    throw Refused(text.isEmpty ? said : "\(text)\n\(said)")
  }
  guard detektReportsThePlant(text) else {
    let said =
      "detekt ended with \(end) without reporting both plants in \(plant), the println as ForbiddenMethodCall at "
      + "4:5 and the Java platform type as HasPlatformType at 7:1: mend what the lines above say"
    let lines = why(text)
    throw Refused(lines.isEmpty ? said : "\(lines)\n\(said)")
  }
}

let detektPlantFile = "DetektPlant.kt"

func detektReportsThePlant(_ output: String) -> Bool {
  let lines = output.split(separator: "\n")
  func reported(_ place: String, _ rule: String) -> Bool {
    lines.contains { $0.contains("\(detektPlantFile):\(place) ") && $0.hasSuffix("[\(rule)]") }
  }
  // the println needs the Kotlin library on the classpath, the platform type the JDK
  return reported("4:5", "ForbiddenMethodCall") && reported("7:1", "HasPlatformType")
}
