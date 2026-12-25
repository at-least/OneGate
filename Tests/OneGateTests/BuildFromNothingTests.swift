import Testing

@testable import OneGateSteps

/// The whole folder of a build is deleted by what is answered here, so a path of another form is none.
@Test(arguments: [
  ("/w/app/.build/out/Products/Debug", "/w/app/.build/out"),
  ("/w/app/.build/out/Products/Debug-linux-x86_64", "/w/app/.build/out"),
  (
    "/w/app/.build/arm64-apple-macosx/debug", "/w/app/.build/arm64-apple-macosx/debug"
  ),
  ("/w/app/.build/debug", nil), ("/home/me/release", nil), ("/out/Products/Debug", nil),
  ("out/Products/Debug", nil), ("/w/app/.build/out/Products", nil), ("", nil),
  ("warning: x\n/w/app/.build/other/Debug", nil),
])
func theFolderOfABuildIsToldByTheFolderOfItsPrograms(programs: String, build: String?) {
  #expect(folderOfTheBuild(withItsPrograms: programs) == build)
}
