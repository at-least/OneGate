.PHONY: build test format mac

# a shell of no login may lack swiftly's folder; one swiftly started already put its toolchain first, and its proxy would
# refuse to start again inside it; the redirect has macOS's make 3.81 run the line in a shell, as with no character of
# the shell's it starts `command` as a program, found on no short PATH
export PATH := $(if $(shell command -v swift 2>/dev/null),$(PATH),$(HOME)/.local/share/swiftly/bin:$(PATH))

# the program the gate is run by is the one this checkout builds; on Linux a whole run copies it into a container, which
# has none of Swift's libraries, and only the native build system links them all into it
static := $(if $(filter Linux,$(shell uname -s)),--static-swift-stdlib)
# it is built in a scratch folder of its own, as a pass is recorded for the program that gave it, by its bytes: the gate's
# own check "build" is a swift build of the package by the default build system, which points .build/debug at the
# program it builds there
scratch := .build/program
one-gate := $(CURDIR)/$(scratch)/debug/one-gate

build:
	swift build --quiet --build-system native --scratch-path $(scratch) $(static) --product one-gate

# what no run of the program itself can hold first, then the whole gate by it; its git has none of the user's settings and
# makes up no name, as that of the steps unit and acceptance in one-gate.json, whose words a test holds these to
test: build
	ONE_GATE="$(one-gate)" GIT_CONFIG_COUNT=1 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_KEY_0=user.useConfigOnly GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_VALUE_0=true swift test --package-path MachineTests
	"$(one-gate)" test --all

format: build
	"$(one-gate)" format

# a copy kept with its build, so the next run builds what changed; a space in the folder's path is a hyphen there too, so
# the path is one word in each command below
empty :=
copy = .cache/one-gate-gate/$(shell hostname -s)$(subst $(empty) ,-,$(subst /,-,$(CURDIR)))
# the passes the Mac recorded, and the files kept for them, stay in the copy's .git, where this machine's have no place:
# without them the command that make test there gives for the note would run every step again; and so do the files by which
# a run there holds the copy, as another that came once they were deleted would work in it beside that one
kept := --exclude=/.git/gate-records --exclude=/.git/gate-shipped --exclude=/.git/gate-run.*
# this repository is public, so the Mac's name is the environment's to give
mac:
	@test -n "$(ONE_GATE_MAC)" || { echo "make mac: ONE_GATE_MAC is not set, which names the Mac as ssh takes it: run ONE_GATE_MAC=<the Mac's ssh name> make mac" >&2; exit 1; }
	@test -d .git || { echo "make mac: .git here is no folder, so the Mac's copy would be no repository (a worktree's .git is a file naming a folder of this machine): run make mac in a checkout whose .git is a folder, as git worktree list names the main one first" >&2; exit 1; }
	ssh "$(ONE_GATE_MAC)" "mkdir -p $(copy)"
	rsync -a --delete --exclude .build $(kept) ./ $(ONE_GATE_MAC):$(copy)/
	ssh "$(ONE_GATE_MAC)" "cd $(copy) && make test"
	@echo 'make mac: passed. The paths and commands above are those of $(ONE_GATE_MAC), in its folder ~/$(copy): one is run from here as ssh "$(ONE_GATE_MAC)" "cd $(copy) && …"; a commit made here since is in it only after the next make mac'
