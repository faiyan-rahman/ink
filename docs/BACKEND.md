# Backend & Sync: Entscheidungen und warum

## Datenmodell

Alle Tabellen (`profiles`, `folders`, `notebooks`, `pages`, `pdf_documents`, `fonts`, `notes`, `calendar_events`) haben dieselben Spalten für den Sync:

| Spalte | Wer setzt sie | Wofür |
|---|---|---|
| `id uuid` | **Gerät** | Offline anlegen, sofort verknüpfen (Seite → Notizbuch), Upload ist idempotent (`upsert`) |
| `owner_id` | Default `auth.uid()` | RLS: jede Zeile gehört genau einer Person |
| `version bigint` | **Server** (Trigger) | +1 bei jedem Schreiben. Optimistisches Sperren: `update … where version = <was ich kannte>` |
| `updated_at` | **Server** (Trigger) | Sync-Cursor: „gib mir alles mit `updated_at > letzter Sync`“ |
| `client_updated_at` | **Gerät** | Wann die Person die Änderung gemacht hat → entscheidet Last-Writer-Wins |
| `deleted_at` | Gerät | Soft-Delete. Echte Löschungen würden andere Geräte nie erfahren |

Warum zwei Zeitstempel? `updated_at` sagt „wann kam es beim Server an“ (verlässlich, eine Uhr), `client_updated_at` sagt „wann wurde es gemacht“ (zählt für die Person). Wer drei Tage offline im Zug schreibt, lädt *heute* hoch – fair ist aber, die Uhrzeit der Änderung zu vergleichen.

## Konflikte: Last-Writer-Wins pro Zeile

Umgesetzt in `InkCore/Sync/ConflictResolution.swift` (`LastWriterWins.decide`) und getestet in `SyncTests.swift`.

```
lokale Änderung (basiert auf version = 3)
        │
        ▼
update pages set … where id = X and version = 3
        │
   1 Zeile geändert? ──ja──► fertig (Server macht version = 4)
        │ nein
        ▼
Serverstand holen → LastWriterWins.decide(local, server)
   ├─ .push(rebased, expectedVersion: 5)   lokal später geändert → nochmal versuchen
   ├─ .acceptServer(server)                Server später → lokal überschreiben
   └─ .upToDate                            war schon drin (Antwort ging verloren)
```

Bei Seiten heißt das: die ganze Zeichnung gewinnt oder verliert. Für eine Person mit mehreren Geräten ist das fast immer richtig. Wenn später wirklich zwei Geräte gleichzeitig auf derselben Seite schreiben, ist der nächste Schritt: Striche statt Seiten zusammenführen (PKDrawing kann `appending`).

Grenze: Geht eine Geräteuhr falsch, stimmt LWW nicht. Später ggf. Hybrid Logical Clock.

## Echtzeit

- **Striche:** privater Broadcast-Kanal `page:<uuid>` pro Seite (`InkCore/Sync/StrokeDelta.swift`). Nur fertige Striche, keine Einzelpunkte. Die RLS-Policies auf `realtime.messages` erlauben Senden/Empfangen nur, wenn dir die Seite gehört. Client: `supabase.channel(RealtimeTopic.page(id)) { $0.isPrivate = true }`.
- **Seite sichern (umgesetzt, `PageBackup`):** nach einer Schreibpause von 20 s, beim Schließen und beim App-Wechsel die `InkCodec`-Datei nach Storage (`drawings/<owner>/<page>.drawing`, upsert), dann `drawing_path` in der `pages`-Zeile setzen. Fehlt die Datei auf dem Gerät, kommt sie zurück. Hat ein Gerät den Cloud-Stand nie gesehen, werden die Striche zusammengeführt statt überschrieben. Grenze bis Phase C: Schreiben zwei Geräte abwechselnd auf derselben Seite, gewinnt der letzte Upload.
- **Live-Übertragung (Phase C, noch offen):** Nach dem Upload steigt `version` der `pages`-Zeile. Andere Geräte laden neu, wenn `version` größer ist als die, auf der ihre Deltas basieren.
- **Bibliothek:** Postgres Changes auf allen Tabellen (Publication `supabase_realtime`). RLS gilt auch dort.

## Sicherheit

- **RLS überall**, Policy `(select auth.uid()) = owner_id`. Das `select` drumherum sorgt dafür, dass Postgres `auth.uid()` einmal pro Abfrage statt einmal pro Zeile berechnet.
- **Explizite GRANTs:** Seit 2026 werden neue Tabellen in `public` nicht mehr automatisch an die Data API freigegeben. Die Migration gibt nur `authenticated` Rechte, `anon` gar keine.
- **Zusammengesetzte Fremdschlüssel** `(folder_id, owner_id) → folders(id, owner_id)`: FK-Prüfungen umgehen RLS. Mit einfachem FK könnte B ein Notizbuch in den Ordner von A legen, wenn B die ID errät. Der Test `01_rls.test.sql` prüft genau das.
- **Storage-Pfade** beginnen mit der User-ID **in Kleinbuchstaben**. Swift's `uuidString` ist groß → nur über `StoragePath` bauen.
- **Trigger-Funktionen** liegen im Schema `private` (nicht über die API erreichbar) und haben `set search_path = ''`.

## Später

- Hart löschen: Edge Function oder `pg_cron`, die Zeilen mit `deleted_at < now() - 30 days` samt Storage-Dateien entfernt.
- Volltextsuche in Notizen: generierte `tsvector`-Spalte aus `blocks`.
- Teilen zwischen Nutzern: Tabelle `shares` + Policies mit `exists (select 1 from shares …)`.
