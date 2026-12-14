import Foundation

/// Refuses `project` unless it holds the bytes of `shared`, the detekt configuration every Kotlin project holds a copy
/// of: a String comparison would take a composed and a decomposed letter for one.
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

/// Refuses a detekt whose type-resolving rules are silent, as they are with no error when its classpath or JDK is
/// wrong: writes DetektPlant.kt, a file of `package` in `folder` holding a println, runs `detekt`, given the plant's
/// path, and removes the file, and refuses unless detekt ended with another status than 0 and reported the println as
/// ForbiddenMethodCall. A folder that holds DetektPlant.kt already is refused, as removing the plant would delete that
/// file. The plant is in `folder` while `detekt` runs: a folder of a copy of the sources keeps it out of the tree.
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
  try Data("package \(package)\n\ninternal fun detektPlant() {\n    println(\"plant\")\n}\n".utf8)
    .write(
      to: URL(fileURLWithPath: plant))
  let ran = Result { try detekt(plant) }
  do {
    try FileManager.default.removeItem(atPath: plant)
  } catch {
    throw Refused("\(plant), the planted println, cannot be removed: \(error); remove it")
  }
  let (end, text) = try ran.get()
  guard end != .exited(0) else {
    let said =
      "detekt passed with a println planted in \(plant): its type-resolving rules are silent, as they are without "
      + "the build's classpath and JDK, or detekt.yml turns ForbiddenMethodCall off; give detekt both, and keep the "
      + "rule on"
    throw Refused(text.isEmpty ? said : "\(text)\n\(said)")
  }
  guard detektReportsThePlant(text) else {
    let said =
      "detekt ended with \(end) without reporting the println planted in \(plant) as ForbiddenMethodCall at 4:5: "
      + "mend what the lines above say"
    let lines = why(text)
    throw Refused(lines.isEmpty ? said : "\(lines)\n\(said)")
  }
}

let detektPlantFile = "DetektPlant.kt"

/// Whether detekt's `output` reports the planted println, by its 2.0 format `File.kt:line:column message [Rule]`.
func detektReportsThePlant(_ output: String) -> Bool {
  output.split(separator: "\n").contains {
    $0.contains("\(detektPlantFile):4:5 ") && $0.hasSuffix("[ForbiddenMethodCall]")
  }
}
