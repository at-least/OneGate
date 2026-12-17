.PHONY: test format mac

# a shell of no login may lack swiftly's folder; one swiftly started already put its toolchain first, and its proxy would
# refuse to start again inside it
export PATH := $(if $(shell command -v swift),$(PATH),$(HOME)/.local/share/swiftly/bin:$(PATH))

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
	@test -d .git || { echo "make mac: .git here is a worktree's file, which names a folder of this machine that the mini's copy lacks, so git fails there: run make mac in the main checkout, $$(git rev-parse --path-format=absolute --git-common-dir | sed 's|/\.git$$||')" >&2; exit 1; }
	ssh mini "mkdir -p $(copy)"
	rsync -a --delete --exclude .build ./ mini:$(copy)/
	ssh mini "cd $(copy) && make test"
