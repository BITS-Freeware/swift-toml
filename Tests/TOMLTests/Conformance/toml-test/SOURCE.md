# Vendored conformance data

Source: https://github.com/toml-lang/toml-test
Upstream commit: 96fd088448ec0f4d9f061c730ed7854399c46faf (main branch, 2026-11-30)
License: MIT (see upstream LICENSE; `NOTICE` in this directory records it)

This directory contains the TOML 1.0.0 conformance cases from the upstream
`tests/` tree, selected by the upstream manifest `tests/files-toml-1.0.0`
(vendored here as `FILES-1.0.0`):

- `valid/` — 208 `.toml` files, each with a `.json` file holding the expected
  tagged-JSON output of a correct decoder.
- `invalid/` — 509 `.toml` files that a correct decoder must reject.
- `FILES-1.0.0` — the manifest listing every file above, one per line,
  relative to this directory.

Files for TOML 1.1.0 only (present in the upstream `tests/` tree but not in
the 1.0.0 manifest) are not vendored.

To update from upstream: re-copy the files listed in the new manifest and
record the new commit here.
