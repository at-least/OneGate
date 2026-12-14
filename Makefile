.PHONY: test format acceptance mac

export PATH := $(HOME)/.local/share/swiftly/bin:$(PATH)
files = Package.swift Sources Tests

test:
	swift format lint --strict --recursive --parallel $(files)
	@! grep -rn '@testable' Tests/OneGateAcceptance || { echo "Tests/OneGateAcceptance tests what a gate sees, OneGate's public names alone: move a test that needs @testable to Tests/OneGateTests" >&2; exit 1; }
	swift test

acceptance:
	swift test --filter OneGateAcceptance

format:
	swift format format --in-place --recursive --parallel $(files)

# a copy kept with its build, so the next run builds what changed
copy = .cache/onegate-gate/$(shell hostname -s)$(subst /,-,$(CURDIR))
mac:
	ssh mini "mkdir -p $(copy)"
	rsync -a --delete --exclude .build --exclude .git ./ mini:$(copy)/
	ssh mini "cd $(copy) && make test"
