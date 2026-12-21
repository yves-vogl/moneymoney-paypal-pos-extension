# Sicherheits-Policy / Security Policy

> 🇩🇪 Primärsprache: Deutsch · 🇬🇧 English follows below

---

## Unterstützte Versionen

Sicherheits-Fixes werden gegen den `main`-Branch entwickelt und mit dem nächsten Release veröffentlicht. Unterstützt wird ausschließlich das jeweils **neueste Release** — ein Upgrade besteht aus dem Austausch einer einzelnen `.lua`-Datei.

| Version | Unterstützt |
|---------|-------------|
| neuestes Release | ✅ |
| `main` (unveröffentlicht) | ✅ (Fixes landen hier zuerst) |
| ältere Releases | ❌ — bitte aktualisieren |

## Ausgehende Verbindungen / Egress

Die Extension verbindet sich nur mit diesen Hosts:

- `oauth.zettle.com` — OAuth-Token-Exchange
- `purchase.izettle.com` — Karten-Umsätze
- `finance.izettle.com` — Gebühren, Auszahlungen, Salden
- `api.github.com` — **nur wenn Du den Update-Check einschaltest** (siehe unten)

**Update-Check.** Er ist standardmäßig **aus**. Aktiv wird er nur, wenn das zweite Credential-Feld „Update-Check" `ein`, `an`, `on`, `true`, `1`, `ja` oder `yes` enthält (Groß-/Kleinschreibung und umgebende Leerzeichen egal); leer oder jeder andere Wert lässt ihn aus. Ist er an, sendet die Extension höchstens einmal pro 24 Stunden einen unauthentifizierten `GET` auf den `releases/latest`-Endpoint des öffentlichen Repos und liest `tag_name` und `html_url`. Sie überträgt weder API-Key noch Konto- oder Transaktionsdaten; GitHub sieht, wie bei jeder Anfrage, die IP-Adresse. Der Check läuft nach dem Datenabruf, Fehler dabei bleiben unbemerkt, und ein Release-Link wird nur angezeigt, wenn er auf das Repository dieses Projekts zeigt. Auch ein fehlgeschlagener Versuch zählt für das 24-Stunden-Limit.

**Restrisiko.** ADR-0003 (Q8) hält fest, dass `pcall` einen TLS-Zertifikatsfehler von `Connection()` nicht abfängt: MoneyMoney meldet ihn selbst und bricht die laufende Lua-Funktion ab. Scheitert bei aktivem Update-Check die TLS-Verbindung zu `api.github.com` (etwa wegen eines TLS-inspizierenden Proxys), kann das den Abruf abbrechen. Wer den Check nicht einschaltet, ist davon nicht betroffen.

Ein CI-Gate erzwingt die vier Hosts auf jedem Build und Release (`tools/check_artifact.lua --egress`, Details in der Tabelle unten).

## Eine Sicherheitslücke melden

Bitte **nicht** über öffentliche Issues melden, solange die Lücke nicht behoben und ein Patch-Release publiziert ist.

**Bevorzugter Kanal:** GitHub Private Vulnerability Reporting unter
[github.com/yves-vogl/moneymoney-paypal-pos-extension/security/advisories/new](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/security/advisories/new)

**Alternativ per E-Mail:** an `yves.vogl@mac.com`, verschlüsselt mit dem öffentlichen GPG-Schlüssel des Maintainers:

```
Fingerprint: FDE07046 A617 8E89 ADB5 7FD3 DE30 0C53 D8E1 8642
Key-Server : keys.openpgp.org
```

## Was bitte mitsenden

- Betroffene Datei(en) und Commit-SHA, gegen den der Befund gilt
- Reproduktionsschritte (so minimal wie möglich)
- Erwartetes Verhalten vs. beobachtetes Verhalten
- Sicherheits-Impact (Vertraulichkeit / Integrität / Verfügbarkeit) und realistisches Angreifer-Modell
- Falls bekannt: Vorschlag für Mitigation oder Fix

## Reaktionszeit-Erwartung

| Schritt | Zielzeit |
|---------|----------|
| Bestätigung des Eingangs | innerhalb 72 h |
| Erste inhaltliche Einschätzung | innerhalb 7 Tagen |
| Fix-Release | abhängig von Schwere; kritische Lücken werden priorisiert |

Wer eine Lücke verantwortungsvoll meldet, wird im Release-Changelog des Fix-Releases benannt (sofern gewünscht).

## Out of Scope

