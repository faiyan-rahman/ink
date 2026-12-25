# Ink – Notiz-App für iPad, iPhone und Mac

```
Packages/
  InkCore/   Modelle, Repository-Protokolle, Last-Writer-Wins, Block-Editor, Markdown
             → reines Swift, baut + testet auch unter Linux/WSL
  InkSync/   supabase-swift, Auth, Storage, später Offline-Queue (SwiftData) + Realtime
  InkApp/    ALLE SwiftUI-Views
Shells/
  Xcode/     (noch leer) spätere Hülle: XcodeGen, Mac Catalyst, Icon, TestFlight – braucht macOS
  xtool/     Haupt-Hülle: Package.swift + xtool.yml, @main → RootView()
supabase/
  migrations/   SQL-Schema (eine Datei pro Änderung)
  tests/        pgTAP-Tests für RLS
docs/
  SETUP-WSL.md     Einrichtung Schritt für Schritt (Windows/WSL/xtool/iPad/Supabase)
  BACKEND.md       Sync- und Sicherheitsentscheidungen
  WEITERMACHEN.md  Start/Stopp-Routine und offene Punkte
```

Abhängigkeiten zeigen nur nach unten: `Shell → InkApp → InkSync → InkCore`. Views kennen Supabase nicht, sondern nur die Protokolle aus InkCore.

## Häufige Befehle

```bash
swift test --package-path Packages/InkCore      # Logik-Tests (WSL oder Mac)
supabase db reset && supabase test db           # lokal: Schema neu einspielen + RLS-Tests
supabase db push --remote                       # Migrationen ins gehostete Projekt
cd Shells/xtool && xtool dev                    # bauen + aufs iPad
```

## Regeln für InkApp (damit es in Xcode UND xtool baut)

- Nur SwiftUI; UIKit/PencilKit nur über `UIViewRepresentable`.
- Ressourcen über `resources:` in `Package.swift` und `Bundle.module` – keine `.xcassets`, keine Storyboards.
- Nur Quellcode-Abhängigkeiten (kein `binaryTarget`).
- Mac-Spezielles in `#if targetEnvironment(macCatalyst)`.
- Unterschiede zwischen den Hüllen über `RootOptions`, nicht über `#if`.
- `Package.resolved` committen, damit alle Hüllen dieselben Paketversionen bauen.

## Später: Xcode-Hülle anbinden (braucht macOS)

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

Entitlement `com.apple.developer.applesignin = [Default]` und die Capability „Sign in with Apple“ für die Release-Bundle-ID. Dieselbe Xcode-Version verwenden wie das SDK in xtool (27.1).
