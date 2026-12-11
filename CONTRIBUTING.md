# Contributing

This guide covers the development loop, testing conventions, the amalgamator
architecture, the release process, and the commit and PR rules CI enforces.

> User documentation ([`README.md`](README.md), `docs/`) is German. This guide,
> the ADRs, code comments and commit messages are English.

---

## Code of conduct

This project has adopted the Contributor Covenant v2.1 — see
[`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md). In short: be respectful, discuss
code, not people, assume good intent. If you find a security issue, do not
open a public issue — follow the disclosure path in
[`SECURITY.md`](SECURITY.md). Project roles and decision-making are
documented in [`GOVERNANCE.md`](GOVERNANCE.md).

---

## Development loop

### Prerequisites

- **macOS** or Linux with Lua 5.4 (CI runs 5.4.9). On macOS:
  ```bash
  brew install lua@5.4 luarocks
  ```
- The development dependencies, installed from the pinned manifest rather
  than by name, so you get the versions CI uses:
  ```bash
  luarocks install --only-deps moneymoney-paypal-pos-extension-dev-1.rockspec
  ```
  [`moneymoney-paypal-pos-extension-dev-1.rockspec`](moneymoney-paypal-pos-extension-dev-1.rockspec)
  is a dev-only manifest — the shipped artifact has no runtime dependencies.
  It pins `busted`, `luacheck`, `luacov` and `dkjson` exactly, and
  [`luarocks.lock`](luarocks.lock) freezes their transitive rocks; LuaRocks
  reads the lock from the working directory. Change a pin in the rockspec
  in a PR and regenerate the lock as described in the rockspec header; do
  not hand-install newer rocks. LuaRocks is not covered by Dependabot, so
  [`.github/workflows/lua-toolchain-audit.yml`](.github/workflows/lua-toolchain-audit.yml)
  checks the locked set against luarocks.org weekly and files an issue when
  it drifts.
- `gpg` and a GPG key whose UID carries your committer email, uploaded to
  GitHub so your signed commits show as verified.

### Source layout

```
src/                  one concern per file; the amalgamator concatenates these
  webbanking_header.lua   WebBanking{...} registration + the predeclared M_* tables
  log.lua                 M_log + SEC-01 redactor
  i18n.lua                German (and English fallback) strings
  errors.lua / model.lua / http.lua / auth.lua / pagination.lua /
  purchases.lua / finance.lua / mapping.lua / update.lua
  entry.lua               MoneyMoney callbacks (top-level globals)
tools/
  build.lua             pure-Lua amalgamator (see ADR-0001)
  manifest.txt          ordered module list — DO NOT edit lightly
  lua_strip.lua         lexer shared by the build gate and check_artifact.lua
  check_artifact.lua    egress / D-79 / SHA-pin gates (run by CI and release)
  probe.lua, probe-finance.sh      sandbox and API probes (ADR-0003)
  setup-branch-protection.sh       one-time admin
  setup-repo-metadata.sh           one-time admin
spec/                 busted specs; each module has at least one, plus
                      cross-cutting specs (idempotency, redaction, ...)
  fixtures/             JSON fixtures recorded from real / sandbox responses
  helpers/mm_mocks.lua  Connection() / JSON() / LocalStorage / MM.* mocks
docs/                 user docs (German, published with mkdocs)
docs/adr/             MADR-format Architecture Decision Records
luarocks.lock         frozen dev toolchain (generated, not edited)
.planning/            phase plans, research, context — read-only during impl
```

### Test loop

```bash
# Single spec (fastest feedback)
busted spec/log_redaction_spec.lua

# Full suite with coverage (.busted enables coverage by default)
busted spec/

# Static analysis
luacheck .

# Amalgamate, reproducible-build check, artifact gates
lua tools/build.lua
lua tools/build.lua --verify    # builds twice, asserts identical SHA-256
lua tools/check_artifact.lua dist/paypal-pos.lua    # egress allowlist + D-79
```

The specs run against the amalgamated `dist/paypal-pos.lua`; every spec file
builds it in its preamble, so `lua tools/build.lua` is not a prerequisite for
`busted`. `--verify` compares two builds of the same sources; it guards the
amalgamator against non-determinism and does not compare against a released
file.

To build the user docs locally:
`pip install --require-hashes --no-deps -r requirements/docs.txt && mkdocs build --strict`
(the same commands CI runs).

### Pre-commit checklist

Before pushing, verify each of the following:

- [ ] `busted spec/` green (0 failures, 0 errors).
- [ ] `luacheck .` clean (0 warnings, 0 errors).
- [ ] `lua tools/build.lua --verify` prints `OK: reproducible (sha256: ...)`.
- [ ] `lua tools/check_artifact.lua dist/paypal-pos.lua` passes.
- [ ] Commit message follows [Conventional Commits](https://www.conventionalcommits.org).
- [ ] Commit is GPG-signed and signed off: `git commit -S -s -m "..."` (or set
      `git config commit.gpgsign true` once and add `-s` each time).
- [ ] No AI authorship attribution in commit messages or staged files.
      Specifically: do not include `Co-Authored-By` trailers naming AI
      assistants, do not include "Generated with" attributions, and do not
      include robot emojis as authorship markers. A CI gate scans the
      working tree for these patterns (see `.github/workflows/ci.yml` →
      "No-AI-attribution gate") and fails the workflow on any match.

### What CI enforces

- **Triggers.** `ci.yml` and `sast.yml` run on pull requests and on pushes to
  `main` (a PR commit runs once, not twice); `commit-lint.yml` runs on pull
  requests. A newer push to the same PR cancels the superseded run. Every
  job has a timeout.
- **`ci.yml`, job "Lint + tests + reproducible build"** (Lua 5.4.9, toolchain
  from rockspec + lock): `luacheck .`; `busted --coverage spec/` with an
  **85 % line-coverage threshold**; build and `--verify`; the `DEBUG = false`
  gate; `tools/check_artifact.lua` for the egress allowlist and the D-79
  print/io gate; the No-AI-attribution gate; the SHA-pin check for every
  `uses:` in `.github/workflows/`. `release.yml` repeats the build, test and
  artifact gates before publishing.
- **Secret scan and SAST.** gitleaks on every PR and push to `main`; Semgrep
  (`p/security-audit`, `p/secrets`) on every PR and push to `main`.
- **`commit-lint.yml`.** (1) The **PR title** is a Conventional Commit; the
  repository squash-merges, so for a multi-commit PR the title becomes the
  subject on `main`. (2) Every non-merge commit subject is a Conventional
  Commit. (3) Every non-merge commit by a human author carries a
  `Signed-off-by:` trailer (DCO); bot authors are exempt. If (3) fails, run
  `git commit --amend -s --no-edit` or `git rebase --signoff origin/main`,
  then `git push --force-with-lease`.
- **Docs.** `docs.yml` builds the mkdocs site with `--strict` on pull requests
  and deploys it from `main`.
- **Branch protection on `main`** requires the four checks `Lint + tests +
  reproducible build`, `gitleaks secret scan`, `Commit-message lint` and
  `Semgrep SAST`, signed commits, a linear history and an up-to-date branch.

---

## Coding style

This is the project's identified coding style (OpenSSF Best Practices
`coding_standards` / `coding_standards_enforced`):

- **2-space indentation**, no tabs.
- **snake_case** for locals, functions and table fields; the `M_*` prefix is
  reserved exclusively for the cross-module tables predeclared in
  `src/webbanking_header.lua` (`M_log`, `M_auth`, `M_http`, `M_mapping`, …) —
  never use it for anything else.
- **One file, one concern.** Each `src/*.lua` module owns a single
  responsibility (see the source-layout table above); do not fold unrelated
  logic into an existing module to avoid adding a file.
- **No cross-module `require()`.** The amalgamator resolves module
  boundaries at build time via the `M_*` globals (ADR-0001) — a sibling
  module is always referenced through its `M_*` table, never captured as a
  local across files.
- **No `require`, `dofile`, `loadfile`, `load`, `io`, `debug`, `package`,
  `_G`/`_ENV`, `os.*` other than `os.time`/`os.date`, and no `DEBUG = true`
  in `src/*.lua`.** MoneyMoney does not block these globals; luacheck (the
  `mm_sandbox` std in `.luacheckrc`) and the build's H8 / SEC gates reject
  them as a code-discipline rule (ADR-0003).
- **Every `print()` goes through `M_log`.** Direct `print()` calls bypass
  the SEC-01 redactor and can leak a token into MoneyMoney's log; the sole
  exception is `M_log`'s own emission point, marked with the
  `-- D-79-allowed: M_log emission point` sentinel.

**Enforcement:** [`luacheck`](https://github.com/lunarmodules/luacheck)
runs against the ruleset in [`.luacheckrc`](.luacheckrc) (`std =
"lua54+busted"`, the restricted `mm_sandbox` std for `src/**`, an explicit
`read_globals` allowlist for every MoneyMoney built-in, and an explicit
`globals` list for the top-level callbacks and module tables). It is part of
the required status check `Lint + tests + reproducible build`
(`.github/workflows/ci.yml`) on every pull request — a PR with any luacheck
warning cannot merge. Rules luacheck cannot express (the `M_*` prefix
convention, the `print()`-via-`M_log` rule) are enforced by the amalgamator's
build gates (`tools/build.lua`), by `tools/check_artifact.lua` and by review
against this document.

---

## Testing conventions

### Test policy (binding)

This is the project's formal test policy (OpenSSF Best Practices
`test_policy_mandated` / `tests_documented_added` / `regression_tests_added50`):

1. **New functionality MUST ship with automated tests.** Any PR adding major
   new functionality is rejected unless it includes busted specs exercising
   the new behaviour (at least one `spec/<module>*_spec.lua` per
   `src/<module>.lua`).
2. **Bug fixes MUST include a regression test** that fails before the fix and
   passes after it (the RED → GREEN discipline below makes this auditable in
   the commit history).
3. **Coverage is enforced, not aspirational.** CI fails the build below
   **85 % line coverage** (luacov, `ci.yml`) — above the 80 % the
   OpenSSF Silver tier requires.

- **TDD: RED → GREEN.** Write the failing spec first (commit type `test:`),
  then the implementation that makes it pass (commit type `feat:` or `fix:`).
  Each RED commit must show a failing test in `busted` output; each GREEN
  commit must show the test transitioning to passing.
- **mm_mocks.lua is the only mock boundary.** Tests stub MoneyMoney's globals
  (`Connection`, `JSON`, `LocalStorage`, `MM`, `WebBanking`, account types,
  `MM.sleep`) inside `spec/helpers/mm_mocks.lua`. Do not introduce ad hoc
  module-level monkey patches in individual spec files — keep the mock surface
  in one auditable place.
- **Fixtures under `spec/fixtures/`.** Record realistic JSON responses from the
  Zettle sandbox (NEVER production) and commit them. Tests load fixtures via a
  helper rather than embedding multi-line JSON literally.
- **Negative-path coverage matters.** Every error path returning a localized
  error string must have a spec asserting the exact string — that lock-in is
  the contract with the user (see ADR-0008).

---

## Architecture

### Amalgamator (ADR-0001)

The shipped artifact is a single `dist/paypal-pos.lua` file (MoneyMoney loads
one file per extension). `tools/build.lua` reads `tools/manifest.txt` to
determine module order, concatenates each `src/*.lua` module wrapped in a
`do … end` block (with a `-- === MODULE: <name> ===` banner), and emits
`src/webbanking_header.lua` verbatim at the top + `src/entry.lua` verbatim at
the bottom (MoneyMoney requires the registration table and the callback
functions at top scope).

Cross-module references go through the predeclared `M_*` global tables in
`src/webbanking_header.lua`; `require` of a sibling is banned (ADR-0003).

The build is deterministic: the same sources and the same tag produce a
byte-identical artifact. The version comes from `$GITHUB_REF_NAME`, else from
an exact-match `git describe`, else the build is a marked dev build (version
`0.00`, `VERSION_TAG = "DEV"`). See `docs/adr/0001-amalgamator-design.md` for
the rationale.

### Error pattern (ADR-0008)

Every MoneyMoney callback (`InitializeSession2`, `ListAccounts`,
`RefreshAccount`, `EndSession`) returns either `nil` / a success value (per
the WebBanking API contract) or a **localized German error string** via
`M_i18n.t("error.<key>")`. No `error()` may escape a callback; there is no
`pcall` firewall at the callback boundary, so specs assert the error strings.
See `docs/adr/0008-string-return-error-pattern.md`.

### Logging (SEC-01)

Use `M_log.info / warn / error` — never `print()` directly. `M_log` runs every
emission through the SEC-01 redactor, which strips JWT-shaped tokens, `Bearer`
values and the `assertion`/`access_token` fields before the line reaches
MoneyMoney's log. The single legitimate raw `print` (M_log's emission point
in `src/log.lua`) carries the sentinel
`-- D-79-allowed: M_log emission point`; `tools/check_artifact.lua --d79`
fails CI and the release if any other `print` or `io` appears in the
artifact. Never log an access token or API key.

---

## Release process

### Cutting a release (maintainer)

```bash
# 1. Update CHANGELOG.md — move [Unreleased] entries under a new [X.Y.Z] header
#    with today's date, and update the compare links at the bottom.
$EDITOR CHANGELOG.md

# 2. Commit on main via PR (branch protection requires PR + green CI).
#    The PR title must be a Conventional Commit (there is no `release` type).
git checkout -b release/vX.Y.Z
git add CHANGELOG.md
git commit -S -s -m "docs(release): cut vX.Y.Z"
gh pr create --base main --title "chore(release): vX.Y.Z" --body "$(cat <<EOF
Cuts CHANGELOG entry for vX.Y.Z. Tag will be pushed after merge.
EOF
)"
# … review, merge …

# 3. Once the PR is merged, sign-tag the commit on main. release.yml fails
#    unless the tagged commit is on main.
git checkout main && git pull
git tag -s vX.Y.Z -m "Release vX.Y.Z

$(awk "/^## \\[X.Y.Z\\]/{flag=1;next} /^## \\[/{flag=0} flag" CHANGELOG.md)"
git push origin vX.Y.Z

# 4. .github/workflows/release.yml fires automatically:
#    - Job 1 verifies the tag signature against the maintainer fingerprint,
#      that the tag still points at the triggering commit, and that this
#      commit is an ancestor of origin/main.
#    - Job 2 lints, tests (85 % threshold), builds with the version taken from
#      the tag, runs --verify and the DEBUG / artifact gates, computes SHA256.
#    - Job 3 attests build provenance for paypal-pos.lua (v1.0.2 and later)
#      and publishes the GitHub Release with paypal-pos.lua + .sha256. The
#      release notes are the tag annotation, or the CHANGELOG section when
#      the annotation is empty.

# 5. Check the result, including the attestation:
gh attestation verify paypal-pos.lua -R yves-vogl/moneymoney-paypal-pos-extension
```

### First-time setup (maintainer)

These three one-liners are run once after the initial repo setup or after
rotating the maintainer GPG key. They are documented in
`tools/setup-branch-protection.sh` and `tools/setup-repo-metadata.sh`.

```bash
# Upload the maintainer's public key as a workflow secret (release.yml uses it
# to verify the signed tag). Public key only — never the private key.
gpg --armor --export FDE07046A6178E89ADB57FD3DE300C53D8E18642 \
  | gh secret set MAINTAINER_GPG_PUBKEY

# Apply branch protection to main (requires PAT with Administration: write).
# Script degrades gracefully — prints the manual UI steps if scope is missing.
bash tools/setup-branch-protection.sh

# Set the repo description + 7 topics (idempotent; uses PUT for exact-set).
bash tools/setup-repo-metadata.sh
```

### Dry-running a release

Push a `vX.Y.Z-rc.N` tag first; `release.yml` publishes it as a GitHub
prerelease (`prerelease: ${{ contains(github.ref_name, '-rc.') }}`). Verify
that `paypal-pos.lua` + `paypal-pos.lua.sha256` attach before pushing the
stable tag. The same checks apply as for a stable tag, so the rc tag must
point at a commit that is already on `main`:

```bash
git tag -s vX.Y.Z-rc.1 -m "Release vX.Y.Z-rc.1 (dry run)"
git push origin vX.Y.Z-rc.1
# … inspect the prerelease on GitHub …
# … then later …
git tag -s vX.Y.Z -m "Release vX.Y.Z"
git push origin vX.Y.Z
```

---

## Commit conventions

This repository enforces [Conventional Commits 1.0.0](https://www.conventionalcommits.org)
on every commit subject and on the PR title. Allowed type prefixes:

```
feat | fix | docs | test | refactor | chore | ci | build | perf | style | revert
```

Optional scope in parentheses and `!` for a breaking change:
`feat(auth)!: ...`. `commit-lint.yml` checks the PR title and every
non-merge commit in the PR's range; any other prefix (`release:`, `wip:`)
fails. The repository squash-merges, so the PR title becomes the commit
subject on `main` for a multi-commit PR.

Examples:

```
feat(auth): JWT-bearer assertion-grant flow
fix(http): handle 429 Retry-After across pagination cursor
docs(adr): backfill ADR-0007 no-TLS-pinning rationale
chore(release): v1.2.3
```

All commits and tags MUST be GPG-signed. Branch protection on `main`
requires signed commits (squash merges are signed by GitHub); release tags
are verified by `release.yml` against the maintainer fingerprint.

---

## Developer Certificate of Origin (DCO)

Contributions are accepted under the
[Developer Certificate of Origin v1.1](https://developercertificate.org/).
By adding a `Signed-off-by` trailer you certify that you have the right to
submit the contribution under this repository's MIT license.

Every commit MUST carry a sign-off trailer matching the commit's author:

```
Signed-off-by: Your Name <your.email@example.org>
```

`git commit -s` adds it automatically. `commit-lint.yml` fails the PR when a
non-merge commit by a human author has no `Signed-off-by` trailer; bot
commits (Dependabot, github-actions) are exempt. There is no CLA — the DCO
sign-off is the project's sole contribution-licensing mechanism.

---

## ADRs

Architectural decisions are recorded as MADR-format documents under
[`docs/adr/`](docs/adr/), numbered sequentially (`NNNN-short-title.md`).
The ADRs are not part of the published docs site.

If your contribution locks in a new architectural choice — anything that
constrains future PRs (e.g. a new module boundary, a new ERR-`*` invariant,
a new dependency, a new file under `src/`) — open a new ADR alongside the
implementing commits. Use ADR-0001 as the section-shape template
(`Status / Date / Deciders / Context / Decision / Alternatives considered /
Consequences`).

An ADR is a record: do not rewrite it when the code moves on. Add a dated
`## Amendment` section that states what the code does now, and point the
superseded passage at it.

---

Questions? Open a [Discussion](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/discussions).
