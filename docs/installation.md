# Installation

## 1. Aktuelles Release herunterladen

Öffne die [Releases-Seite](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/releases) und lade die `paypal-pos.lua`-Datei aus dem aktuellen Release per Klick auf **↓ Download** herunter.

Optional: Mit `paypal-pos.lua.sha256` prüfst Du die Datei auf Übertragungsfehler (`shasum -a 256 -c paypal-pos.lua.sha256`). Die Git-Tags sind GPG-signiert; in einem Klon des Repositories prüfst Du das mit `git verify-tag vX.Y.Z`, sobald der Maintainer-Schlüssel (Fingerabdruck `FDE07046 A617 8E89 ADB5 7FD3 DE30 0C53 D8E1 8642`) in Deinem Schlüsselbund liegt.

### Herkunft prüfen (Build-Provenance)

Ab Version v1.0.2 erzeugt der Release-Workflow zu jedem Release eine signierte Build-Provenance-Attestierung (GitHub Artifact Attestation). Sie belegt, dass die `paypal-pos.lua` vom Release-Workflow dieses Repositories aus dem getaggten Commit gebaut wurde. Die `.sha256`-Datei kann das nicht: Sie liegt neben dem Download und erkennt nur Übertragungsfehler, keine ausgetauschte Datei.

Prüfen kannst Du das mit der [GitHub CLI](https://cli.github.com/) (`gh`), im Ordner mit der heruntergeladenen Datei:

```sh
gh attestation verify paypal-pos.lua -R yves-vogl/moneymoney-paypal-pos-extension
```

Bei Erfolg meldet `gh` die Verifikation samt Workflow und Commit. Für frühere Releases gibt es keine Attestierung; dort bleiben `.sha256` und signierter Tag.

## 2. Extensions-Ordner in MoneyMoney öffnen

Rufe in MoneyMoney die Menüfunktion **Hilfe → Zeige Datenbank im Finder** auf. Der Finder öffnet das MoneyMoney-Datenverzeichnis; eigene Extensions gehören in dessen Ordner **Extensions**.

## 3. Datei in den Extensions-Ordner kopieren

Lege die heruntergeladene `paypal-pos.lua`-Datei in den Ordner **Extensions**. MoneyMoney übernimmt Änderungen in diesem Ordner sofort.

## 4. Inoffizielle Extensions erlauben

Öffne in MoneyMoney **Einstellungen → Erweiterungen** und aktiviere den Schalter **„Inoffizielle Extensions erlauben"**.

> Diese Extension ist nicht im offiziellen MoneyMoney-Katalog und trägt keine MoneyMoney-Signatur; deshalb muss der Schalter aktiv sein. Hintergründe stehen in den [Häufigen Fragen](faq.md).

## 5. Konto hinzufügen

Wähle in MoneyMoney **Konto hinzufügen → PayPal POS** und füge Deinen API-Key in das Feld **API-Key** ein. Das Feld **Update-Check** kannst Du leer lassen (siehe [API-Key erzeugen](api-key.md)).

Du hast noch keinen API-Key? → [API-Key erzeugen](api-key.md).

## Fertig

Beim nächsten Abruf holt MoneyMoney Deine Karten-Umsätze, Rückerstattungen, Gebühren und Auszahlungen aus PayPal POS. Die Extension lädt höchstens die letzten 90 Tage; ältere Umsätze erscheinen nicht.

Wenn etwas nicht klappt, schau in die [Häufigen Fragen](faq.md) oder eröffne ein [Issue](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/issues).
