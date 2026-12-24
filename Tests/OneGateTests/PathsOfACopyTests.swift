import Testing

@testable import OneGate
@testable import OneGateSteps

/// macOS's temporary folder is a link, `/var/…` to `/private/var/…`, and a program that is given a copy by one of the two
/// may name it by the other: neither is told, as the copy is gone once the words are read.
@Test(arguments: ["/private/var/folders/x/T/gate-1", "/var/folders/x/T/gate-1", "/tmp/gate-1"])
func whatAProgramSaysOfACopyNamesTheFileByEitherPathOfTheTemporaryFolder(folder: String) {
  let bare = folder.hasPrefix("/private") ? String(folder.dropFirst("/private".count)) : folder
  let said = "/private\(bare)/home/a: no manifest\n'\(bare)/home/b' beside /home/c"
  #expect(withoutTheFolder(folder, in: said) == "/home/a: no manifest\n'/home/b' beside /home/c")
}
