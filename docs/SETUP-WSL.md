# Setup: Windows + WSL + xtool + Supabase

Stand: November 2026 (Swift 6.4, Xcode 27.1, xtool 1.x, Supabase CLI 3.x, supabase-swift 2.55).
Reihenfolge einhalten – spätere Schritte bauen auf früheren auf.

| # | Was | Wo |
|---|-----|----|
| 1 | WSL 2 + Ubuntu 24.04 | PowerShell (Admin) |
| 2 | Basis-Pakete | Ubuntu |
| 3 | Swift 6.4 über swiftly | Ubuntu |
| 4 | VS Code + Extensions | Windows + Ubuntu |
| 5 | Repo klonen | Ubuntu |
| 6 | Xcode.xip + xtool + `xtool setup` | Ubuntu |
| 7 | iPad-Verbindung (siehe Hinweis in Abschnitt 7) | PowerShell + Ubuntu |
| 8 | Docker Desktop + Supabase CLI | Windows + Ubuntu |
| 9 | Supabase-Projekt (lokal + gehostet) | Ubuntu + Browser |
| 10 | Erster Lauf aufs iPad | Ubuntu + iPad |

---

## 1. WSL 2 + Ubuntu

PowerShell **als Administrator**:

```powershell
wsl --install -d Ubuntu-24.04
wsl --update
wsl -l -v          # VERSION muss 2 sein
```

Danach Ubuntu aus dem Startmenü öffnen, Benutzername und Passwort anlegen.

**Speicher für WSL** – Swift-Builds und Docker brauchen RAM. Datei `C:\Users\<du>\.wslconfig`:

```ini
[wsl2]
# etwa die Hälfte bis zwei Drittel deines RAMs
memory=10GB
swap=8GB
```

Dann `wsl --shutdown` und Ubuntu neu öffnen.

**systemd prüfen** (brauchen wir für den usbmuxd-Dienst). In Ubuntu:

```bash
cat /etc/wsl.conf       # sollte enthalten: [boot] systemd=true
```

Falls nicht: `sudo nano /etc/wsl.conf`, die zwei Zeilen eintragen, in PowerShell `wsl --shutdown`.

> **Warum?** WSL 2 ist ein echter Linux-Kernel in einer leichten VM. xtool, Swift und die Supabase CLI sind Linux-Programme und laufen dort nativ.

> **Wichtig:** Arbeite immer im Linux-Dateisystem (`~/code/...`), **nicht** unter `/mnt/c/...`. Zugriffe über `/mnt/c` gehen durch eine Übersetzungsschicht und machen Builds um ein Vielfaches langsamer.

## 2. Basis-Pakete

```bash
sudo apt update && sudo apt upgrade -y
sudo apt install -y build-essential git curl unzip pkg-config \
  libfuse2t64 usbmuxd libimobiledevice-utils
```

- `libfuse2t64`: xtool kommt als AppImage, das braucht FUSE.
- `usbmuxd`: der Dienst, über den Linux mit iPhone/iPad redet (das, was unter Windows „Apple Mobile Device Service“ ist).
- `libimobiledevice-utils`: Werkzeuge wie `ideviceinfo` zum Testen der Verbindung.

## 3. Swift 6.4 über swiftly

swiftly ist der offizielle Toolchain-Manager (wie `nvm` für Node):

```bash
cd ~
curl -O https://download.swift.org/swiftly/linux/swiftly-$(uname -m).tar.gz && \
tar zxf swiftly-$(uname -m).tar.gz && \
./swiftly init --quiet-shell-followup && \
. "${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/env.sh" && \
hash -r
```

`swiftly init` installiert die neueste Release-Toolchain. Fehlen System-Pakete, druckt es einen fertigen `apt-get install …`-Befehl – den ausführen.

```bash
swift --version     # Swift version 6.4.x
```

> **Warum swiftly?** Mit swiftly installierst du gezielt eine Swift-Version und kannst später per `swiftly install 6.5` / `swiftly use` wechseln – wichtig, damit der Compiler zur Version des Xcode-SDKs in xtool passt.

## 4. VS Code

1. VS Code **unter Windows** installieren.
2. Extension **WSL** (Microsoft) installieren.
3. In Ubuntu im Repo-Ordner `code .` – VS Code verbindet sich mit WSL (unten links „WSL: Ubuntu-24.04“).
4. Jetzt *in der WSL-Sitzung* die Extension **Swift** (swiftlang) installieren. VS Code zeigt sie als „Install in WSL“.

