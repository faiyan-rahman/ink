# Weitermachen – Stand und Startroutine

## Stand (24.12.2026)

| Erledigt | |
|---|---|
| ✅ WSL 2 + Ubuntu 24.04, `.wslconfig` | |
| ✅ Swift 6.4.2 + Abhängigkeiten | |
| ✅ GitHub: `gh` angemeldet, SSH-Schlüssel, Repo gepusht | |
| ✅ xtool + `xtool setup` (Xcode 27.1 SDK) | |
| ✅ iPad-Verbindung über iTunes + Weiterleitung (Port 27015) | |
| ✅ **Erste App auf dem iPad** („Ink Dev“) | |
| ✅ Docker Desktop + WSL-Integration | |
| ✅ Supabase CLI, lokal (23/23 Tests), gehostet „EsroNote“ | |
| ✅ Login in der App funktioniert | |

## Aufhören (Feierabend)

1. Arbeit sichern (Ubuntu):
   ```bash
   cd ~/code/ink
   git status
   git add -A
   git commit -m "Kurze Beschreibung"
   git push
2. Lokales Supabase stoppen (Daten bleiben erhalten): supabase stop
3. Ubuntu-Fenster schließen. Optional in PowerShell wsl --shutdown (gibt den RAM frei).
4. Docker Desktop: Rechtsklick aufs Wal-Symbol unten rechts → Quit Docker Desktop (optional).
5. iPad abstecken – jederzeit möglich.

Startroutine für jede Session

1. iPad per Kabel an den Laptop, entsperren.
2. Nur nach einem Windows-Neustart – Admin-PowerShell, Weiterleitung auffrischen:
$ip = (Get-NetIPAddress -InterfaceAlias "vEthernet (WSL (Hyper-V firewall))" -AddressFamily IPv4).IPAddress
netsh interface portproxy reset
netsh interface portproxy add v4tov4 listenport=27015 listenaddress=$ip connectport=27015 connectaddress=127.0.0.1
3. Ubuntu öffnen:
cd ~/code/ink
git pull
ideviceinfo -k DeviceName       # iPad erreichbar?
4. App bauen und aufs iPad: cd Shells/xtool && xtool dev
5. Nur für Datenbank-Arbeit: Docker Desktop starten, dann cd ~/code/ink && supabase start.
6. VS Code: im Repo-Ordner code .

Supabase-CLI 3.x: Befehle zielen standardmäßig auf die lokale Datenbank. Fürs gehostete Projekt (EsroNote) immer --remote anhängen:
supabase migration list --remote, supabase db push --remote (ältere Variante: --linked).

Gehostetes Projekt pausiert: Kostenlose Supabase-Projekte werden nach ca. 1 Woche ohne Nutzung pausiert. Symptom: CLI meldet Connection terminated due to connection timeout, die App kann sich nicht anmelden. Lösung: Dashboard → Projekt → Restore project, ein paar Minuten warten.

Wenn ideviceinfo „No device found“ meldet:
- Ubuntu: timeout 3 bash -c '</dev/tcp/172.26.112.1/27015' && echo OFFEN || echo ZU
- ZU → Firewall-Regel (Admin-PowerShell, einmalig):
Remove-NetFirewallRule -DisplayName "WSL usbmuxd" -ErrorAction SilentlyContinue
New-NetFirewallRule -DisplayName "WSL usbmuxd" -Direction Inbound -Protocol TCP -LocalPort 27015 -RemoteAddress 172.16.0.0/12 -Action Allow
- OFFEN, aber kein Gerät → iPad abstecken, entsperren, anstecken; ggf. „Vertrauen“.
- IP geändert → Schritt 2 der Startroutine.

Alle 7 Tage (kostenloser Account): xtool dev erneut, sonst startet die App nicht mehr.

Offen – in dieser Reihenfolge

1. Schema ins gehostete Projekt: supabase db push --remote (spielt auch die Profil-Nachtragung 20261224120000_backfill_profiles.sql ein), danach supabase migration list --remote → beide Migrationen stehen unter „Remote“.
2. Smoke-Test zu Ende: in der App Zeichnen → Hochladen → Leeren → Laden → RLS-Test; im Dashboard unter Storage → drawings deinen Ordner prüfen.
3. InkCore-Tests: swift test --package-path Packages/InkCore
4. „Confirm email“ im Dashboard vor einer echten Veröffentlichung wieder einschalten.

Danach: Offline-Queue + Repositories in InkSync, dann Bibliothek (Ordner/Notizbücher).
