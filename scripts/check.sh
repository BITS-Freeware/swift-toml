#!/bin/sh
# Runs exactly what CI runs. Must pass before every push.
set -eu

cd "$(dirname "$0")/.."

swift build
swift test
