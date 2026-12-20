import Foundation
import OneGateFixtures
import Testing

@testable import OneGate

private func laidOutAgain(_ text: String) throws -> String {
  laidOut(try jsonWithLines(Data(text.utf8)))
}

@Test func theExampleARepositoryIsToldToWriteIsReadAndLaidOut() throws {
  let made = try description(
    reading: Data(exampleOfADescription.utf8), files: ["server/Package.swift"])
  #expect(made.parts.map(\.name) == ["server"])
  #expect(try laidOutAgain(exampleOfADescription) == exampleOfADescription)
}

/// The order written stays, as a check's name is read first and a step's reason beside what it is of.
@Test func eachEntryAndItsKeysStandOnLinesOfTheirOwnAndAShortValueOnItsKeys() throws {
  let long = String(repeating: "a", count: 60)
  let laid = try laidOutAgain(
    "{\"b\":[\"x\",\"é/\\\"\\n\"],\"a\":{\"k\":\"v\"},\"parts\":[{\"run\":[\"\(long)\",\"\(long)\"]},{}],\"n\":1,\"l\":[]}"
  )
  #expect(
    laid == """
      {
        "b": ["x", "é/\\"\\n"],
        "a": { "k": "v" },
        "parts": [
          {
            "run": [
              "\(long)",
              "\(long)"
            ]
          },
          {}
        ],
        "n": 1,
        "l": []
      }

      """)
  #expect(try laidOutAgain(laid) == laid)
}

/// A value stays on its key's line up to the 120th character, its comma counted.
@Test func aValueGoesOnTheLineThatHoldsItWhole() throws {
  for (length, lines, widest) in [(108, 4, 120), (109, 6, 115)] {
    let laid = try laidOutAgain(
      "{\"a\": [\"\(String(repeating: "b", count: length))\"], \"c\": 1}")
    #expect(laid.split(separator: "\n").count == lines, "\(laid)")
    #expect(laid.split(separator: "\n").map(\.count).max() == widest, "\(laid)")
  }
}

@Test func aDockerfileThatCopiesAFileOfTheRepositoryIsRefusedByItsLine() throws {
  try refuseCopiesIntoTheImage(
    "FROM swift:6.4-trixie\nCOPY --from=node:24 /usr/bin/node /usr/bin/\nADD https://example.com/a /a\nADD http://example.com/a /a\nRUN echo COPY\n"
      + "# COPY a /a\nRUN cat <<EOF >b && echo \\\n  ADD a /a\nCOPY a /a\nEOF\nCOPY <<-'END' /c\nADD a /a\n\tEND\n"
      + "RUN cat <<\\EOF >b\nCOPY a /a\nEOF\n"
      + "RUN cat <<'E\\OF' >b\nCOPY a /a\nE\\OF\n"
      + "RUN cat <<\"E\\OF\" >b\nCOPY a /a\nE\\OF\n"
      + "RUN cat <<\"E\\\\OF\" >b\nCOPY a /a\nE\\OF\n"
      + "RUN cat <<\"E\\`OF\" >b\nCOPY a /a\nE`OF\n"
  )
  let refused = #expect(throws: Refused.self) {
    try refuseCopiesIntoTheImage("FROM swift:6.4-trixie\ncopy \\\n  tools /tools\n")
  }
  #expect(
    refused?.description.hasPrefix(
      "\(containerFile):2: copy  tools /tools\nthe image is built from no file") == true)
}

/// Docker joins an instruction's lines first and reads its here-documents after the last of them, parts words at tabs
/// too, and takes a file of Windows' line ends.
@Test(arguments: [
  ("RUN cat <<EOF >b && echo \\\n  ok\nCOPY a /a\nEOF\nCOPY tools /tools\n", 6),
  ("COPY\ttools /tools\n", 2),
  ("RUN cat <<EOF >b\r\nhi\r\nEOF\r\nCOPY tools /tools\r\n", 5),
  // the shell's own <<< and a shift are no here-document, and neither is one of another instruction
  ("RUN cat <<<word && echo $((1<<n))\nENV A=a <<b\nCOPY tools /tools\n", 4),
  // its end is the whole word, and what no later line ends is none, which docker would refuse
  ("RUN cat <<END-OF-FILE >b\nhi\nEND-OF-FILE\nCOPY tools /tools\n", 5),
  ("RUN echo \"see <<EOF\"\nCOPY tools /tools\n", 3),
  // in quotes it starts none, though an empty line stands after it
  ("RUN grep \" <<\" /etc/a && grep ' <<' /etc/a\nCOPY tools /tools\n\n", 3),
  ("RUN cat <<A <<'D' >b\nCOPY a /a\nA\nCOPY d /d\nD\nCOPY tools /tools\n", 7),
])
func aCopyIsFoundWhereverDockerReadsOne(instructions: String, line: Int) throws {
  let refused = #expect(throws: Refused.self) {
    try refuseCopiesIntoTheImage("FROM swift:6.4-trixie\n\(instructions)")
  }
  #expect(
    refused?.description.hasPrefix("\(containerFile):\(line): COPY") == true,
    "\(refused?.description ?? "not refused")")
}

@Test func noCopyIsReadInAHereDocumentOfWhatAnotherImageIsToRun() throws {
  try refuseCopiesIntoTheImage(
    "FROM swift:6.4-trixie\nONBUILD RUN cat <<EOF >b\nCOPY a /a\nEOF\n")
}

/// The descriptions the other tests write pass the look at the layout, whatever the length of a script.
@Test func theFixturesDescriptionIsLaidOutWithAShortScriptAndALongOne() throws {
  for script in ["true", String(repeating: "a", count: 100)] {
    let description = describedGate(
      describedStep("s", script), describedStep("t", script),
      checks: [describedCheck("c", script), describedCheck("d", script)])
    try inRepository([descriptionFile: description]) {
      try refuseADescriptionNotLaidOut(repository: $0)
    }
  }
}