> **Warum so?** Die Oberfläche läuft unter Windows, aber der „VS Code Server“ mit Swift-Extension, Compiler und SourceKit-LSP läuft in Linux. Autovervollständigung und Fehler kommen also von genau der Toolchain, die auch baut.

Tipp: Öffne für die Arbeit an InkCore den Ordner `Packages/InkCore` direkt oder das Repo-Root – die Swift-Extension findet die Packages. Für die iOS-Module (InkApp, InkSync) legt xtool in `Shells/xtool` eine `.sourcekit-lsp/config.json` an, damit die Autovervollständigung das iOS-SDK kennt.

## 5. Repo klonen

```bash
git config --global user.name  "F"
git config --global user.email "deine@mail"
ssh-keygen -t ed25519 -C "wsl"          # Public Key bei GitHub hinterlegen
mkdir -p ~/code && cd ~/code
git clone git@github.com:<euer-org>/<repo>.git ink
cd ink
```

## 6. Xcode.xip + xtool

### 6a. Xcode.xip laden

Im **Windows-Browser** <https://developer.apple.com/download/all/?q=Xcode> öffnen, mit Apple-ID anmelden, **Xcode 27.1** laden (dieselbe Version später auch für die Xcode-Hülle verwenden). Danach in WSL kopieren:

```bash
cp /mnt/c/Users/<du>/Downloads/Xcode_27.1.xip ~/
```

Plane ca. 40 GB freien Platz ein (xip + Entpacken), danach kann die .xip wieder weg.

### 6b. xtool installieren

```bash
curl -fL "https://github.com/xtool-org/xtool/releases/latest/download/xtool-$(uname -m).AppImage" -o xtool
chmod +x xtool
sudo mv xtool /usr/local/bin/
xtool --help
```

Falls das AppImage wegen FUSE nicht startet: `xtool --appimage-extract` und das entpackte `squashfs-root/AppRun` verwenden, oder `libfuse2t64` nachinstallieren.

### 6c. `xtool setup`

```bash
xtool setup
```

Erst fragt xtool nach dem **Login-Modus**:

| Modus | Wann | Folgen |
|---|---|---|
| **0: API Key** | bezahltes Developer Program (99 €/Jahr) | Sign in with Apple möglich, Profile laufen 1 Jahr |
| **1: Password** | kein bezahlter Account | Kostenloses Profil: App läuft **7 Tage**, max. 3 eigene Apps gleichzeitig, **kein Sign in with Apple** |

**Empfehlung:** Ohne bezahlten Account **1: Password** wählen. Mit Developer Program: in App Store Connect → Users and Access → Integrations → **Team Keys** einen Schlüssel mit Rolle **App Manager** anlegen und die `.p8`-Datei, die Key-ID und die Issuer-ID sicher aufbewahren (nicht im Repo!). Die `.p8` gehört nach `~/.config/…`, niemals ins Repo (`*.p8` steht in `.gitignore`).

Danach fragt xtool nach dem Pfad zur xip:

```
Path to Xcode.xip: /home/<du>/Xcode_27.1.xip
```

xtool entpackt daraus das iOS-SDK und installiert es als Swift-SDK „darwin“:

```bash
swift sdk list      # → darwin
```

> **Warum geht das ohne Mac?** Der Swift-Compiler kann für jede Plattform übersetzen, er braucht nur deren Header und Bibliotheken (das SDK). Die stecken im Xcode-Archiv. Signieren und Installieren macht xtool über dieselben Protokolle wie Xcode.

## 7. iPad per USB in WSL

> **Achtung – so läuft es tatsächlich:** Die usbipd-Durchreichung unten hat für Installationen **nicht** funktioniert (hängt bei `[Connecting]`, „message was too large“). Stattdessen verwaltet Windows das iPad (App „Apple-Geräte“/iTunes) und WSL greift per Portweiterleitung auf Port 27015 zu. Die Befehle dafür stehen in `docs/WEITERMACHEN.md` (Startroutine und „No device found“). Die usbipd-Anleitung bleibt nur als Referenz stehen.

### 7a. usbipd-win (Windows)

PowerShell:

```powershell
winget install --interactive --exact dorssel.usbipd-win
```

iPad per Kabel anstecken, entsperren, dann in PowerShell **als Administrator**:

