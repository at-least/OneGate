import Foundation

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
      + "silent, as they are without the build's classpath and JDK, or detekt is not given OneGate's "
      + "configuration; give detekt both, by detekt(reading:classpath:jdkHome:jvmTarget:) or gradle(_:)"
    throw Refused(text.isEmpty ? said : "\(text)\n\(said)")
  }
  if let blind = analysisRefusal(text) { throw Refused(blind) }
  guard detektReportsThePlant(text) else {
    let said =
      "detekt ended with \(end) without reporting both plants in \(plant), the println as ForbiddenMethodCall at "
      + "4:5 and the Java platform type as HasPlatformType at 7:1: mend what the lines above say"
    let lines = why(text)
    throw Refused(lines.isEmpty ? said : "\(lines)\n\(said)")
  }
  // the run reads the sources beside the plant, so what it reports of them is refused as a run of their own is
  let found = findingsBesideThePlant(text)
  if !found.isEmpty {
    throw Refused(
      "\(found.joined(separator: "\n"))\ndetekt reported the lines above beside the plant: mend each as its rule asks"
    )
  }
}

/// The lines of detekt's output that report a finding (`path:line:column message [Rule]`) in a file but the plant.
func findingsBesideThePlant(_ output: String) -> [String] {
  output.split(separator: "\n").map(String.init).filter { line in
    line.contains(".kt") && line.hasSuffix("]")
      && line.range(of: #"\.kts?:\d+:\d+ "#, options: .regularExpression) != nil
      && !line.contains("\(detektPlantFile):")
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

/// detekt passes and reports a plant though its analysis could not resolve some lines, whose rules then check
/// nothing: the refusal of a run whose output says so.
private func analysisRefusal(_ text: String) -> String? {
  guard
    let line = text.split(separator: "\n").first(where: {
      $0.contains("compiler errors found during analysis")
    })
  else { return nil }
  return
    "\(line)\ndetekt's type-resolving rules are blind on the lines it could not resolve: run its words once by hand "
    + "with --debug added to list them, and mend each: a library missing from the classpath, a source read twice (a "
    + "source set that declares what another does, read in a run of its own), a call to what a compiler plugin "
    + "generates, which detekt never sees (X.serializer() is written serializer<X>())"
}

/// Runs detekt's program on `input` by `detekt(reading:classpath:jdkHome:jvmTarget:)`'s words and refuses what it
/// reports, and a run whose analysis could not resolve some lines: each source set is read so once, but the one
/// `refuseADetektThatMissesThePlant` reads with the plant, whose run refuses the same.
public func refuseWhatDetektReports(
  reading input: String, classpath: String, jdkHome: String, jvmTarget: String
)
  throws
{
  let (end, text) = try attempt(
    detekt(reading: input, classpath: classpath, jdkHome: jdkHome, jvmTarget: jvmTarget))
  if let refusal = detektRunRefusal(end: end, text: text) { throw Refused(refusal) }
}

/// Why a run of detekt's program is refused: an analysis that could not resolve some lines, then a finding.
func detektRunRefusal(end: End, text: String) -> String? {
  if let blind = analysisRefusal(text) { return blind }
  guard end == .exited(0) else {
    return
      "\(why(text))\ndetekt ended with \(end), reporting the lines above: mend each as its rule asks"
  }
  return nil
}
