import Foundation

/// Refuses a frozen file that is gone or holds other bytes than those its SHA-256 names. `frozen` is each file's path
/// from the repository's root and its SHA-256, as `gateMain(frozen:)` is given them: what ran somewhere and is compared
/// there byte for byte, as a database's migration. The standard asks nothing else of such a file, as the mend of any
/// finding would change it.
func refuseFrozenFilesChanged(_ frozen: [String: String], repository: String) throws {
  let listed = Set(try files(under: ["."], endingIn: "", repository: repository))
  try refuseTogether(
    frozen.sorted { $0.key < $1.key }.map { path, sum in
      {
        // as git lists it: the rules leave the file by that name, and by ./a would not know it
        guard listed.contains(path), FileManager.default.fileExists(atPath: "\(repository)/\(path)")
        else {
          throw Refused(
            "\(path) is frozen by gateMain(frozen:) and is not in the repository: put it back, as git log "
              + "--diff-filter=D -- \(path) names the commit that deleted it; a path written wrong is mended in "
              + "gateMain(frozen:)")
        }
        let found = try answer(["sha256sum", path], in: repository).prefix { $0 != " " }
        guard sum.wholeMatch(of: /[0-9a-f]{64}/) != nil else {
          throw Refused(
            "gateMain(frozen:) gives \(path) \"\(sum)\", which is no SHA-256: the file's is \(found)"
          )
        }
        if found != sum {
          throw Refused(
            "\(path) is frozen by gateMain(frozen:) and was changed: its SHA-256 is \(found), wanted \(sum): put it back "
              + "as it was, git log --oneline -- \(path) names the commits that changed it and git checkout <commit> -- "
              + "\(path) takes one's; what is to change goes in a new file")
        }
      }
    })
}
