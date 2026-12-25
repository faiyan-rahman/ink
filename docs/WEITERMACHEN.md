# Weitermachen – Stand und Startroutine

## Stand (25.12.2026)

✅ Setup komplett: App baut und läuft auf dem iPad, Login + Storage-Upload/-Download + RLS-Test ok, beide Migrationen remote, InkCore-Tests laufen lokal.

## Startroutine

1. **iPad** per Kabel anstecken, entsperren.
2. **Ubuntu:** `cd ~/code/ink`, dann `git pull`, dann `ideviceinfo -k DeviceName` (iPad erreichbar?)
3. App aufs iPad: `cd Shells/xtool && xtool dev`
4. Nur für Datenbank-Arbeit: **Docker Desktop** starten, dann `cd ~/code/ink && supabase start`.

## Aufhören

    cd ~/code/ink
    git add -A
    git commit -m "Kurze Beschreibung"
    git push
    supabase stop        # nur falls gestartet

## Wenn etwas nicht geht

| Problem | Lösung |
|---|---|
| `ideviceinfo`: No device found | iPad entsperren, neu anstecken. Windows-App „Apple-Geräte“ muss das iPad zeigen. Test: `timeout 3 bash -c '</dev/tcp/127.0.0.1/27015' && echo OFFEN \|\| echo ZU` |
| iPad fehlt in „Apple-Geräte“ | Admin-PowerShell: `usbipd list` → steht das iPad auf *Shared*: `usbipd unbind --all`. Anderes Kabel/Port probieren. |
| Fenster von „Apple-Geräte“ geht nicht auf | Vorschau in der Taskleiste anklicken, dann **Alt+Leertaste**, **X** |
| xtool: `X-Apple-I-MD-M` not found | xtool aktualisieren (Befehl aus SETUP-WSL 6b), dann `xtool auth login` (Password) |
| xtool: `no current IOS devices on this team` | `xtool dev` nochmal, ggf. 1–2 Minuten warten |
| App startet nicht mehr | Alle 7 Tage `xtool dev` (kostenloser Account) |
| Supabase: `connection timeout` | Projekt pausiert (nach ~1 Woche ohne Nutzung): Dashboard → **Restore project** |
| Supabase-Befehl trifft die falsche DB | Fürs gehostete Projekt immer `--remote` anhängen |

**Netzwerk:** WSL läuft inzwischen im „mirrored“-Modus – Ubuntu erreicht den Apple-Dienst direkt über `127.0.0.1:27015` (`USBMUXD_SOCKET_ADDRESS` in `~/.bashrc`). Die alte `netsh portproxy`-Weiterleitung wird nicht mehr gebraucht.

## Offen

Der aktuelle Plan steht in `docs/ROADMAP.md`. Als Nächstes: Handschrift-Backup auf dem iPad prüfen, dann die fehlenden Werkzeuge aus Phase A.

„Confirm email“ im Dashboard vor einer Veröffentlichung wieder einschalten.