Folgendes ist **kein** Sicherheitsproblem dieser Extension:

- Schwachstellen in MoneyMoney selbst → bitte direkt an `support@moneymoney.app`
- Schwachstellen in der PayPal-/Zettle-API → bitte über das PayPal Bug-Bounty-Programm
- Probleme mit lokal generierten API-Keys auf der MoneyMoney-Nutzer-Seite
- Selbst gewählte Konfigurationsfehler (z. B. ungeschützte Backups der MoneyMoney-Datenbank)

## Lieferketten-Kontrollen

Aktive Kontrollen:

| Kontrolle | Umsetzung | Referenz |
|-----------|-----------|----------|
| GitHub-Actions auf Commit-SHA gepinnt | Jede `uses:`-Referenz in `.github/workflows/*.yml` ist `owner/repo@<40-stellige SHA>`, per Konvention mit `# vX.Y.Z`-Kommentar. `tools/check_artifact.lua --workflows` (Schritt in `ci.yml`) lehnt alles andere ab; die Repository-Einstellung „SHA-Pinning erforderlich" erzwingt es zusätzlich. Dependabot hebt SHA und Kommentar gemeinsam an, Versions-Updates erst nach 3 Tagen Cooldown (Security-Updates ohne Wartezeit). | SEC-06 |
| Workflow-Token least-privilege | Alle Workflows deklarieren auf oberster Ebene nur Lesezugriff (`permissions: read-all` oder `contents: read`); Schreibrechte sind job-lokal. Der Standard-Token des Repositories ist read-only. | SEC-07 |
| Semgrep SAST | `p/security-audit` + `p/secrets` laufen auf jedem PR und jedem Push auf `main`; Findings lassen den Workflow fehlschlagen (`--error`), SARIF geht ins Code-Scanning. Die Semgrep-Version ist über `requirements/sast.txt` gepinnt (Hashes), der Inhalt der Registry-Regelsätze nicht: Ein Finding kann ohne Änderung im Repository neu auftauchen oder verschwinden (siehe [ADR-0009](docs/adr/0009-openssf-scorecard-stance.md)). | SEC-08 |
| Branch protection auf `main` | PR-Pflicht (0 Pflicht-Reviews, Einzel-Maintainer), signierte Commits, lineare History, Branch muss aktuell sein, Konversationen müssen aufgelöst sein, Force-Push und Löschen blockiert, auch für Admins. **4** Pflicht-Checks: `Lint + tests + reproducible build`, `gitleaks secret scan`, `Commit-message lint`, `Semgrep SAST`. Merges sind nur als Squash erlaubt. | SEC-05 |
| Scorecard | `ossf/scorecard-action` läuft wöchentlich (Cron `0 6 * * 1`), bei Pushes auf `main` und bei Änderungen der Branch-Protection. Pflichtcheck kann „Scorecard analysis" nicht sein: `scorecard.yml` hat keinen `pull_request`-Trigger, der Check würde auf einem PR nie melden und jeden Merge blockieren. Das optionale Secret `SCORECARD_READ_TOKEN` (Fine-grained PAT, nur `Administration:read`) lässt Scorecard die Branch-Protection lesen; ohne es meldet der Branch-Protection-Check `-1` (nicht lesbar). | SEC-05 |
| Gitleaks secret scan | Läuft auf jedem PR und jedem Push auf `main`; `.gitleaks.toml` + `.gitleaksignore` definieren die Erkennung und eine Allowlist geprüfter Falschmeldungen je Fingerprint. | CI-05 |
| Signierte Tags, Release nur von `main` | Ein GPG-signierter Tag (`vX.Y.Z` oder `vX.Y.Z-rc.N`) löst die Release-Pipeline aus. `verify-signed-tag` prüft die Signatur gegen den Maintainer-Fingerabdruck `FDE07046A6178E89ADB57FD3DE300C53D8E18642`, dass der Tag noch auf den auslösenden Commit zeigt und dass dieser Commit auf `main` liegt. Veröffentlicht werden `paypal-pos.lua` und `paypal-pos.lua.sha256`; die Datei selbst trägt keine GPG-Signatur. | BUILD-04, #110 |
| Build-Provenance | Ab v1.0.2 attestiert der Release-Workflow `paypal-pos.lua` mit `actions/attest-build-provenance`. Prüfung: `gh attestation verify paypal-pos.lua -R yves-vogl/moneymoney-paypal-pos-extension` (siehe [Installation](docs/installation.md)). Die `.sha256`-Datei erkennt nur Übertragungsfehler. | #110 |
| Reproduzierbarer Build | `lua tools/build.lua --verify` baut das Artefakt zweimal und vergleicht die SHA-256; bei Abweichung schlägt CI fehl. Die Version stammt aus dem Tag; ohne Tag entsteht ein als solcher markierter Dev-Build. | BUILD-02 |
| Sandbox-Gates für `src/` | `luacheck` beschränkt `src/**` auf einen Sandbox-Std (`.luacheckrc`, `mm_sandbox`): `require`, `io`, `debug`, `package`, `load*`, `_G` und alle `os.*` außer `time`/`date` sind dort undefiniert. `tools/build.lua` lehnt dieselben Bezeichner zusätzlich auf Lexer-Ausgabe ab (Kommentare und Strings zählen nicht) und bricht bei `DEBUG = true` ab; `ci.yml` und `release.yml` prüfen `DEBUG = false` im Artefakt. MoneyMoney sperrt diese Funktionen nicht selbst (ADR-0003, Q1); die Gates sind Projektdisziplin, keine Laufzeit-Durchsetzung. | SEC-04, #111 |
| Lua-Toolchain gepinnt | `busted`, `luacheck`, `luacov` und `dkjson` sind in `moneymoney-paypal-pos-extension-dev-1.rockspec` exakt gepinnt; `luarocks.lock` fixiert zusätzlich die transitiven Rocks. CI installiert nur daraus (`luarocks install --only-deps`). | SEC-09, #113 |
| Lua-Toolchain-Drift überwacht | `.github/workflows/lua-toolchain-audit.yml` vergleicht wöchentlich jeden Rock aus `luarocks.lock` (direkt und transitiv) mit luarocks.org und legt bei Abweichung ein Issue an; er schlägt außerdem fehl, wenn Rockspec-Pins und Lock auseinanderlaufen. Bewusst nur ein Frische-Check, kein CVE-Check: Für LuaRocks existiert kein Schwachstellen-Feed (OSV.dev kennt das Ökosystem nicht, die GitHub Advisory Database ebenfalls nicht). | SEC-09 |
| Redact-before-log | Jede Log-Ausgabe läuft durch `M_log.*`. Der Redaktor ersetzt JWT-förmige Tokens, `Bearer`-Werte sowie `assertion`, `access_token`, `refresh_token`, `id_token` und `client_secret` (JSON- und Formularform). Das D-79-Gate (`tools/check_artifact.lua --d79`, in `ci.yml` und `release.yml`) lässt im Artefakt außer der Emissionsstelle in `src/log.lua` kein `print` und kein `io` zu. | SEC-01, #111 |
| Egress-Allowlist | Im Artefakt dürfen nur `oauth.zettle.com`, `purchase.izettle.com`, `finance.izettle.com` und `api.github.com` vorkommen. `tools/check_artifact.lua --egress` (in `ci.yml` und `release.yml`) liest die String-Literale des Lexers, vergleicht den Host jeder `scheme://`-URL exakt, weist Literale nur mit Schema (zum Zusammensetzen) und Hostnamen ohne Schema mit alphabetischer TLD ab. Einzige Ausnahme ist das Match-Pattern, mit dem `M_update._safe_url` den Release-Link prüft; zu ihm verbindet sich die Extension nie. Nicht erkannt wird ein Host, der aus zwei Literalen zusammengesetzt wird. | SEC-04, #111 |

