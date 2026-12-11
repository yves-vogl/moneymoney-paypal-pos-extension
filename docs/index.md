# MoneyMoney PayPal POS Extension

Diese Extension ergänzt **MoneyMoney** um **PayPal POS** (ehemals Zettle) als Kontotyp. Karten-Umsätze, Rückerstattungen, Gebühren und Auszahlungen erscheinen direkt in MoneyMoney.

## Einrichtung

1. **[Installation](installation.md)** — Download, „Inoffizielle Extensions erlauben", Datei in den Extensions-Ordner.
2. **[API-Key erzeugen](api-key.md)** — neuer Zettle-API-Key mit den Scopes `READ:PURCHASE` und `READ:FINANCE`.

Bekannte Grenzen und Datenschutz stehen in den [Häufigen Fragen](faq.md).

## Was MoneyMoney anzeigt

- **Karten-Umsätze** als einzelne Buchungen. Der Verwendungszweck nennt Brutto, MwSt (bei mehreren Sätzen je Satz), Trinkgeld, Netto, Kartentyp und Zahlungsart sowie die Belegnummer.
- **Rückerstattungen** als eigene Buchungen. Liegt der Original-Beleg im selben Abrufzeitraum, nennt der Verwendungszweck seine Belegnummer, sonst die UUID.
- **Gebühren** je Zahlung. Lässt sich eine Gebühr eines Tages keiner Zahlung zuordnen, bucht die Extension alle Gebühren dieses Tages als eine Sammelbuchung.
- **Auszahlungen** als eigene Buchungen.
- **Saldo**: beglichener und offener Saldo getrennt.

## Voraussetzungen

- macOS mit MoneyMoney
- ein PayPal-POS-/Zettle-Geschäftskonto; Umsätze in anderen Währungen als EUR werden übergangen

## Stand

Die Extension wird gepflegt; geplante Arbeiten stehen in der [Roadmap](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/blob/main/ROADMAP.md), Versionen auf der [Releases-Seite](https://github.com/yves-vogl/moneymoney-paypal-pos-extension/releases).
