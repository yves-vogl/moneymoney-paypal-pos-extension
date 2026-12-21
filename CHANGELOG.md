# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.3] - 2026-12-21

### Sicherheit

- **Zugriffs-Token wird am Ende der Sitzung entfernt
  ([#114](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/issues/114)).**
  Die Extension löscht das zwischengespeicherte Token im `LocalStorage`, sobald
  MoneyMoney die Sitzung beendet, statt es bis zu zwei Stunden liegen zu lassen.
  Es entstehen keine zusätzlichen Anfragen. Beendet MoneyMoney einen Lauf ohne
  Sitzungsende, bleibt das Token bis zur nächsten Anmeldung oder zum Ablauf
  liegen.
- **Token-Cache folgt dem hinterlegten API-Key
  ([#114](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/issues/114)).**
  Nach einer erfolgreichen Anmeldung enthält der Token-Cache im `LocalStorage`
  nur noch den Eintrag des Händlers, zu dem der aktuelle API-Key gehört. Bisher
  blieb nach dem Wechsel auf den API-Key eines anderen Händlers der alte
  Eintrag liegen, und das bestehende Konto wurde bis zu zwei Stunden lang
  weiter mit dem Zugriffs-Token des alten Keys abgerufen. Lehnt Zettle den
  API-Key ab oder beantwortet einen Abruf mit 401, verwirft die Extension das
  gespeicherte Zugriffs-Token sofort, statt es bis zum Ablauf liegen zu
  lassen.
- **Verwundbare Semgrep-Abhängigkeiten angehoben
  ([#114](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/issues/114)).**
  Betrifft nur CI. Semgrep 1.190.0 hält `mcp` und `wcmatch` auf verwundbaren
  Versionen; `requirements/sast.overrides` erzwingt `mcp` 1.30.0 und `wcmatch`
  11.2, ein CI-Schritt prüft, dass das Lockfile die Overrides einhält.

### Geändert

- **Status- und Fehlermeldungen verständlicher formuliert.** Der
  Update-Hinweis nennt die installierte Version („installiert: …“) statt der
  „aktuellen“ und verweist ohne Link auf die GitHub-Releases. Bei abgelehntem
  API-Key nennt die Meldung jetzt den nächsten Schritt; bei widerrufenem
  Zugriff heißt sie „Zugriff widerrufen“ statt „Anmeldung verloren“.
  Die Beschreibung des Feldes „Update-Check“ ist klarer formuliert.
  Buchungstexte (Verwendungszweck, Name) bleiben unverändert, bereits
  importierte Umsätze sind nicht betroffen.
- **Fehlermeldungen ohne interne Kürzel
  ([#114](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/issues/114)).**
  Fehlende oder unerwartete Antworten, zu viele Seiten und unvollständige
  Kontodaten haben jetzt eigene verständliche Texte statt „Netzwerkfehler: bad_page“
  und Ähnlichem; bei anderen HTTP-Fehlern heißt es „Netzwerkfehler (HTTP …)“.
  Gehört der hinterlegte API-Key zu einem anderen Händler, sagt die Meldung das
  und nennt den nächsten Schritt, statt zum erneuten Abruf aufzufordern.

## [1.0.2] - 2026-12-11

### Sicherheit

- **Update-Check ist jetzt opt-in
  ([#116](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/116)).**
  Ohne Eintrag im Feld „Update-Check" verbindet sich die Extension nicht mehr
  mit `api.github.com`. Aktiviert wird die Prüfung durch `ein`, `an`, `on`,
  `true`, `1`, `ja` oder `yes` (Groß-/Kleinschreibung und Leerzeichen egal).
  Der in 1.0.1 beschriebene Opt-out (leer = aktiv) entfällt: wer die Prüfung
  nie ausgeschaltet hatte, erhält sie nicht mehr automatisch. Der Link im
  Hinweis wird nur angezeigt, wenn er auf dieses Repository zeigt.
- **Widerrufene oder ungültige Tokens werden als solche erkannt
  ([#116](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/116)).**
  Antworten mit `unauthorized` oder `invalid_token` im Body zählen als 401,
  `insufficient_scope` und `access_denied` als 403. Der Nutzer sieht dann die
  Meldung zum verlorenen Zugang statt eines allgemeinen Fehlers. `Retry-After`
  wird unabhängig von der Schreibweise des Header-Namens gelesen. Als
  `client_id` dient `aud` nur noch, wenn der Wert wie eine UUID aufgebaut ist.
- **Quellcode-Prüfungen gehärtet
  ([#121](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/121)).**
  `luacheck` prüft `src/**` gegen einen eigenen Standard (`mm_sandbox`), der
  nur die in MoneyMoney benötigten Globals zulässt. Das Build-Gate in
  `tools/build.lua` entfernt vor der Prüfung Kommentare und Strings und
  verbietet verbotene Bezeichner (`require`, `load`, `io`, `debug`, `package`,
  `_G`, `_ENV` u. a., dazu `os.*` außer `os.time` und `os.date`) im Code, statt
  Zeilen per Textmuster zu vergleichen. Tags müssen strikt `vX.Y.Z` oder
  `vX.Y.Z-rc.N` lauten. Das neue `tools/check_artifact.lua` prüft die fertige
  Datei und läuft in `ci.yml` und `release.yml`.
- **Release-Herkunft prüfbar
  ([#120](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/120)).**
  Der Release-Workflow erzeugt eine Build-Provenance-Attestation für
  `paypal-pos.lua`, prüfbar mit `gh attestation verify`. Ein Release entsteht
  nur noch aus einem Tag, dessen Commit auf `main` liegt. Wirksam ab dem
  nächsten Release nach v1.0.1.
- **Lua-Toolchain vollständig gepinnt (SEC-09,
  [#122](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/122)).**
  `busted`, `luacheck`, `luacov` und `dkjson` sind in
  `moneymoney-paypal-pos-extension-dev-1.rockspec` auf exakte Versionen
  festgelegt; `luarocks.lock` fixiert zusätzlich die transitiven
  Abhängigkeiten. `ci.yml` und `release.yml` installieren ausschließlich daraus.
  Das ausgelieferte Artefakt hat weiterhin keine Laufzeit-Abhängigkeiten.
- **Toolchain-Drift wird überwacht (SEC-09).** Der Workflow
  `.github/workflows/lua-toolchain-audit.yml` vergleicht die Pins wöchentlich
  mit luarocks.org und legt bei Abweichung ein Tracking-Issue an; seit
  [#122](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/122)
  umfasst der Vergleich auch die gesperrten transitiven Pakete. Bewusst als
  Frische-Check deklariert, nicht als CVE-Check: für LuaRocks existiert kein
  Schwachstellen-Feed.
- **Semgrep auf 1.189.0
  ([#117](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/117)).**
  Betrifft nur CI. Die neue Version bringt gepatchte Fassungen der
  Abhängigkeiten PyJWT und OpenTelemetry mit.

### Hinzugefügt

- **Sitzungsablauf hat eine eigene Meldung
  ([#118](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/118)).**
  Fehlt beim Abruf das zwischengespeicherte Token oder ist es abgelaufen,
  erscheint „Sitzung abgelaufen — bitte den Abruf erneut starten." statt einer
  Netzwerkfehler-Meldung.
- **CI-Prüfungen für Pull Requests
  ([#119](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/119)).**
  Der PR-Titel muss Conventional Commits entsprechen, und jeder Commit
  braucht eine `Signed-off-by`-Zeile (DCO).
- `spec/webbanking_declaration_spec.lua` — Regressionstest für die
  `WebBanking{credentials=…}`-Deklaration. Ohne diese Deklaration fällt
  MoneyMoney auf Benutzername/Passwort-Felder zurück und die Extension kann
  sich nie authentifizieren. Die Datei war der einzige ungetestete Bereich:
  `.luacov` schließt `src/webbanking_header` aus, kein anderer Spec berührt
  die Tabelle.

### Geändert

- **Abrufzeitraum beginnt am Berliner Tagesanfang
  ([#118](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/118)).**
  Das Startdatum wird auf Mitternacht Europe/Berlin abgerundet, sodass der
  erste Tag unabhängig von der Uhrzeit des Abrufs vollständig ist. Ein
  gebrochener `since`-Wert führt nicht mehr zu einem Fehler. Die Seitengröße
  der Verkäufe steigt auf 1000; pro Abruf werden höchstens 50.000 Verkäufe
  gelesen.
- **CI läuft einmal pro Änderung
  ([#119](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/119)).**
  Alle Jobs haben Zeitlimits, Lua ist auf 5.4.9 festgelegt, Dependabot wartet
  drei Tage nach Veröffentlichung einer Version (Cooldown), und das Skript
  `tools/setup-branch-protection.sh` verlangt nur noch Prüfungen, die auf
  Pull Requests tatsächlich laufen.

### Behoben

- **Nicht lesbare Zeitstempel
  ([#115](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/115)).**
  Einträge mit fehlendem oder nicht auswertbarem Zeitstempel werden mit einer
  Warnung übersprungen. Der frühere Ersatz durch die aktuelle Uhrzeit
  (`os.time()`) entfällt, weil das Buchungsdatum dadurch vom Zeitpunkt des
  Abrufs abhing. ISO-8601-Zeitzonenversätze (`+02:00`) werden berücksichtigt,
  und die Tagesprüfung kennt Schaltjahre.
- **Erstattungen sind immer negativ
  ([#115](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/pull/115)).**
  Ein positiver Betrag in der API-Antwort kann eine Erstattung nicht mehr als
  Einnahme buchen.

### Dokumentation

- **Review 2026-12 ([#114](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/issues/114)):**
  README, Doku-Seiten, `SECURITY.md`, `CONTRIBUTING.md`, `GOVERNANCE.md` und
  `ROADMAP.md` gegen Code, Workflows und Repository-Einstellungen geprüft.
  Korrigiert: Update-Check ist opt-in, ein vierter Host nur mit aktiviertem
  Update-Check, Release-Dateien tragen keine GPG-Signatur (Tags schon),
  Beschreibung der CI-Prüfungen und des Release-Ablaufs (PR-Titel
  `chore(release): vX.Y.Z`), Menüpfad zum Extensions-Ordner. Die ADRs
  0001–0009 haben datierte Ergänzungen für Aussagen, die der Code nicht mehr
  deckt (u. a. ADR-0002: kein Re-Mint und kein `client_id`-Abgleich).
- OpenSSF Best Practices **Silver**-Tier-Vorbereitung (Issue #42, ungegateter
  Teil): kriterien-scharfe Gap-Analyse gegen die live abgerufene
  Silver-Kriterienliste unter `.planning/research/`, inklusive
  vorbereiteter Fragebogen-Antworten zur Übertragung durch den Maintainer.
  Zweiter Durchgang: die drei als PARTIAL geführten Abhängigkeits-Kriterien
  (`external_dependencies`, `dependency_monitoring`,
  `updateable_reused_components`) sind mit den Toolchain-Änderungen oben
  geschlossen; die Coverage-Angabe ist gemessen (94,53 %) statt vom
  CI-Schwellwert abgeleitet; die Regressionstest-Quote wurde per
  Commit-Archäologie belegt.
- `CONTRIBUTING.md`: neuer Abschnitt „Coding style" benennt den Style-Guide
  des Projekts explizit und verweist auf die luacheck-Durchsetzung
  (`coding_standards` / `coding_standards_enforced`).
- `README.md` verlinkt `GOVERNANCE.md`, `CODE_OF_CONDUCT.md` und `ROADMAP.md`
  im Abschnitt „Mitwirken".
- `docs/index.md`: veraltete „Release-Candidate für v1.0.0"-Angabe korrigiert.
- `.github/dependabot.yml`: Kommentar zur Lua-Toolchain korrigiert — er
  behauptete zugleich „gepinnt" und „CI installiert die neueste Version".
- `.planning/REQUIREMENTS.md`: SEC-09 definiert, verlinkt und gezählt.
- **Barrierefreiheits-Audit der Doku-Site** (Issue #86, OpenSSF Silver
  `accessibility_best_practices`): WCAG-2.1-AA-Prüfung aller vier Seiten mit
  axe-core 4.13.0 (Light- und Dark-Scheme) und pa11y 9.1.1. Drei
  Theme-Findings behoben — Footer-Kontrast und Link-Unterstreichung via
  `docs/stylesheets/extra.css`, Accessible Name des Such-Dialogs via
  `docs/js/a11y.js`. Re-Run ohne Violations; Audit-Protokoll unter
  `.planning/research/accessibility-audit-2026-08-27.md`.
- **Internationalisierungs-Posture entschieden** (Issue #87, OpenSSF Silver
  `internationalization`): ADR-0010 dokumentiert, dass `src/i18n.lua` mit
  locale-keyed `{de, en}`-Tabellen, zentralem Zugriffspunkt `M_i18n.t()` und
  test-erzwungener DE/EN-Schlüssel-Parität bereits internationalisiert ist;
  Laufzeit-Locale-Wahl entfällt, weil die MoneyMoney-API keine UI-Sprache an
  Extensions durchreicht. Kein Code-Change am Extension-Artefakt.

## [1.0.1] - 2026-06-24

### Hinzugefügt

- **Update-Check (optional)** — bei jedem MoneyMoney-Refresh wird maximal 1× pro 24h gegen `api.github.com/repos/yves-vogl/moneymoney-paypal-pos-extension/releases/latest` geprüft, ob ein neueres Stable-Release verfügbar ist. Pre-releases (rc/beta/alpha) werden ignoriert. Bei Treffer erscheint eine Status-Meldung `Update verfügbar: vX.Y.Z` im MoneyMoney-Refresh-Log. Cache via `LocalStorage`. Netzwerk-Fehler sind silent, brechen den Refresh nicht ab.
- **Opt-out** für den Update-Check über das neue zweite Credential-Feld „Update-Check" in der MoneyMoney-Login-Maske: Werte `aus` / `off` / `false` / `0` / `no` / `nein` (case-insensitive, beliebige Leerzeichen) deaktivieren die Prüfung. Leer = aktiv.

### Geändert

- `tools/build.lua` substituiert jetzt ZWEI Platzhalter: `__VERSION__` (numerisch, MoneyMoney-Konvention) und `__VERSION_TAG__` (voller Tag-String wie `v1.0.1`, für die Semver-Vergleichslogik des Update-Checks).
- `src/webbanking_header.lua` deklariert `M_update`-Modul + `VERSION_TAG`-Konstante.
- Egress-Allowlist (`.github/workflows/ci.yml`) erweitert um `api.github.com`.
- `SECURITY.md` listet die vier ausgehenden Hosts explizit auf inkl. Opt-out-Hinweis.

### Sicherheit

- Update-Check sendet **keine** Identifikatoren, keinen API-Key, keine Konto- oder Transaktionsdaten — ausschließlich ein unauthenticated `GET` auf öffentliche Repo-Metadaten.
- CI-Gate `Egress-Allowlist` erzwingt die vier Hosts (oauth.zettle.com, purchase.izettle.com, finance.izettle.com, api.github.com) auf jedem Release-Build.

## [1.0.0] - 2026-06-23

**First stable release.**

### Hinzugefügt

- Reproduzierbare Release-Pipeline (`.github/workflows/release.yml`): wird
  durch einen GPG-signierten Tag ausgelöst, prüft die Signatur gegen den
  Maintainer-Fingerabdruck, baut das Artefakt deterministisch und hängt
  `paypal-pos.lua` und `paypal-pos.lua.sha256` an das GitHub-Release an.
- `__VERSION__`-Substitution in `tools/build.lua` aus dem Git-Tag; die
  `WebBanking{version}`-Angabe im Artefakt entspricht der veröffentlichten
  Version.
- Deutsche Benutzer-Dokumentation in `README.md` mit
  Screenshot-illustrierter Installationsanleitung, GoBD-Hinweis und
  Datenschutz/Sicherheits-Erläuterungen.
- `CONTRIBUTING.md` (englisch) dokumentiert den Entwicklungs-Loop,
  Test-Konventionen, Amalgamator-Architektur, Release-Prozess und die
  GPG-signierten-Tag-Anforderung.
- Vier neue MADR-Architekturentscheidungen (ADR-0002 LocalStorage-Token-
  Cache, ADR-0006 JWT-Bearer-Only-Authentifizierung, ADR-0007 keine
  TLS-Pinning, ADR-0008 String-Return-Fehlermuster) — sie ergänzen die
  bestehenden ADR-0001/0003/0004/0005 zur lückenlosen Dokumentation aller
  in Phase 2–5 getroffenen Entscheidungen.
- Secret-Scanning per gitleaks (`gitleaks/gitleaks-action@v2`) auf jedem
  Push und Pull-Request.
- Conventional-Commits-Lint (`.github/workflows/commit-lint.yml`) prüft
  jeden Commit eines PR gegen die Conventional-Commits-Grammatik.
- Branch-Protection auf `main`: Pull-Request-Pflicht, GPG-signierte
  Commits erforderlich, alle CI-Checks grün, lineare History.
- Repository-Metadaten: deutsche Beschreibung und sieben Themen
  (`moneymoney`, `moneymoney-extension`, `paypal-pos`, `zettle`, `lua`,
  `germany`, `accounting`).
- Test-Wächter gegen verbotene Steuer-Klassifizierungs-Phrasen
  (`spec/meta_no_tax_classification_spec.lua`, intern META-03) erweitert
  auf alle Markdown-Dokumentations-Dateien: README.md, CONTRIBUTING.md,
  CHANGELOG.md und alle ADRs werden bei jedem CI-Lauf auf die 13
  verbotenen Phrasen geprüft.

### Bekannte Grenzen (unverändert seit v0.2.0)

- Verzögerte Buchung von Auszahlungen (1–2 Aktualisierungszyklen bei
  wöchentlichem oder monatlichem Auszahlungsrhythmus) — siehe ADR-0004.
- Tagesaggregat von Gebühren bei nachträglich nachgereichter Verknüpfung
  durch Zettle — siehe README.md.
- 90-Tage-Klammer für den Erstabgleich; ältere Umsätze werden nicht
  sichtbar gemacht.
- Umsätze in anderen Währungen als EUR werden übergangen.
- Nach einer Token-Revocation muss der API-Key in MoneyMoney neu
  eingefügt werden (ERR-04 — dokumentiert in ADR-0005).

### Sicherheit

- Keine Telemetrie, keine Dritt-Anbieter: das Artefakt kontaktiert
  ausschließlich `oauth.zettle.com`, `purchase.izettle.com` und
  `finance.izettle.com`; ein CI-Gate erzwingt diese Egress-Allowlist auf
  jedem Release.
- API-Keys werden ausschließlich über MoneyMoneys eingebaute
  Anmelde-Daten-Verwaltung gespeichert — nie in LocalStorage, nie in
  Logs, nie in Fehlermeldungen.
- Alle Tags sind GPG-signiert (Maintainer-Fingerabdruck
  `FDE07046A6178E89ADB57FD3DE300C53D8E18642`); jeder Release-Lauf prüft
  die Signatur, baut das Artefakt reproduzierbar nach und veröffentlicht
  eine SHA256-Prüfsumme als Asset.

## [0.2.0] — Unreleased (Phase-4-Entwicklung, in v1.0.0 zusammengeführt)

### Hinzugefügt

- Vollständige Buchhaltungssicht: Auszahlungen, Gebühren, MwSt-Aufschlüsselung,
  beglichene und offene Salden in einem Konto.
- Refunds verlinken zum ursprünglichen Beleg: die Belegnummer des Original-
  Verkaufs erscheint im Verwendungszweck der Rückerstattungsbuchung.
- Pro Kartenzahlung: Kartentyp und Zahlungsart (kontaktlos, Chip, online) im
  Verwendungszweck.
- MwSt-Aufschlüsselung pro Satz, wenn das Unternehmen mit gemischten Sätzen
  arbeitet (z.B. 19 % auf Speisen vor Ort, 7 % zum Mitnehmen).

### Geändert

- `balance` zeigt jetzt den beglichenen Saldo: bereits ausgezahlte plus
  auszahlungsbereite Umsätze.
- `pendingBalance` zeigt offene Umsätze, die noch nicht abgerechnet sind.
- Abgeschlossene Verkäufe werden mit Wertstellungsdatum (dem Auszahlungstag)
  gebucht, sobald die Auszahlung im Finance-API sichtbar ist.

### Voraussetzung für Bestandskunden

- Der API-Key muss zusätzlich zur Berechtigung `READ:PURCHASE` auch
  `READ:FINANCE` enthalten. Neuen Key erzeugen unter
  https://my.zettle.com/apps/api-keys mit beiden Scopes; anschließend in
  MoneyMoney das bestehende PayPal-POS-Konto entfernen und mit dem neuen
  Schlüssel neu hinzufügen.

### Bekannte Grenzen

- Auszahlungen werden Verkäufen zeitlich zugeordnet (frühester PAYOUT mit
  Zeitstempel ≥ PAYMENT.Zeitstempel). Bei wöchentlicher oder monatlicher
  Auszahlung kann ein Verkauf 1-2 Aktualisierungszyklen brauchen, bis er
  als beglichen markiert wird.
- Die Aufschlüsselung von Gebühren (pro Verkauf vs. Tagesaggregat) richtet
  sich nach den Daten, die Zettle liefert. Bei lückenhafter Verknüpfung
  wird ein Tagesaggregat gebucht; sollte Zettle die Verknüpfung später
  nachreichen, kann am betroffenen Tag zusätzlich eine Aggregat-Zeile
  bestehen bleiben — diese gegebenenfalls manuell in MoneyMoney löschen.
- Erstabgleich umfasst maximal 90 Tage; ältere Umsätze sind nicht sichtbar.
- Umsätze in anderen Währungen als EUR werden übergangen.

### Sicherheit

- Die Extension nimmt keine steuerrechtliche Bewertung von Umsätzen oder
  Trinkgeldern vor und beansprucht keine GoBD-Bewertung. Diese Einordnung
  bleibt der Steuerberatung des Anwenders überlassen.
- Keine Telemetrie, keine Drittparteien: ausschließlich `oauth.zettle.com`,
  `purchase.izettle.com` und `finance.izettle.com` werden kontaktiert.
- Bearer-Token werden niemals geloggt; API-Key bleibt ausschließlich in
  MoneyMoneys eingebauter Anmelde-Daten-Verwaltung.

### Grundlagen (Phase 1–3 scaffolding, vorher unter [Unreleased] geführt)

- Projekt-Scaffolding unter `.planning/` (PROJECT, REQUIREMENTS, ROADMAP, STATE, Research).
- MIT-Lizenz, `.gitignore`, deutschsprachiges README, Dokumentation zur GPG-Verifikation.
- GPG-signierte Commits und Tags per Branch Protection erzwungen
  (`required_signatures`, `required_linear_history`).
- Quellbaum-Grundlagen aus Phase 1: deterministischer Amalgamator
  (`tools/build.lua` + `tools/manifest.txt`) mit reiner Lua-SHA-256-Implementierung
  und Byte-identischem `--verify`-Check; `src/`-Modulstruktur mit
  `webbanking_header.lua`, `log.lua` (SEC-01-Redactor), `i18n.lua`
  (DE/EN-Tabellen) und `entry.lua` als Walking-Skeleton.
- Test-Harness: `spec/helpers/mm_mocks.lua` mockt die komplette
  MoneyMoney-Embedded-Interpreter-Oberfläche; 40 busted-Tests (Build,
  Mocks, Redaktion, i18n, Entry); 99,19 % luacov-Line-Coverage auf dem
  amalgamierten Artefakt.
- Sandbox-Probe-Extension `tools/probe.lua` (Q1/Q4/Q5/Q7/Q8) und
  ADR-0003-Template; ADR-0001 (Amalgamator-Design) akzeptiert.
- GitHub-Actions-CI-Workflow (`.github/workflows/ci.yml`): luacheck,
  busted, 85-%-Coverage-Threshold-Gate, selbst gehostete
  Coverage-Badge-Generierung mit Push auf den `coverage-badge`-Branch
  (nur bei `main`-Pushes), Reproducible-Build-Check, `DEBUG = false`-Gate,
  Egress-Allowlist-Gate, No-AI-attribution-Gate. Pinning auf `ubuntu-24.04`,
  Lua 5.4 via `leafo/gh-actions-lua@v13`.
- README-Badges: CI-Status, selbst gehostete Coverage, OpenSSF Scorecard,
  GitHub Sponsors, MIT, Pre-Release-Status, Lua 5.4, MoneyMoney-Extension,
  Conventional Commits 1.0.0, GPG-signierte Commits. Das Coverage-Badge
  wird aus dem repo-eigenen `coverage-badge`-Branch via
  `raw.githubusercontent.com` ausgeliefert — kein Drittanbieter-Renderer,
  kein externer Coverage-Host.
- OpenSSF-Scorecard-Workflow (`.github/workflows/scorecard.yml`):
  wöchentlich, bei `main`-Push und bei Änderungen an
  Branch-Protection-Regeln. Analysiert das Repo gegen die 18
  Supply-Chain-Security-Checks und veröffentlicht den Score an
  `api.securityscorecards.dev` (Public-Good-Infrastruktur der Linux
  Foundation). SARIF-Ergebnisse werden zusätzlich an GitHub-Code-Scanning
  übergeben, damit Reviewer sie im Repo sehen.
- `SECURITY.md`-Disclosure-Policy (deutsch primär, englisch als Fallback):
  Supported-Versions-Tabelle, GitHub Private Vulnerability Reporting als
  bevorzugter Kanal, GPG-verschlüsselte E-Mail als Alternative,
  Reaktionszeiten (72 h Ack / 7 d Triage), Reporter-Acknowledgement-Policy,
  explizite Out-of-Scope-Liste (MoneyMoney / PayPal / nutzerseitige
  Konfiguration). Verbessert den `Security-Policy`-Check der
  OpenSSF Scorecard.
- Dependabot-Konfiguration (`.github/dependabot.yml`) für GitHub Actions:
  wöchentliche Pull-Requests am Montag zum Bump der gepinnten
  Action-Versionen. Verbessert den `Dependency-Update-Tool`-Check der
  OpenSSF Scorecard. LuaRocks wird von Dependabot nicht unterstützt;
  Lua-Tool-Versionen schwimmen zur CI-Installzeit auf den jeweils
  aktuellen Stand.
- GitHub-Sponsors-Funding-Metadaten (`.github/FUNDING.yml`) und
  *Unterstützen*-Abschnitt im README.

[Unreleased]: https://github.com/yves-vogl/moneymoney-paypal-pos-extension/compare/v1.0.3...HEAD
[1.0.3]: https://github.com/yves-vogl/moneymoney-paypal-pos-extension/compare/v1.0.2...v1.0.3
[1.0.2]: https://github.com/yves-vogl/moneymoney-paypal-pos-extension/compare/v1.0.1...v1.0.2
[1.0.1]: https://github.com/yves-vogl/moneymoney-paypal-pos-extension/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/yves-vogl/moneymoney-paypal-pos-extension/releases/tag/v1.0.0