Wie diese Posture zur OpenSSF Scorecard steht, einschließlich der akzeptierten Lücken, steht in [ADR-0009](docs/adr/0009-openssf-scorecard-stance.md). Die Registrierung für die OpenSSF-Best-Practices-Auskunft (Passing → Silver) ist offen und wird in [Issue #85](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/issues/85) verfolgt.

### `SCORECARD_READ_TOKEN` einrichten und rotieren

Das Secret ist optional. Der Fine-grained PAT wird mit 1-Jahres-Ablauf erstellt. Einrichten und vor Ablauf erneuern:

1. PAT mit dem Scope `Administration:read` nur für dieses Repository erzeugen (bei der Rotation mit identischem Scope).
2. `gh secret set SCORECARD_READ_TOKEN --repo yves-vogl/moneymoney-paypal-pos-extension`.
3. Alten PAT in den GitHub-Settings revoken.
4. `gh workflow run "OpenSSF Scorecard"` zur Verifikation triggern.

---

## English

Security fixes are developed against `main` and shipped with the next regular release. Only the **latest release** is supported; upgrading means replacing a single `.lua` file.

**Reporting a vulnerability — preferred:** GitHub Private Vulnerability Reporting at
[github.com/yves-vogl/moneymoney-paypal-pos-extension/security/advisories/new](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/security/advisories/new)

**Alternative:** PGP-encrypted email to `yves.vogl@mac.com`. Maintainer key fingerprint:
`FDE07046 A617 8E89 ADB5 7FD3 DE30 0C53 D8E1 8642` (available on keys.openpgp.org).

Please include affected files / commit SHA, minimal reproduction, expected vs. observed behaviour, security impact (CIA triad), and — if known — a suggested fix or mitigation. Acknowledgement within 72 hours; first substantive assessment within 7 days; fix-release timeline depends on severity. Responsible disclosures are credited in the fix-release CHANGELOG with the reporter's consent.

Out of scope: MoneyMoney-itself vulnerabilities (please contact MoneyMoney support directly), PayPal/Zettle API vulnerabilities (please use the PayPal bug-bounty program), and user-side configuration mistakes.

### Outbound connections

The extension connects only to `oauth.zettle.com`, `purchase.izettle.com`, `finance.izettle.com` and — only if you enable the update check — `api.github.com`.

The update check is **off by default**. It is enabled only when the second credential field "Update-Check" contains `ein`, `an`, `on`, `true`, `1`, `ja` or `yes` (case-insensitive, surrounding whitespace ignored); empty or any other value keeps it off. When on, it sends at most one unauthenticated `GET` to the public repository's `releases/latest` endpoint per 24 hours and reads `tag_name` and `html_url`. No API key, account data or transaction data is sent; GitHub sees the IP address like for any request. The check runs after the data fetch, failures are silent, and a release link is shown only if it points into this project's repository. A failed attempt also counts towards the 24-hour limit.

Residual risk: ADR-0003 (Q8) records that `pcall` does not catch a TLS certificate failure from `Connection()`; MoneyMoney reports it itself and aborts the running Lua function. If the TLS connection to `api.github.com` fails while the update check is enabled (for example behind a TLS-inspecting proxy), the refresh can be aborted. Users who leave the check off are not affected.

## Supply-chain controls

Active controls:

| Control | Implementation | Reference |
|---------|----------------|-----------|
| Pinned GitHub Actions | Every `uses:` reference in `.github/workflows/*.yml` is `owner/repo@<40-char SHA>`, by convention with a `# vX.Y.Z` comment. `tools/check_artifact.lua --workflows` (a step in `ci.yml`) rejects anything else; the repository setting "require actions to be pinned to a full-length commit SHA" enforces it as well. Dependabot bumps SHA and comment in lockstep, version updates after a 3-day cooldown (security updates are not delayed). | SEC-06 |
| Least-privilege workflow tokens | All workflows declare only read access at the top level (`permissions: read-all` or `contents: read`); write scopes are job-local. The repository's default workflow token is read-only. | SEC-07 |
| Semgrep SAST | `p/security-audit` + `p/secrets` run on every PR and every push to `main`; findings fail the workflow (`--error`), SARIF is uploaded to code-scanning. The Semgrep version is pinned through `requirements/sast.txt` (hashes); the content of the registry rulesets is not, so a finding can appear or disappear without any change in the repository (see [ADR-0009](docs/adr/0009-openssf-scorecard-stance.md)). | SEC-08 |
| Branch protection on `main` | PR required (0 required reviews, single maintainer), signed commits, linear history, branch must be up to date, conversations must be resolved, force-push and deletion blocked, enforced for admins. **4** required status checks: `Lint + tests + reproducible build`, `gitleaks secret scan`, `Commit-message lint`, `Semgrep SAST`. Merges are squash-only. | SEC-05 |
| Scorecard | `ossf/scorecard-action` runs weekly (cron `0 6 * * 1`), on pushes to `main` and when branch protection changes. "Scorecard analysis" cannot be a required check: `scorecard.yml` has no `pull_request` trigger, so it would never report on a PR and would block every merge. The optional secret `SCORECARD_READ_TOKEN` (fine-grained PAT, `Administration:read` only) lets Scorecard read branch protection; without it the Branch-Protection check reports `-1` (unreadable). | SEC-05 |
| Gitleaks secret scan | Runs on every PR and every push to `main`; `.gitleaks.toml` + `.gitleaksignore` define detection and a per-fingerprint allowlist of audited false positives. | CI-05 |
| Signed tags, release only from `main` | A GPG-signed tag (`vX.Y.Z` or `vX.Y.Z-rc.N`) triggers the release pipeline. `verify-signed-tag` checks the signature against the maintainer fingerprint `FDE07046A6178E89ADB57FD3DE300C53D8E18642`, that the tag still points at the triggering commit, and that this commit is on `main`. The release publishes `paypal-pos.lua` and `paypal-pos.lua.sha256`; the file itself carries no GPG signature. | BUILD-04, #110 |
| Build provenance | From v1.0.2 the release workflow attests `paypal-pos.lua` with `actions/attest-build-provenance`. Verify with `gh attestation verify paypal-pos.lua -R yves-vogl/moneymoney-paypal-pos-extension` (see [Installation](docs/installation.md), German). The `.sha256` file only detects transfer errors. | #110 |
| Reproducible build | `lua tools/build.lua --verify` builds the artifact twice and compares the SHA-256; CI fails on a difference. The version comes from the tag; without a tag the result is a marked dev build. | BUILD-02 |
| Sandbox gates for `src/` | `luacheck` restricts `src/**` to a sandbox std (`.luacheckrc`, `mm_sandbox`): `require`, `io`, `debug`, `package`, `load*`, `_G` and every `os.*` except `time`/`date` are undefined there. `tools/build.lua` also rejects the same identifiers on lexer output (comments and strings do not count) and aborts on `DEBUG = true`; `ci.yml` and `release.yml` check for `DEBUG = false` in the artifact. MoneyMoney does not block these functions itself (ADR-0003, Q1); the gates are project discipline, not runtime enforcement. | SEC-04, #111 |
| Pinned Lua toolchain | `busted`, `luacheck`, `luacov` and `dkjson` are pinned exactly in `moneymoney-paypal-pos-extension-dev-1.rockspec`; `luarocks.lock` additionally freezes the transitive rocks. CI installs only from them (`luarocks install --only-deps`). | SEC-09, #113 |
| Lua toolchain drift monitored | `.github/workflows/lua-toolchain-audit.yml` compares every rock in `luarocks.lock` (direct and transitive) against luarocks.org weekly and files an issue on drift; it also fails when rockspec pins and the lock disagree. Deliberately a freshness check only, not a CVE check: no vulnerability feed exists for LuaRocks (OSV.dev has no such ecosystem, nor does the GitHub Advisory Database). | SEC-09 |
| Redact-before-log | Every log line flows through `M_log.*`. The redactor replaces JWT-shaped tokens, `Bearer` values, and `assertion`, `access_token`, `refresh_token`, `id_token` and `client_secret` (JSON and form form). The D-79 gate (`tools/check_artifact.lua --d79`, in `ci.yml` and `release.yml`) allows no `print` and no `io` in the artifact except the emission point in `src/log.lua`. | SEC-01, #111 |
| Egress allowlist | The artifact may mention only `oauth.zettle.com`, `purchase.izettle.com`, `finance.izettle.com` and `api.github.com`. `tools/check_artifact.lua --egress` (in `ci.yml` and `release.yml`) reads the string literals from the lexer, compares the host of every `scheme://` URL exactly, and rejects scheme-only literals (used for concatenation) and scheme-less hostnames with an alphabetic TLD. The one exception is the match pattern `M_update._safe_url` uses to validate the release link; the extension never connects to it. A host assembled from two literals is not detected. | SEC-04, #111 |

How this posture relates to the OpenSSF Scorecard, including the accepted gaps, is in [ADR-0009](docs/adr/0009-openssf-scorecard-stance.md). Registration for the OpenSSF Best Practices self-assessment (Passing → Silver) is open and tracked in [issue #85](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/issues/85).

### `SCORECARD_READ_TOKEN` setup and rotation

The secret is optional. The fine-grained PAT is created with a 1-year expiry. To set it up and to renew it before expiry:

1. Generate a PAT with the `Administration:read` scope for this repository only (identical scope when rotating).
2. `gh secret set SCORECARD_READ_TOKEN --repo yves-vogl/moneymoney-paypal-pos-extension`.
3. Revoke the old PAT in GitHub settings.
4. Trigger `gh workflow run "OpenSSF Scorecard"` to verify.

## Assurance case

This section is the project's security assurance case (OpenSSF Best
Practices Silver tier: `assurance_case`, `documentation_security`,
`implement_secure_design`, `input_validation`): what is protected, where the
trust boundaries run, and why the implemented controls are considered
sufficient.

### Protected assets

- The Zettle **API key** the user enters in MoneyMoney (grants read access
  to the user's PayPal POS data).
- The short-lived **JWT bearer token** obtained from `oauth.zettle.com`.
- The user's **financial data** (turnover, refunds, fees, payouts) in
  transit and at rest in MoneyMoney's local database.

### Trust boundaries

1. **MoneyMoney runtime ↔ extension.** The extension runs in MoneyMoney's
   embedded Lua interpreter and uses only the documented WebBanking API
   (`Connection()`, `JSON()`, `LocalStorage`, `MM.*`). The interpreter does
   not block `require`, `io` or `os` (ADR-0003, Q1); the sandbox gates in the
   controls table keep the sources away from them. MoneyMoney stores the API
   key as a credential and the extension never persists it. The extension
   writes to `LocalStorage` only the short-lived access token and its
   session metadata, keyed by organization UUID: `client_id`, the Zettle
   user `uuid`, `publicName`, `obtained_at` and `expires_at`
   ([ADR-0002](docs/adr/0002-localstorage-token-cache.md)). These entries
   exist only while a refresh runs; `EndSession` removes them. If MoneyMoney
   ends a run without calling `EndSession`, they stay until the next login
   replaces them or they expire. The optional
   update check adds one more entry, `update_check` (`checked_at`,
   `latest_tag`, `html_url`). The API key, which is also the JWT assertion
   sent to Zettle, is never written. How MoneyMoney protects `LocalStorage`
   on disk is not documented, so the token's short lifetime is the
   mitigation, not the storage.
2. **Extension ↔ Zettle API.** All requests travel over HTTPS through
   MoneyMoney's `Connection()`, which performs system TLS certificate
   verification by default; the extension never disables verification and
   deliberately adds no custom pinning (trade-off documented in
   [ADR-0007](docs/adr/0007-no-tls-pinning.md)). Authentication is
   JWT-bearer-only ([ADR-0006](docs/adr/0006-jwt-bearer-only-auth.md));
   no password flows exist.
3. **Extension ↔ GitHub (optional update check).** Off by default. When the
   user opts in, an unauthenticated read of public release metadata, at most
   once per 24 h; no identifiers or financial data leave the machine (see
   "Outbound connections" above).

### Threats considered and their mitigations

| Threat | Mitigation |
|--------|------------|
| Credential or token disclosure via log output | Every log line passes the `M_log` redactor, which strips JWT-shaped tokens, Bearer values and the `assertion`/`access_token` fields before `print()` (SEC-01); locked in by `spec/log_redaction_spec.lua`. |
| Malformed or hostile API responses | Response payloads are treated as untrusted: JSON decoding of API responses runs inside `pcall`, decoded structures are read field-by-field, and unexpected shapes degrade to explicit localized error strings via the string-return error pattern ([ADR-0008](docs/adr/0008-string-return-error-pattern.md)) instead of propagating raw data. |
| Unexpected network egress | Only `oauth.zettle.com`, `purchase.izettle.com`, `finance.izettle.com` and (opt-in) `api.github.com` may appear in the built artifact; the exact-host egress gate (`tools/check_artifact.lua --egress`) fails the build and the release on any other host (SEC-04). |
| Supply-chain tampering | SHA-pinned actions, Semgrep SAST, gitleaks, signed commits and tags, releases only from tags on `main`, build-provenance attestation (from v1.0.2), deterministic `--verify` build, weekly Scorecard — see the controls table above. |
| Cryptographic weaknesses | The extension implements **no cryptographic primitives of its own**; TLS, certificate validation and secret storage are delegated to the operating system via MoneyMoney. There is nothing to misconfigure at the extension layer. |

### Accepted residual risks

- **No TLS pinning:** a compromised system trust store defeats transport
  security. [ADR-0007](docs/adr/0007-no-tls-pinning.md) documents why
  pinning was rejected for this deployment model.
- **Trusted host application:** a compromised MoneyMoney installation or
  operating system is outside this extension's threat model (see "Out of
  scope").
- **Update check and TLS failures:** with the opt-in update check enabled,
  a TLS failure towards `api.github.com` is not catchable with `pcall`
  (ADR-0003, Q8) and can abort a refresh; see "Outbound connections".
