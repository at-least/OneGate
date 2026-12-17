import Foundation

/// What words start, as the refusals of how Gradle, detekt and xcodebuild are started read them.
enum Started: Equatable {
  /// A program, by its file's name, with its words and the variables `env` sets for it.
  case program(String, [String], setting: [String: String])
  /// A line a shell (`-c`, `-lc`) or `env -S` runs, which no word here splits as the shell would.
  case command(String)
}

/// Each thing the words start: the program past `env` and its options, `xcrun` and a shell given a script; a shell's
/// command, and the words after it when the command runs them (`exec "$@"`), which keep what `env` set before the
/// shell.
func started(_ words: [String], setting given: [String: String] = [:]) -> [Started] {
  var at = 0
  var setting = given
  while at < words.count {
    let name = (words[at] as NSString).lastPathComponent
    var next = at + 1
    switch name {
    case "env":
      options: while next < words.count {
        let word = words[next]
        switch word {
        case "--":
          next += 1
          break options
        case "-S", "--split-string":
          return next + 1 < words.count ? [.command(words[next + 1])] : []
        case _ where word.hasPrefix("--split-string="):
          return [.command(String(word.dropFirst("--split-string=".count)))]
        case _ where word.hasPrefix("-S"):
          return [.command(String(word.dropFirst(2)))]
        case "-u", "-C", "-P", "--unset", "--chdir":
          next += 2
        case _ where word.hasPrefix("-"):
          next += 1
        case _ where word.contains("="):
          // a lone `=` or `=value` names no variable: its parts are kept empty, not dropped
          let parts = word.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
          setting[String(parts[0])] = String(parts[1])
          next += 1
        default:
          break options
        }
      }
    case "xcrun":
      options: while next < words.count, words[next].hasPrefix("-") {
        switch words[next] {
        case "-f", "--find", "-l", "--log", "-h", "--help", "--version", "--show-sdk-path",
          "--show-sdk-version", "--show-sdk-platform-path", "--show-sdk-platform-version",
          "--show-sdk-build-version":
          return []
        case "-sdk", "--sdk", "--toolchain":
          next += 2
        case "--":
          next += 1
          break options
        default:
          next += 1
        }
      }
    case "sh", "bash", "zsh", "dash":
      var command = false
      options: while next < words.count {
        let word = words[next]
        switch word {
        case "--":
          next += 1
          break options
        case "-o", "+o", "-O", "+O", "--rcfile", "--init-file":
          next += 2
        case _ where word.hasPrefix("--"):
          next += 1
        case _ where word.hasPrefix("-") || word.hasPrefix("+"):
          command = command || (word.hasPrefix("-") && word.contains("c"))
          // a shell reading its commands from its input (`-s`) starts none of the words after
          if word.hasPrefix("-"), word.contains("s"), !command { return [] }
          next += 1
        default:
          break options
        }
      }
      guard command else { break }
      guard next < words.count else { return [] }
      let line = words[next]
      // the words after the command are $0 and its arguments, which `"$@"` or `$*` runs
      let ran =
        ["$@", "${@}", "$*", "${*}"].contains(where: line.contains) && next + 2 < words.count
        ? started(Array(words[(next + 2)...]), setting: setting) : []
      return [.command(line)] + ran
    default:
      return [.program(name, Array(words[next...]), setting: setting)]
    }
    at = next
  }
  return []
}

/// The names of the programs a shell's line may run: each word's file name, the line split at blanks, quotes and the
/// shell's separators.
func programsNamed(in line: String) -> [String] {
  line.split { $0.isWhitespace || ";&|()'\"`".contains($0) }.map {
    (String($0) as NSString).lastPathComponent
  }
}
