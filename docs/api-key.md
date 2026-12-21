# API-Key erzeugen

Die Extension meldet sich bei PayPal POS / Zettle mit einem API-Key an (JWT-Bearer-Assertion). Der Key braucht zwei Berechtigungen:

- `READ:PURCHASE` — Karten-Umsätze und Refunds lesen
- `READ:FINANCE` — Gebühren, Auszahlungen und Salden lesen

## Schritt für Schritt

1. Öffne <https://my.zettle.com/apps/api-keys> in Deinem Zettle-Geschäfts-Account. Dieser Link füllt Name und beide Scopes vor: <https://my.zettle.com/apps/api-keys?name=MoneyMoney&scopes=READ:PURCHASE+READ:FINANCE>.

2. Erzeuge einen neuen API-Key. Aktiviere dabei **beide** Scopes:
   - `READ:PURCHASE`
   - `READ:FINANCE`

3. Kopiere den angezeigten Key sofort und bewahre ihn sicher auf. Hast Du ihn nicht mehr, erzeuge einen neuen.

4. Wechsle zurück zu MoneyMoney, wähle **Konto hinzufügen → PayPal POS** und füge den Key in das Feld **API-Key** ein.

   > Das zweite Feld **„Update-Check"** kannst Du leer lassen: Die Extension fragt dann nirgends nach neuen Releases. Willst Du einen Hinweis auf neue Versionen, trage `ein` ein (ebenso `an`, `on`, `true`, `1`, `ja`, `yes`). Dann fragt sie höchstens einmal pro 24 Stunden bei `api.github.com` nach; die Abfrage läuft nach dem Datenabruf, Fehler dabei bleiben unbemerkt.

## Sicherheit

- Den API-Key speichert MoneyMoney in seiner Anmelde-Daten-Verwaltung. Die Extension legt im `LocalStorage` von MoneyMoney nur das damit abgerufene, kurzlebige Zugriffs-Token mit Händlername, Kennungen und Ablaufzeit ab, nie den Key selbst. Das Token liegt dort nur, solange ein Abruf läuft, und wird am Ende der Sitzung entfernt. Beendet MoneyMoney einen Lauf, ohne die Sitzung abzuschließen, bleibt es bis zur nächsten Anmeldung oder bis zum Ablauf liegen.
- Der Key wird nicht geloggt und steht in keiner Fehlermeldung.
- Die Extension liest nur; sie schreibt nichts in Dein PayPal-POS-Konto.

## Key zurückziehen

Falls Du den Key nicht mehr verwenden willst, kannst Du ihn jederzeit auf <https://my.zettle.com/apps/api-keys> deaktivieren. Danach das MoneyMoney-Konto entfernen und ggf. mit einem neuen Key neu hinzufügen.
