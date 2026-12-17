import Foundation
import OneGate

// the commit-review hook's check of one commit's message, installed apart from any repository's pin, as it needs git
// and gh alone and no Gate/: so a repository with none, OneGate's own among them, is checked too
exit(privateNamesMain(Array(CommandLine.arguments.dropFirst()), say: say))