```powershell
usbipd list                       # Zeile "Apple Mobile Device" → BUSID merken, z. B. 2-3
usbipd bind --busid 2-3           # einmalig: Gerät freigeben
usbipd attach --wsl --busid 2-3 --auto-attach
```

`attach` braucht keine Admin-Rechte. `--auto-attach` hängt das iPad nach jedem Ab-/Anstecken neu an WSL an; das Fenster dafür offen lassen. Solange es an WSL hängt, sieht Windows das iPad nicht – iTunes/Apple Geräte geht in der Zeit nicht.

### 7b. In Ubuntu prüfen

```bash
lsusb | grep -i apple             # Apple, Inc. iPad
sudo systemctl start usbmuxd      # wird normalerweise per udev beim Anstecken gestartet
idevicepair pair                  # auf dem iPad "Vertrauen" tippen + Code
ideviceinfo -k DeviceName         # → Name deines iPads
xtool devices                     # xtool sieht es auch
```

Startet usbmuxd nicht automatisch: `sudo usbmuxd -f -v` in einem zweiten Terminal (zeigt auch, was schiefgeht).

### 7c. Entwicklermodus auf dem iPad

Einstellungen → Datenschutz & Sicherheit → **Entwicklermodus** einschalten, Neustart. Der Schalter erscheint oft erst nach dem ersten Installationsversuch. Mit kostenlosem Account zusätzlich: Einstellungen → Allgemein → VPN & Geräteverwaltung → deinem Entwicklerprofil vertrauen.

### 7d. Plan B, falls `AFCClient.Error.muxError` kommt

USB-Durchreichen ist bei manchen Rechnern wackelig. Dann lässt du Windows das iPad verwalten und leitest nur den usbmuxd-Port in WSL weiter:

1. `usbipd detach --busid 2-3`, „Apple Geräte“ bzw. iTunes aus dem Microsoft Store installieren, iPad verbinden.
2. In `cmd`: `ipconfig` → IPv4 des Adapters **vEthernet (WSL (Hyper-V firewall))** merken, z. B. `172.22.32.1`.
3. PowerShell (Admin), einmalig:
   ```powershell
   New-NetFirewallRule -DisplayName "WSL" -Direction Inbound -InterfaceAlias "vEthernet (WSL (Hyper-V firewall))" -Action Allow
   netsh interface portproxy set v4tov4 listenport=27015 connectaddress=127.0.0.1 connectport=27015 listenaddress=172.22.32.1
   ```
4. In Ubuntu (z. B. in `~/.bashrc`):
   ```bash
   export USBMUXD_SOCKET_ADDRESS="$(ip route list default | awk '{print $3}'):27015"
   ideviceinfo -k DeviceName
   ```

## 8. Docker Desktop + Supabase CLI

### 8a. Docker Desktop

Unter Windows installieren, dann Settings → Resources → **WSL integration** → Ubuntu-24.04 einschalten. **Kein** zusätzliches Docker in Ubuntu installieren – zwei Docker-Daemons kommen sich in die Quere.

```bash
docker run --rm hello-world
```

### 8b. Supabase CLI (als .deb)

Neueste Version auf <https://github.com/supabase/cli/releases/latest> nachsehen (Stand jetzt 3.1.0):

```bash
VER=3.1.0
curl -fLO "https://github.com/supabase/cli/releases/download/v${VER}/supabase_${VER}_linux_amd64.deb"
sudo apt install ./supabase_${VER}_linux_amd64.deb
supabase --version
```

> **Warum die CLI?** Damit lebt das Datenbankschema als Dateien im Repo (`supabase/migrations`). Jede Änderung ist eine neue, versionierte SQL-Datei – nachvollziehbar, testbar und auf jedem Rechner identisch reproduzierbar. Im Dashboard „herumklicken“ ist das Gegenteil davon.

## 9. Supabase-Projekt

### 9a. Lokal (zum Entwickeln und Testen des Schemas)

```bash
cd ~/code/ink
supabase init           # legt supabase/config.toml an; Migrationen bleiben
supabase start          # erster Start lädt Docker-Images, dauert ein paar Minuten
supabase db reset       # spielt alle Migrationen frisch ein
supabase test db        # führt supabase/tests/database/*.sql (pgTAP) aus
```

`supabase start` zeigt URLs und Schlüssel. Studio (Web-Oberfläche) läuft auf <http://localhost:54323>.

Ab jetzt gilt für jede Schemaänderung:

