# Screenshots queue

The two PNGs in this folder are 1x1 transparent placeholders, so
`docs/installation.md` does not embed them. Capture the real screenshots
first, then add the image reference back to that page.

| Filename                               | Captures                                                                                  | Status      |
| -------------------------------------- | ----------------------------------------------------------------------------------------- | ----------- |
| `inoffizielle-extensions-erlauben.png` | Switch "Inoffizielle Extensions erlauben" in MoneyMoney → Einstellungen → Erweiterungen    | placeholder |
| `help-menu-extensions-folder.png`      | Menu item "Hilfe → Zeige Datenbank im Finder" in MoneyMoney (label per the MoneyMoney API docs) | placeholder |

To replace a placeholder:

1. Capture the screenshot in current-stable MoneyMoney (the probes in
   ADR-0003 ran on 2.4.x; older releases may label menus differently).
2. Save the PNG at the same path (overwriting the 1x1 placeholder).
3. Commit with the conventional message `docs(img): capture <filename>`.
4. Embed it in `docs/installation.md`, e.g.
   `![alt text](img/<filename>)`.
