# MoneyMoney PayPal POS Extension

Community-Extension für [MoneyMoney](https://moneymoney.app): ergänzt PayPal POS (ehemals Zettle) als Kontotyp und liefert Karten-Umsätze, Rückerstattungen, Gebühren und Auszahlungen.

[![CI](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/actions/workflows/ci.yml)
[![Coverage](https://raw.githubusercontent.com/yves-vogl/moneymoney-paypal-pos-extension/coverage-badge/coverage.svg)](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/actions/workflows/ci.yml)
[![OpenSSF Scorecard](https://api.securityscorecards.dev/projects/github.com/yves-vogl/moneymoney-paypal-pos-extension/badge)](https://securityscorecards.dev/viewer/?uri=github.com/yves-vogl/moneymoney-paypal-pos-extension)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Lua 5.4](https://img.shields.io/badge/Lua-5.4-blue.svg?logo=lua&logoColor=white)](https://www.lua.org/)
[![GitHub Sponsors](https://img.shields.io/github/sponsors/yves-vogl?logo=githubsponsors&logoColor=white&label=Sponsors&color=ea4aaa)](https://github.com/sponsors/yves-vogl)

---

## Dokumentation

<https://yves-vogl.github.io/moneymoney-paypal-pos-extension/>

Installation, API-Key erzeugen und häufige Fragen.

## Update-Check (optional)

Die Extension kann einmal pro 24 Stunden bei `api.github.com` nachfragen, ob ein neueres Release vorliegt. Der Check ist **standardmäßig aus**. Einschalten: im zweiten Feld **„Update-Check"** des MoneyMoney-Kontos `ein` eintragen (ebenso `an`, `on`, `true`, `1`, `ja`, `yes`; Groß-/Kleinschreibung und Leerzeichen egal). Er läuft nach dem Datenabruf; schlägt er fehl, bleibt das ohne Meldung. Details: [SECURITY.md](SECURITY.md).

## Fragen, Bugs, Ideen

- **Frage stellen** → [Q&A-Discussions](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/discussions/categories/q-a)
- **Bug oder Vorschlag** → [Issues](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/issues)
- **Sicherheitslücke (privat)** → siehe [SECURITY.md](SECURITY.md)

## Mitwirken

Code-Beiträge sind willkommen, siehe [CONTRIBUTING.md](CONTRIBUTING.md). Pull Requests gehen gegen `main`; `main` verlangt signierte Commits.

- [Verhaltenskodex](CODE_OF_CONDUCT.md)
- [Governance](GOVERNANCE.md): Rollen, Entscheidungsprozess, Bus-Factor
- [Roadmap](ROADMAP.md)

## Releases

Jedes [Release](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/releases) enthält `paypal-pos.lua` und die Prüfsumme `paypal-pos.lua.sha256`. Die Git-Tags sind GPG-signiert. Ab v1.0.2 hängt außerdem eine Build-Provenance-Attestierung am Release; so prüfst Du sie: [Installation](https://yves-vogl.github.io/moneymoney-paypal-pos-extension/installation/).

## Lizenz & Disclaimer

[MIT](LICENSE) — Copyright (c) 2026 Yves Vogl.

Dies ist ein **inoffizielles Community-Projekt**. Weder MoneyMoney GmbH noch PayPal / Zettle sind Herausgeber, Sponsor oder verantwortlich für diese Extension. Alle genannten Markennamen sind Eigentum ihrer jeweiligen Inhaber.
