// The files that two programs on one machine share: `onegate`, and `one-gate`, which takes its place. A repository moves
// from the one to the other by itself, so both run on a machine until each has: a gate of the one waits for a gate of the
// other by the same file, one iOS simulator is at work at a time whichever of them asked for it, and a settled simulator,
// some gigabytes of the disk, is kept once and not once for each. So these names stay as `onegate` has them. The version
// after the last repository has moved takes them to ~/.cache/one-gate, and deletes this file's reason with them.

/// The folder under a user's home that holds the files this machine's runs wait for each other by: the gates', the
/// reviews' and the simulators' turn.
package let locksFolderInHome = ".cache/onegate/locks"

/// The folder under a user's home of the files by which a running gate's simulator is told from one left.
let simulatorsFolderInHome = ".cache/onegate/simulators"

/// The folder under a user's home of the settled simulators' files, each named as its simulator.
let settledSimulatorsFolderInHome = ".cache/onegate/simulators-settled"

/// How the name of a settled simulator begins, before its device and its iOS.
let settledSimulatorPrefix = "onegate-settled-"

/// What a line that names one of them holds, whatever it writes for the home before it.
package let wordsOfWhatIsShared =
  [locksFolderInHome, simulatorsFolderInHome, settledSimulatorsFolderInHome].map {
    $0.replacing(".cache/", with: "")
  } + [settledSimulatorPrefix]
