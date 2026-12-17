.PHONY: test format mac

# a shell of no login may lack swiftly's folder; one swiftly started already put its toolchain first, and its proxy would
# refuse to start again inside it; the redirect has macOS's make 3.81 run the line in a shell, as with no character of
# the shell's it starts `command` as a program, found on no short PATH
export PATH := $(if $(shell command -v swift 2>/dev/null),$(PATH),$(HOME)/.local/share/swiftly/bin:$(PATH))

test:
	swift run --quiet onegate-standard check
	@! grep -rn '@testable' Tests/OneGateAcceptance || { echo "Tests/OneGateAcceptance tests what a gate sees, OneGate's public names alone: move a test that needs @testable to Tests/OneGateTests" >&2; exit 1; }
	swift test

format:
	swift run --quiet onegate-standard format

# a copy kept with its build, so the next run builds what changed; a space in the folder's path is a hyphen there too, so
# the path is one word in each command below
empty :=
copy = .cache/onegate-gate/$(shell hostname -s)$(subst $(empty) ,-,$(subst /,-,$(CURDIR)))
mac:
	@test -d .git || { echo "make mac: .git here is no folder, so the mini's copy would be no repository (a worktree's .git is a file naming a folder of this machine): run make mac in a checkout whose .git is a folder, as git worktree list names the main one first" >&2; exit 1; }
	ssh mini "mkdir -p $(copy)"
	rsync -a --delete --exclude .build ./ mini:$(copy)/
	ssh mini "cd $(copy) && make test"
