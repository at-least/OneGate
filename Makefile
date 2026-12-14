.PHONY: test format acceptance mac

export PATH := $(HOME)/.local/share/swiftly/bin:$(PATH)

test:
	swift run --quiet onegate-standard check
	@! grep -rn '@testable' Tests/OneGateAcceptance || { echo "Tests/OneGateAcceptance tests what a gate sees, OneGate's public names alone: move a test that needs @testable to Tests/OneGateTests" >&2; exit 1; }
	swift test

acceptance:
	swift test --filter OneGateAcceptance

format:
	swift run --quiet onegate-standard format

# a copy kept with its build, so the next run builds what changed
copy = .cache/onegate-gate/$(shell hostname -s)$(subst /,-,$(CURDIR))
mac:
	ssh mini "mkdir -p $(copy)"
	rsync -a --delete --exclude .build ./ mini:$(copy)/
	ssh mini "cd $(copy) && make test"
