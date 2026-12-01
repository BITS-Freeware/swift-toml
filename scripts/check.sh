#!/bin/sh
# Runs exactly what CI runs. Must pass before every push.
set -eu

cd "$(dirname "$0")/.."

swift build
swift test

# M7: parse-time benchmark (quick mode). Runs in release so the timing is a
# fair comparison against the <100 ms target; a debug build is ~4x slower.
swift build -c release --product toml-bench
.build/release/toml-bench --quick
