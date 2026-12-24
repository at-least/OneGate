import Foundation

/// How many programs one look at the standard has running at the same time, on a machine of `processors`: no more than it
/// has processors, for all its groups together.
///
/// A program it starts (SwiftPM, basedpyright, tsc, shellcheck) keeps a processor busy, so more of them than processors only
/// wait for each other. Memory asks for no bound of its own: with this one, a look at a repository of Swift, Python,
/// TypeScript and shell took 260 MB at most on 3 processors and 530 MB on 24, the programs' included.
///
/// A group starts one program after another, but for the group of the packages, which asks SwiftPM of several packages side by
/// side. The two numbers are fixed before anything starts, so no group waits for a place that another holds.
struct ProgramsAtOnce {
  /// The groups at work at the same time, that of the packages among them.
  let groups: Int
  /// The packages that the group of the packages asks SwiftPM of at the same time.
  let packages: Int

  /// Half of the processors at most go to the other groups, and what is left to the packages.
  init(processors: Int) {
    let others = max(0, processors - 1) / 2
    groups = others + 1
    packages = max(1, processors - others)
  }
}
