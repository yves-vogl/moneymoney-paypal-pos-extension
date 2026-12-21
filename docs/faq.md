# Häufige Fragen

Die ausführliche FAQ mit bekannten Grenzen, Datenschutz und der Frage „inoffizielle vs. offizielle Extension" steht in einem Discussion-Thread im Repo, damit Du dort direkt antworten oder nachfragen kannst:

[**FAQ — Häufige Fragen, bekannte Grenzen, Sicherheit**](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/discussions/25)

## Wenn Du eine Frage hast

- **Allgemeine Frage / Erfahrungs-Austausch** → [Q&A-Discussions](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/discussions/categories/q-a)
- **Bug-Report** → [Issues](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/issues)
- **Sicherheitsschwachstelle (privat)** → [Private Vulnerability Reporting](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/security/advisories/new) (siehe auch [SECURITY.md](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/blob/main/SECURITY.md) im Repo)

## Kurzform der wichtigsten Punkte

- **Keine Telemetrie.** Die Extension spricht nur mit `oauth.zettle.com`, `purchase.izettle.com` und `finance.izettle.com`. Eine vierte Verbindung, zu `api.github.com`, gibt es nur, wenn Du den **Update-Check** einschaltest. Er ist standardmäßig aus; einschalten: im zweiten Feld „Update-Check" des Kontos `ein` eintragen. Er läuft höchstens einmal pro 24 Stunden und nach dem Datenabruf; Fehler dabei bleiben unbemerkt.
- **API-Key** bleibt in MoneyMoneys Anmelde-Daten-Verwaltung. Im `LocalStorage` von MoneyMoney speichert die Extension nur das kurzlebige Zugriffs-Token mit Händlername, Kennungen und Ablaufzeit. Das Token liegt dort nur, solange ein Abruf läuft, und wird am Ende der Sitzung entfernt; beendet MoneyMoney einen Lauf ohne diesen Schritt, bleibt es bis zur nächsten Anmeldung oder bis zum Ablauf liegen. Dazu speichert sie bei eingeschaltetem Update-Check dessen letztes Ergebnis. Den API-Key speichert sie dort nie.
- **Nur lesend.** Die Extension schreibt nichts in Dein PayPal-POS-Konto.
- **Keine GoBD-Konformität zugesichert.** Die Extension liefert Rohdaten; die buchhalterische Bewertung liegt bei Deiner Steuerberatung.
- **Inoffizielle Extension.** In MoneyMoney muss „Inoffizielle Extensions erlauben" aktiv sein. Die Git-Tags sind GPG-signiert (Maintainer-Fingerabdruck `FDE07046 A617 8E89 ADB5 7FD3 DE30 0C53 D8E1 8642`); wie Du ein Release prüfst, steht unter [Installation](installation.md).
