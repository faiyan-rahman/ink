# Ink – Notiz-App für iPad, iPhone und Mac

```
Packages/
  InkCore/   Modelle, Repository-Protokolle, Last-Writer-Wins, Block-Editor, Markdown   (F)
             → reines Swift, baut + testet auch unter Linux/WSL
  InkSync/   supabase-swift, Auth, Storage, später Offline-Queue (SwiftData) + Realtime  (F)
  InkApp/    ALLE SwiftUI-Views                                                        (E + F)
Shells/
  Xcode/     Es Hülle: XcodeGen, Mac Catalyst, Icon, TestFlight                          (E)
  xtool/     Fs Hülle: Package.swift + xtool.yml, @main → RootView()                     (F)
supabase/
  migrations/   SQL-Schema (eine Datei pro Änderung)
  tests/        pgTAP-Tests für RLS
docs/
  SETUP-WSL.md  Fs Einrichtung Schritt für Schritt
  BACKEND.md    Sync- und Sicherheitsentscheidungen
```

Abhängigkeiten zeigen nur nach unten: `Shell → InkApp → InkSync → InkCore`. Views kennen Supabase nicht, sondern nur die Protokolle aus InkCore.

## Häufige Befehle

```bash
swift test --package-path Packages/InkCore      # Logik-Tests (WSL oder Mac)
supabase db reset && supabase test db           # Schema neu einspielen + RLS-Tests
cd Shells/xtool && xtool dev                    # F: bauen + aufs iPad
```

## Regeln für InkApp (damit es in Xcode UND xtool baut)

- Nur SwiftUI; UIKit/PencilKit nur über `UIViewRepresentable`.
- Ressourcen über `resources:` in `Package.swift` und `Bundle.module` – keine `.xcassets`, keine Storyboards.
- Nur Quellcode-Abhängigkeiten (kein `binaryTarget`).
- Mac-Spezielles in `#if targetEnvironment(macCatalyst)`.
- Unterschiede zwischen den Hüllen über `RootOptions`, nicht über `#if`.
- `Package.resolved` committen, damit beide dieselben Paketversionen bauen.

## Für E: Xcode-Hülle anbinden

In `Shells/Xcode/project.yml` (XcodeGen) die lokalen Packages eintragen:

```yaml
packages:
  InkApp:
    path: ../../Packages/InkApp
targets:
  Ink:
    dependencies:
      - package: InkApp
```

Einstieg:

```swift
@main struct InkReleaseApp: App {
    var body: some Scene {
        WindowGroup { RootView(options: RootOptions(appleSignInEnabled: true)) }
    }
}
```

Entitlement `com.apple.developer.applesignin = [Default]` und die Capability „Sign in with Apple“ für die Release-Bundle-ID. Bitte dieselbe Xcode-Version wie F in xtool (27.1).
