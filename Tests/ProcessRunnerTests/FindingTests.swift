import Foundation
import Testing

@testable import ProcessRunner

@Test func aProgramsCandidatesFollowThePATHAndAFolderNotFromTheRootIsReadInTheFolderItStartsIn() {
  #expect(candidates("tool/x", on: nil, in: nil, from: "/here") == ["/here/tool/x"])
  #expect(candidates("./x", on: "/two", in: "sub", from: "/here") == ["/here/sub/./x"])
  #expect(candidates("/a/x", on: nil, in: "sub", from: "/here") == ["/a/x"])
  #expect(candidates("tool", on: nil, in: nil, from: "/here") == ["/usr/bin/tool", "/bin/tool"])
  #expect(
    candidates("tool", on: "one:/two:", in: nil, from: "/here")
      == ["/here/one/tool", "/two/tool", "/here/tool"])
  #expect(
    candidates("tool", on: "one:/two:", in: "sub", from: "/here")
      == ["/here/sub/one/tool", "/two/tool", "/here/sub/tool"])
  #expect(
    candidates("tool", on: "one:/two:", in: "/there", from: "/here")
      == ["/there/one/tool", "/two/tool", "/there/tool"])
}

@Test func aWaitTheSystemRefusesIsNoEnd() {
  // this process's own pid is no child of it
  #expect(throws: Refused.self) { try Running.ended(getpid(), options: 0) }
}
