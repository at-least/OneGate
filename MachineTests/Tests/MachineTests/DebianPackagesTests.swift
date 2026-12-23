#if os(Linux)
  import ProcessRunner
  import Testing

  /// The programs whose Debian package has another name: an image with the packages the refusals name holds them all.
  @Test func anImageWithThePackagesTheRefusalsNameHoldsTheirPrograms() throws {
    let programs = ["java", "node", "pgrep"]
    let swift = try #require(
      try answer(["swift", "--version"]).split(separator: " ").first { $0.first?.isNumber == true })
    func image(_ packages: [String]) -> String {
      """
      FROM swift:\(swift)-trixie
      RUN apt-get update -q && apt-get install -qy --no-install-recommends curl \(packages.joined(separator: " ")) \
          && rm -rf /var/lib/apt/lists/*

      """
    }
    let gate = describedGate(try programs.map { try step($0, [$0, "--version"]) })
    try inRepository([
      "src/a": "1", ".gitignore": ".build/\n", "one-gate.json": gate,
      "one-gate.Dockerfile": image([]),
    ]) { folder in
      let laidOut = try oneGate("format", in: folder)
      #expect(laidOut.end == .exited(0), "\(laidOut.text)")
      let refused = try oneGate("test", "--all", in: folder)
      #expect(refused.end == .exited(1), "\(refused.text)")
      var packages: [String] = []
      for said in refused.text.matches(of: /add the Debian package ([^ ]+), which holds ([a-z]+),/)
      where !packages.contains(String(said.output.1)) {
        packages.append(String(said.output.1))
      }
      try #require(packages.count == programs.count, "\(refused.text)")
      try write(["one-gate.Dockerfile": image(packages)], in: folder)
      let held = try oneGate("test", "--all", in: folder)
      #expect(held.end == .exited(0), "\(held.text)")
    }
  }
#endif
