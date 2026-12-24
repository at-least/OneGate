#if os(Linux)
  import Foundation
  import ProcessRunner
  import Testing

  /// Whether this user may make a mount of its own, as one on Ubuntu may not.
  private let mayMount =
    (try? attempt(["unshare", "--user", "--map-root-user", "--mount", "true"]).end) == .exited(0)

  /// What a killed run left holds a folder of the same disk and one in memory, each mounted there: the next run removes all
  /// but them, says so, and neither touches what they hold nor its rights. It is here, as a whole gate's container lets
  /// nobody mount.
  @Test(.enabled(if: mayMount))
  func aMountInWhatAKilledRunLeftIsLeftWithAllItHolds() throws {
    try inRepository(["a": "a"]) { repository in
      let beside = "\(repository)/.."
      try write(
        ["machines/in/file": "kept", "temporary/og0/killed/deep/a": "a"], in: beside)
      // what is left of the killed run's folder is told in brackets, by its paths from there
      let script = """
        mkdir -p "$2/bound" "$2/deep/memory" && chmod 700 "$2/.." && chmod 500 "$1/in" || exit 9
        mount --bind "$1" "$2/bound" && mount -t tmpfs none "$2/deep/memory" || exit 9
        echo kept >"$2/deep/memory/file"
        TMPDIR="$3" "$4" trailers HEAD
        echo "left [$(cd "$2" && find . | LC_ALL=C sort | tr '\\n' ' ')]"
        echo "rights [$(stat -c %a "$1/in")] file [$(cat "$1/in/file")]"
        umount "$2/bound" "$2/deep/memory" && TMPDIR="$3" "$4" trailers HEAD
        echo "then [$(ls -A "$3"/og0)]"
        """
      let folder = try answer(["realpath", beside], in: repository)
      let its = "\(folder)/temporary/og0/killed"
      let ran = try attempt(
        [
          "unshare", "--user", "--map-root-user", "--mount", "sh", "-c", script, "sh",
          "\(folder)/machines", its, "\(folder)/temporary", try programUnderTest(),
        ], in: repository)
      #expect(ran.end == .exited(0), "\(ran.text)")
      for said in [
        "\(its)/bound: a mount, of which nothing is removed: umount it",
        "\(its)/deep/memory: a mount, of which nothing is removed: umount it",
        "left [. ./bound ./bound/in ./bound/in/file ./deep ./deep/memory ./deep/memory/file ]",
        "rights [500] file [kept]", "removed 1 temporary folder of runs that were killed",
        "then []",
      ] {
        #expect(ran.text.contains(said), "\(said): \(ran.text)")
      }
      #expect(try String(contentsOfFile: "\(folder)/machines/in/file", encoding: .utf8) == "kept")
      // else the test's own folder could not be deleted
      try run(
        ["chmod", "700", "\(folder)/machines/in"], output: .ofThisProcess, errors: .ofThisProcess)
    }
  }
#endif
