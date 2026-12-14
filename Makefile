# Every command run on the whole repository. `test` is the gate: the layout, then the tests, on Linux and on a Mac.
.PHONY: test format

export PATH := $(HOME)/.local/share/swiftly/bin:$(PATH)
files = Package.swift Sources Tests

test:
	swift format lint --strict --recursive --parallel $(files)
	swift test

format:
	swift format format --in-place --recursive --parallel $(files)
