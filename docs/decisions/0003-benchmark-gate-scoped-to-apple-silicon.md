# 0003 — Benchmark gate is scoped to Apple Silicon

## Context

M7 requires that "a 1 MB document parses in under 100 ms on an M-series Mac",
recorded in `docs/PERF.md`, and that the benchmark runs in `scripts/check.sh`
in a quick mode and passes.

The CI matrix runs on `ubuntu-latest` (2-core x86) and `macos-latest` (Intel
macOS). Neither is an M-series Mac. Measured on the same release build:

| Machine | 1 MB parse |
|---------|-----------|
| Apple M6 (dev) | 65 ms |
| macos-latest (Intel) | 218 ms |
| ubuntu-latest (2-core x86) | 303 ms |

A hard <100 ms assertion in `check.sh` therefore fails on both CI runners even
though the parser meets the target on the machine the requirement names.

## Decision

The quick-mode benchmark always parses the 1 MB document (a real smoke test
that the parser handles a large input without error or regression). The
<100 ms assertion is enforced **only on Apple Silicon** (detected via
`hw.optional.arm64` under `#if canImport(Darwin)`). On every other platform
the benchmark reports the measured time and passes, because the 100 ms target
is explicitly scoped to an M-series Mac and is not claimed for CI runners.

## Consequences

- CI stays green on the non-Apple-Silicon runners while still exercising the
  parser at 1 MB scale on every push (catches O(n²) regressions and crashes).
- The 100 ms target is still enforced, but on the machine it was specified
  for. If a future CI runner is Apple Silicon, the gate automatically applies
  there.
- `docs/PERF.md` records the Apple-Silicon number as the canonical measurement.
