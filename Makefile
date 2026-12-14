# Every command run on the whole repository. `test` is the gate: the layout, then the tests, on Linux and on a Mac.
.PHONY: test format acceptance

export PATH := $(HOME)/.local/share/swiftly/bin:$(PATH)
files = Package.swift Sources Tests

test:
	swift format lint --strict --recursive --parallel $(files)
	@! grep -rn '@testable' Tests/OneGateAcceptance || { echo "Tests/OneGateAcceptance tests what a gate sees, OneGate's public names alone: move a test that needs @testable to Tests/OneGateTests" >&2; exit 1; }
	swift test

# the acceptance tests alone
acceptance:
	swift test --filter OneGateAcceptance

format:
	swift format format --in-place --recursive --parallel $(files)
