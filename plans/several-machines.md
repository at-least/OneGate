# Plan: one machine gives out the gates and the reviews, and the others run what ssh starts on them

## Why

Three kinds of work want the same cores and memory: `test` before a commit, the whole gate on the tip of main, and the
reviews of commits, which build too. Today each decides by itself, by what it sees of the one machine it runs on:

- the background gate looks for other gates, the load and the free memory (`whyBusy` in
  Sources/OneGateBackground/Schedule.swift);
- a reviewer's builds take turns among themselves and wait for a gate (a program of the user's own, outside OneGate);
- `gate test` waits for memory and for the gate's lock, and for nothing else.

None sees another machine, so one is full while another has nothing to do.

## The design

### One machine holds the queue

The machine where the Linux sessions are open is the dispatcher. It alone keeps the list of what waits, what runs and
where, and it alone decides. The others are runners: an account that ssh reaches, with the toolchains and `onegate`
installed. A runner has no schedule, no queue and no list of machines, and asks for nothing.

An earlier form of this plan had every machine take its own work, by a claim pushed to origin. That is for machines of
which none leads. Here the work begins on the machine that leads, so its own file is the one record: nothing is renewed,
goes stale or is read by anyone on origin, and the kinds of work can be put in one order.

### What is given out

| Kind | Where it runs | Order |
|---|---|---|
| `onegate test`, a session waits for it | the machine it was called on, while that has room; stage 3 tries a runner | first |
| `onegate test --all` on the tip of main | a runner of the system, the dispatcher itself where none has room | by how long it has waited |
| another program of the user's, as a review | where its job says | last |

- A job says its system, the memory it begins with, and the program. OneGate knows no reviews: the program that makes
  them asks the same queue for a place, and gives its own command. The turns it keeps today go.
- A machine is given a job when its free memory and its load allow, asked over ssh at that moment by what `whyBusy`
  asks now, less what the dispatcher has just given it and is not yet seen there.
- The runners are words of the command (`--runner <ssh host>`, once for each), as `--watch` is: no machine is named in
  this repository.
- `onegate queue` prints what runs, where and since when, what waits, and why.

### What ssh starts ends with ssh

Tried between Linux and macOS: after the connection was cut, a program that ssh started with no terminal went on
running on the other machine. A gate left so would hold its lock, its memory and its container with nobody to read its
end. So the dispatcher starts `onegate serve -- <program>` there, which is no service: it runs the one program, passes
on its output and exit status, and ends it as a signal does, with its clean-up, once its standard input closes. What
it starts is under the limits the runner's schedule has today (memory, and the idle weight for what nobody waits for).

A cut connection is no failure of the gate: the job goes back to the queue, and the look says so.

### The whole gate on a runner

- The dispatcher fetches main, picks the commit by today's rules, and pushes it over ssh into the runner's clone, at
  the ref `backgroundsMain`. The runner's worktree, its build products and its notes of passes stay as they are now.
- The output comes back through ssh and is kept by the dispatcher, with what is known of each repository. A failure is
  told by it, on the machine where the sessions are.
- A repository is given only to a runner that has a clone of it. One whose gate needs files git ignores has a clone
  only where those files are.

### macOS

The Mac is a runner for the gates of macOS, and holds sessions too, whose `onegate test` runs on it as now. A program
that ssh starts there has no login keychain, and a UI test needs the screen. Whether ssh can start one in the session
of the user who is logged in, through a job of launchd that it starts and waits for, is tried before anything is
built. Where it cannot, the Mac keeps a schedule of its own for macOS, as today, and the dispatcher leaves macOS to it.

### When the dispatcher is off

No whole gate and no review is begun until it is back; a session on the Mac commits by its own `onegate test`. This is
accepted, as the Linux sessions are on the same machine. The Mac's `--watch` tells the user of its silence.

## Stages

Each is committed once `make test` and `make mac` pass. They come after stage 3 of plans/one-gate-binary.md, so that
this is written for `onegate` alone. Until then one Linux machine alone has the schedule of `gate test-main`.

1. **The whole gate over ssh.** `onegate serve`, `--runner`, and the parts of `Background` that touch their own machine
   go through one door, which is this machine or ssh: the worktree, the gate's run and its log, `systems`, `reads`, and
   what makes a machine busy. Tests run a stand-in for ssh: a connection cut in the middle leaves no program, and the
   job is run again; a runner that does not answer is passed over; two jobs begun at once are not both given the room
   of one. First the Mac's question above is tried.
2. **The queue takes jobs of others**, and `onegate queue`. The program that makes the reviews moves to it.
3. **`onegate test` on a runner**, only where it is shown to be quicker for the one who waits. The tree is not
   committed, so it is sent as a commit of its own straight to the runner, never to origin; the pass comes back to the
   records of the checkout. Formatting and the rule checks stay where the files are. Measured first on two
   repositories: a second round after a small change, here and there, with the copy and the runner's own build products.
   Where the runner is slower, the kind stays local, and the queue gives it room by holding the others back.

## What gets worse, and is accepted

- The dispatcher is one machine whose stop stops the whole gates and the reviews.
- Its account can run anything on every runner.
