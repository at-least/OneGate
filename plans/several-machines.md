# Plan: several machines of one system share the background runs, each taking what it has room for

## Why

`test-main` runs the whole gate on the tip of each repository's main, on one machine for each system. Each machine
decides by what it alone knows (`decision` in Sources/OneGateBackground/Schedule.swift). With a second machine of the
same system in use:

- both run the same commit, as neither reads that the other began or ended it;
- a failure is told to the repository's session twice, as a failed run leaves nothing on origin;
- `--watch` takes one machine, so a third is watched by nobody.

Nothing breaks by it: a pass is the same note pushed twice. So a second machine can be used before this plan is built,
without a schedule of its own.

## What it does not do

It shares the background runs of `gate test --all` alone. `gate test`, run before a commit, stays where it was called:
it is quick by the build products its checkout holds, and what it tests is not pushed yet. A machine is relieved of
that work by moving the sessions that do it. Sending a commit of a branch to a free machine is no part of this plan.

## The design

### A machine takes a run; nobody assigns one

No machine keeps a list of the others or of their load. Each looks at its clones as today, leaves a commit while it is
busy (`whyBusy`), and takes one that nobody has. A machine is added by giving it clones and a schedule, and one that is
off takes nothing. An assigning machine would have to know each other's load at that moment and whether it answers, and
would be one more thing that stops all runs when it stops.

What a machine may run is the clones it has: one whose gate needs files that git ignores is cloned only where they are.

### The claim is a ref on origin

`refs/onegate/runs/<system>/<commit>` points at a commit object of no files, whose message holds a random id of the run
and its state: `running`, or how it ended. It names no machine, as a public repository's refs are read by anyone.

- **Take:** a push that origin accepts only where the ref is absent (`--force-with-lease=<ref>:`). Of two machines one is
  accepted. Tried with git 2.47 against a bare repository: the second is rejected as `stale info`; but a push of the
  *same* object ends with 0 as up to date, so the random id is what makes one of two win.
- **Renew:** while the run goes on, the claim is replaced every 5 minutes by one of the same id, on the condition that
  the ref still holds the last one.
- **Take over:** a machine that has seen the same object for 30 minutes by its own clock replaces it, on the condition
  that the ref still holds that object. No time is compared between two machines' clocks.
- **Lost:** a run whose renewal is refused, as the ref holds another's claim, goes on to its end. A pass it notes is
  true. It tells no failure, as the run that holds the claim does.
- **Unreachable:** a renewal origin did not answer is tried again at the next, and the run goes on.
- **Release:** a run that gave way, or was ended by a signal, deletes its claim, so that another machine takes the commit
  at its next look.

It is no git note: a push of notes that meets another's is fetched and tried again, so both would be accepted.

### How a run ended is read by every machine

- **Passed:** the note of `--note`, as now. Before it takes a commit, a machine reads `refs/notes/gate/<system>`, and
  leaves one that has the note. The claim is deleted once the note is on origin; while the note could not be pushed the
  claim says `passed, not noted`, and the machine that ran it tries the note again, as now.
- **Failed, or passed only at the second run:** the claim stays and says so, with the key of what failed and when its
  session was told. Another machine leaves the commit, and tells the same failure of a later commit only once
  `toldAgainAfter` has gone by, which is today read from the machine's own file.
- **The last full pass**, from which a message lists the commits, is the newest of main's commits with the note, as it
  is for GitHub's runs.
- **Clean-up:** the machine that notes a pass deletes the refs of its system whose run has ended and whose commit comes
  before the one that passed.

The order of `decision`: already noted, already ended, claimed by a run that is renewed, then today's rules. A commit
that waited for `longestWait` is run by a busy machine as now, but never beside a live claim.

Origin out of reach when a claim is to be taken: the repository is not run, and the look says so, as a fetch that fails
does today.

### What one machine alone does

- The telling of GitHub's runs, by `--ci` on one machine, as now.
- `reads` of a repository that GitHub runs, which each Linux machine would judge: the machine whose `--ci` names it.
  For the others it is the machine whose run passed, as now.

### `--watch` may be given more than once

Each machine watched has its own file of what is known of it. With three machines, each is watched by one other at
least.

### `--tell` from a machine that holds no session

OneGate runs the program given and needs no change: on a machine where no session is open, the program is one that
passes the text to the machine where they are. A text that reaches nobody goes to the user after `alertAfter`, as now.

## Stages

Each is committed once `make test` and `make mac` pass.

1. **The claim and what is read of it.** `decision` is given the state of the claim and of the note as values. Tests on a
   bare repository as origin: the second of two machines is let in after the first claimed and before it ran; a claim
   renewed is not taken over, one no longer renewed is; a run that gave way or was ended by a signal leaves no claim; a
   failure one machine told is not told by the other; a lost claim tells nothing.
2. **`--watch` more than once, and `reads` by `--ci`.**
3. **Tried on GitHub**, as a bare repository is not: that it takes refs outside `refs/heads` and `refs/tags`, starts no
   workflow by them, and refuses the second of two claims.
4. **A version, before the removals of stage 3 of plans/one-gate-binary.md.** The background is one code for
   `gate test-main` and `onegate test-main`, and the repositories have their `Gate/` still when the second machine
   begins, so `gate test-main` needs this too. The version waits for that plan's four trials, as main holds their code.
   All machines of one system take it before the second has a schedule, as an older one reads no claim.

## What gets worse, and is accepted

- A run under way pushes to origin every 5 minutes.
- A machine that loses its power leaves its commit untested for half an hour longer.
- Origin holds refs a person does not see in a list of branches: `git ls-remote origin 'refs/onegate/*'` lists them.
