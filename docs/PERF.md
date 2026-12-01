# Performance

M7 gate: parsing a ~1 MB document must take **under 100 ms**.

## How it is measured

`Sources/toml-bench/main.swift` builds a deterministic ~1 MiB document
(fixed seed, so the document is identical on every run) and times `TOML.parse`.

- `toml-bench --quick` — one parse, asserts the <100 ms target. This is what
  `scripts/check.sh` (and therefore CI) runs.
- `toml-bench` — 20 parses, reports the median/min/max. This is the number
  recorded below.

The benchmark always runs in a **release** build. A debug build is ~4× slower
(no optimization), so a debug timing is not a fair comparison against the
target. `check.sh` builds the benchmark with `-c release`.

## Recorded numbers

| Document | Build | Machine | Median | Min | Max |
|----------|-------|---------|--------|-----|-----|
| 1024 KB (1,048,675 bytes) | release | Apple M6, macOS 27.2.1 | 65 ms | 64 ms | 71 ms |

The quick-mode gate passes on the CI runners (ubuntu-latest and
macos-latest) as part of `scripts/check.sh`.

## Notes

- The parser is a single recursive-descent pass over a token stream; there is
  no backtracking and no O(n²) tree reconstruction. The dominant cost is the
  lexer (one pass over the scalar buffer) plus per-key table lookups.
- If a future change pushes the median above ~80 ms, investigate the lexer
  first (it is the longest-running stage) before touching the parser.