```bash
supabase migration new kurzer_name   # neue Datei in supabase/migrations
# SQL schreiben …
supabase db reset && supabase test db
```

### 9b. Gehostet (für die App auf dem iPad)

1. Auf <https://supabase.com/dashboard> ein Projekt anlegen (Region Frankfurt `eu-central-1`).
2. Verknüpfen und Schema hochschieben:
   ```bash
   supabase login
   supabase link --project-ref <ref-aus-der-dashboard-url>
   supabase db push --remote   # CLI 3.x: ohne --remote zielt der Befehl auf die LOKALE Datenbank
   ```
3. Dashboard → Project Settings → **API Keys**: Project-URL und **publishable key** in `Packages/InkApp/Sources/InkApp/Resources/SupabaseConfig.plist` eintragen. (Der *secret key* kommt nirgends in die App.)
4. Authentication → Sign In / Providers → **Email**: aktiv. Zum Testen kannst du „Confirm email“ kurz ausschalten, sonst musst du den Link aus der Mail öffnen.
5. Später für Sign in with Apple: Authentication → Providers → **Apple** aktivieren und unter *Client IDs* die Bundle-IDs eintragen (`…ink.dev` und später die Release-ID der Xcode-Hülle).

> **Warum gehostet fürs iPad?** Das iPad müsste sonst über dein WLAN auf Docker in WSL zugreifen (Firewall, wechselnde IPs, http statt https). Mit dem gehosteten Projekt funktioniert es überall gleich, und alle Geräte arbeiten mit denselben Daten.

## 10. Erster Lauf aufs iPad

```bash
cd ~/code/ink/Shells/xtool
# einmalig: bundleID in xtool.yml anpassen (z. B. de.deinname.ink.dev)
xtool dev
```

`xtool dev` = bauen + signieren + installieren + starten. Der erste Build lädt supabase-swift und dauert ein paar Minuten, danach geht es schnell.

**Smoke-Test in der App:**

1. „Registrieren“ mit E-Mail + Passwort → (ggf. Mail bestätigen) → „Anmelden“.
2. Tab **Canvas-Test**: mit Pencil oder Finger zeichnen → **Hochladen** → Meldung „✅ Hochgeladen …“.
3. Im Dashboard → Storage → `drawings` → Ordner mit deiner User-ID → `…aa.drawing` ist da.
4. **Leeren**, dann **Laden** → die Zeichnung ist wieder da.
5. **RLS-Test** → „✅ RLS ok: fremder Pfad abgelehnt“.
6. Tab **Account** → Abmelden → wieder Login-Bildschirm. App schließen und neu öffnen → angemeldet bleibt angemeldet (Session im Schlüsselbund).

Wenn das alles klappt, funktioniert die komplette Kette: xtool → iPad → PencilKit → Supabase Auth → Storage mit RLS.

## InkCore-Tests (ganz ohne iPad)

```bash
swift test --package-path Packages/InkCore
```

InkCore benutzt kein UIKit/SwiftData/Supabase und läuft deshalb direkt in WSL. Das ist Absicht: Die Logik mit den meisten Fallstricken (Konflikte, Block-Editor, Markdown) testest du in Sekunden statt per Installation aufs iPad.

## Fehlersuche

| Symptom | Ursache / Lösung |
|---|---|
| `xtool devices` leer | `lsusb` prüfen → `usbipd attach` erneut; `sudo systemctl restart usbmuxd`; iPad entsperrt und „Vertrauen“ getippt? |
| Hängt bei `[Connecting]`, `muxError` | Plan B (7d) |
| „Developer Mode required“ | Schritt 7c |
| App startet nach einer Woche nicht mehr | Kostenloses Profil abgelaufen → `xtool dev` erneut, oder API-Key-Modus nutzen |
| „Backend nicht konfiguriert“ in der App | `SupabaseConfig.plist` noch mit `REPLACE-ME` |
| Upload: `new row violates row-level security policy` | Pfad nicht im eigenen Ordner – Pfade immer über `StoragePath` bauen (kleingeschriebene UUID!) |
| Tabelle über die API „nicht gefunden“ | Seit 2026 brauchen neue Tabellen ein explizites `grant … to authenticated` – siehe Migration |
| Swift-Build in WSL sehr langsam | Repo liegt unter `/mnt/c` → nach `~/code` umziehen |
| `supabase start`: Docker-Fehler | Docker Desktop läuft? WSL-Integration für Ubuntu an? |
