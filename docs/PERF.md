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

The <100 ms target is specified **for an M-series Mac** (see the M7 roadmap
line and ADR 0003). `--quick` enforces the assertion only on a **local**
Apple Silicon machine. On a CI runner (GitHub Actions sets `GITHUB_ACTIONS`)
and on non-Apple-Silicon platforms it still parses the full 1 MB document as
a smoke test (catching O(n²) regressions and crashes) and reports the
measured time without failing. `macos-latest` is an M-series Mac but a shared
runner whose timing varies widely with load, so the target is not enforced
there either.

## Recorded numbers

| Document | Build | Machine | Median | Min | Max |
|----------|-------|---------|--------|-----|-----|
| 1024 KB (1,048,675 bytes) | release | Apple M6, macOS 27.2.1 (dev) | 65 ms | 64 ms | 71 ms |
| 1024 KB (1,048,675 bytes) | release | macos-latest (M1, CI) | 218 ms / 335 ms | — | — |
| 1024 KB (1,048,675 bytes) | release | ubuntu-latest (2-core x86, CI) | 304 ms | — | — |

The Apple-Silicon dev row is the canonical measurement against the target. The
CI runner rows are reference only: `macos-latest` is an M-series Mac but a
shared runner, so its timing varies widely with load (218 ms vs 335 ms across
two runs of the identical parser) and the target is not enforced there (ADR
0003). `ubuntu-latest` is not an M-series Mac, so the target does not apply.

The quick-mode gate enforces the target on a local Apple Silicon machine and
reports (without failing) on CI runners and non-Apple-Silicon platforms, per
ADR 0003.

## Notes

- The parser is a single recursive-descent pass over a token stream; there is
  no backtracking and no O(n²) tree reconstruction. The dominant cost is the
  lexer (one pass over the scalar buffer) plus per-key table lookups.
- If a future change pushes the median above ~80 ms, investigate the lexer
  first (it is the longest-running stage) before touching the parser.
