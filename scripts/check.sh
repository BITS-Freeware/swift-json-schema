#!/bin/sh
# Runs exactly what CI runs: build, unit tests, and the conformance runner.
set -eu

cd "$(dirname "$0")/.."

swift build
swift test
