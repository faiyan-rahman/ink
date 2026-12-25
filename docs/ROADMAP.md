# EsroNote – Roadmap

Stand: 25.12.2026. Reihenfolge nach Wirkung: erst Datensicherheit und Fundament, dann Funktionen, die darauf aufbauen.

| Phase | Inhalt | Status |
|---|---|---|
| **A · Schreibwerkzeuge** | Stifte, Radierer, Pipette, Stärke in mm, Stabilisierung · **Seiten 2.0** (mehrere Seiten, Deckblatt, Formate, Oxford-Papier, Papierfarben) · Text, Bilder, Lern-Timer · verschiebbare Leiste, Lasso, Formerkennung · Lineal, Haftnotizen, Laser · eigene ausgeschnittene Sticker | gebaut, Test auf dem iPad offen |
| **B · Echte Notizbücher** | **Seiten in die Cloud** (Storage, Backup + Wiederherstellung) · Register/Inhaltsverzeichnis, Lesezeichen, PDF-Export (druckfertig) | gebaut, Test auf dem iPad offen |
| **C · Live-Übertragung** ⭐ | iPad → iPhone live, „Folgen“-Modus, Präsenz („iPad schreibt gerade …“), Seiten von zwei Geräten zusammenführen. Mac folgt mit Phase J. | gebaut, Test auf zwei Geräten offen |
| **D · Premium-Optik** | 3D-Notizbücher, 20+ Cover (eigenes Foto), Lieblingsplaneten, eigene Planeten, Haptik, Übergänge | gebaut, Test auf dem iPad offen |
| **E · PDFs & Dokumente** | PDF-Bereich neben Notizbüchern, auf PDFs schreiben, Suche und Textauswahl, Seite an Seite, Word → PDF (PDF → Word: externer Dienst, später) | gebaut, Test auf dem iPad offen |
| **F · Lernwerkzeuge** | Lernkarten mit Zeichenfenster, Lasso → Karte, Gewohnheiten als Jahresbild, Tagesaufgaben, Lernplaner, Erinnerungen (lokal), Wissenskarte | gebaut, Test offen |
| **F+ · Belohnungen** | Kartenpäckchen mit Seltenheiten und Doppelten, Album, Vitrine mit Figuren und Artefakten, Lernwochen · Wettbewerb mit Freunden (braucht TestFlight, Phase J) | Päckchen gebaut, Freunde offen |
| **G · Unendliches Whiteboard** | endlose Fläche, Übersichtskarte, gekachelte Darstellung | |
| **H · Gemeinsam lernen** | Teilen, live zusammen schreiben, Cursor der anderen | |
| **I · Integrationen** | Apple Kalender/Erinnerungen, Google Kalender, automatische Tagesplanung + Benachrichtigungen, Spotify (später) | |
| **J · Plattformen & Veröffentlichung** | Mac-App (Catalyst), TestFlight, App Store | |

## Entscheidungen, die noch anstehen
- **Apple Developer Program (99 €/Jahr):** nötig für Push-Benachrichtigungen, TestFlight, Sign in with Apple und Apps ohne 7-Tage-Grenze. Spätestens vor Phase I.
- **Mac:** Mac Catalyst braucht macOS (geliehener/gemieteter Mac oder CI). Phase J.
- **PDF → Word:** nur mit externem Dienst sinnvoll (Kosten). Phase E.

## Arbeitsweise
Pro Sitzung ein abgeschlossener Schritt: Claude baut, F installiert (`xtool dev`) und testet auf dem iPad, Rückmeldung → nächster Schritt.
