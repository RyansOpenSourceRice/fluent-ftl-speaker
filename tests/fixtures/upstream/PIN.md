# PIN — upstream Fluent fixtures

Upstream: `https://github.com/projectfluent/fluent`
Pinned ref: `3dbb402ed5af6b64f5c09faeb067acff127a0f34` (`main` as of
2026-01-02; no newer fixture-affecting tag — latest release tag at pin
time is `v1.0.0`, but the vendored `../*.ftl` files are byte-identical
to this `main` commit, so `main` is pinned for `.ftl`/`.json`
consistency).
Scope: `test/fixtures/*.json` (39 files) copied verbatim to
`tests/fixtures/upstream/`. The sibling `../*.ftl` files were vendored
in M1a from the same upstream state (verified byte-identical at pin
time). Grammar reference: `spec/fluent.ebnf` at the same commit
(not vendored; cited from upstream).

Integrity: `SHA256SUMS` covers every vendored file; re-verify with
`sha256sum -c SHA256SUMS`. Re-pin by re-copying from a fresh clone at
a new upstream commit and updating this file (the `.ftl`/`.json` pair
must move together).
