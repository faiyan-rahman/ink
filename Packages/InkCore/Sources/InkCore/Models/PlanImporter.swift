import Foundation

/// Liest einen Lernplan aus freiem Text, z. B. einer lernplan.md oder einer Nachricht.
/// Erkennt Datum, Uhrzeit und Dauer in vielen Schreibweisen. Was nicht eindeutig ist,
/// wird nicht geraten, sondern als „nicht erkannt“ gezeigt.
public enum PlanImporter {
    public struct Item: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public var title: String
        /// Mit Uhrzeit: ein Termin im Lernplan.
        public var start: Date?
        public var minutes: Int
        public var isExam: Bool
        /// Ohne Uhrzeit: eine Aufgabe an diesem Tag (`nil` = ohne Datum).
        public var day: String?

        public var isTask: Bool { start == nil }

        public static func == (a: Item, b: Item) -> Bool {
            a.title == b.title && a.start == b.start && a.minutes == b.minutes && a.isExam == b.isExam && a.day == b.day
        }
    }

    public struct Result: Equatable, Sendable {
        public var items: [Item] = []
        /// Zeilen mit Inhalt, die nichts ergeben haben.
        public var ignored: [String] = []
    }

    /// Diese Vorlage kann man Claude geben. Der Text darunter wird zuverlässig erkannt.
    public static let template = """
    Schreibe meinen Lernplan genau in diesem Format, eine Zeile pro Eintrag, ohne Tabelle:

    ## 15.01.2027
    - 16:00-17:30 Mathe: Integrale wiederholen
    - 18:00 (45 min) Englisch Vokabeln
    - [ ] Skript Kapitel 3 lesen

    ## 20.01.2027
    - 09:00-11:00 Klausur Mathe

    Regeln: Datum als TT.MM.JJJJ in einer eigenen Überschrift. Mit Uhrzeit wird es ein Termin, \
    mit [ ] eine Aufgabe. Prüfungen enthalten das Wort Klausur oder Prüfung.
    """

    private static let defaultMinutes = 60
    private static let examWords = ["klausur", "prüfung", "pruefung", "exam", "abgabe", "testat"]
    private static let months: [String: Int] = [
        "januar": 1, "january": 1, "jan": 1, "februar": 2, "february": 2, "feb": 2,
        "märz": 3, "maerz": 3, "march": 3, "mär": 3, "mar": 3, "april": 4, "apr": 4,
        "mai": 5, "may": 5, "juni": 6, "june": 6, "jun": 6, "juli": 7, "july": 7, "jul": 7,
        "august": 8, "aug": 8, "september": 9, "sep": 9, "sept": 9,
        "oktober": 10, "october": 10, "okt": 10, "oct": 10,
        "november": 11, "nov": 11, "dezember": 12, "december": 12, "dez": 12, "dec": 12,
    ]
    /// Nach `Calendar.weekday`: Sonntag = 1.
    private static let weekdays: [String: Int] = [
        "montag": 2, "monday": 2, "mo": 2, "mon": 2,
        "dienstag": 3, "tuesday": 3, "di": 3, "tue": 3,
        "mittwoch": 4, "wednesday": 4, "mi": 4, "wed": 4,
        "donnerstag": 5, "thursday": 5, "do": 5, "thu": 5,
        "freitag": 6, "friday": 6, "fr": 6, "fri": 6,
        "samstag": 7, "saturday": 7, "sa": 7, "sat": 7,
        "sonntag": 1, "sunday": 1, "so": 1, "sun": 1,
    ]

    public static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> Result {
        var result = Result()
        var contextDay: DateComponents?

        for rawLine in text.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || isTableRule(trimmed) { continue }

            let isHeading = trimmed.hasPrefix("#")
            var line = cleaned(trimmed)
            let isCheckbox = removeCheckbox(&line)
            line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            let date = takeDate(&line, now: now, calendar: calendar)
            if let date { contextDay = date }

            // Überschrift mit Datum legt nur den Tag für die folgenden Zeilen fest.
            if isHeading, date != nil { continue }

            let time = takeTime(&line)
            let duration = takeDuration(&line)
            let title = titleText(line)
            let isExam = examWords.contains { title.lowercased().contains($0) }

            guard !title.isEmpty else {
                if date == nil, time == nil, !isHeading { result.ignored.append(trimmed) }
                continue
            }
            if isHeading { continue } // Überschrift ohne Datum, z. B. "Woche 1"

            let day = date ?? contextDay
            let minutes = time?.minutes ?? duration ?? defaultMinutes

            if !isCheckbox, let day, let hour = time?.hour ?? (isExam ? 9 : nil) {
                var parts = day
                parts.hour = hour
                parts.minute = time?.minute ?? 0
                if let start = calendar.date(from: parts) {
                    result.items.append(Item(title: title, start: start, minutes: minutes, isExam: isExam, day: nil))
                    continue
                }
            }
            if let day {
                result.items.append(Item(title: title, start: nil, minutes: minutes, isExam: isExam, day: dayString(day)))
            } else if isCheckbox {
                result.items.append(Item(title: title, start: nil, minutes: minutes, isExam: isExam, day: nil))
            } else {
                result.ignored.append(trimmed)
            }
        }
        return result
    }

    private static func dayString(_ c: DateComponents) -> String {
        String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func isTableRule(_ line: String) -> Bool {
        !line.isEmpty && line.allSatisfy { "|-:= ".contains($0) }
    }

    /// Markdown-Zeichen weg, Tabellenspalten werden zu Leerzeichen.
    private static func cleaned(_ line: String) -> String {
        var text = line
        while let first = text.first, "#>".contains(first) { text.removeFirst() }
        text = text.replacingOccurrences(of: "|", with: " ")
        text = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
        text = text.replacingOccurrences(of: "`", with: "")
        text = text.trimmingCharacters(in: .whitespaces)
        if let match = firstMatch("^(?:[-*•+]|\\d+[.)])\\s+", in: text), !isDateLike(text) {
            text.removeSubrange(match.range)
        }
        return text
    }

    /// "15.01. Mathe" darf nicht als Aufzählung "15." gelten.
    private static func isDateLike(_ text: String) -> Bool {
        firstMatch("^\\d{1,2}\\.\\d{1,2}\\.?", in: text) != nil
            || firstMatch("^\\d{1,2}\\.\\s*[A-Za-zÄÖÜäöü]{3}", in: text).map { match in
                months[match.text.filter(\.isLetter).lowercased().prefix(3).description] != nil
                    || months.keys.contains { $0.hasPrefix(match.text.filter(\.isLetter).lowercased()) }
            } ?? false
    }

    private static func removeCheckbox(_ line: inout String) -> Bool {
        guard let match = firstMatch("^\\[[ xX]?\\]\\s*", in: line) else { return false }
        line.removeSubrange(match.range)
        return true
    }

    // MARK: Datum

    private static func takeDate(_ line: inout String, now: Date, calendar: Calendar) -> DateComponents? {
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        // 2027-01-15
        if let m = firstMatch("\\b(\\d{4})-(\\d{1,2})-(\\d{1,2})\\b", in: line),
           let y = Int(m.groups[0]), let mo = Int(m.groups[1]), let d = Int(m.groups[2]), valid(mo, d) {
            line.removeSubrange(m.range)
            return DateComponents(year: y, month: mo, day: d)
        }
        // 15.01.2027, 15.01.27, 15.01.
        if let m = firstMatch("(?<![\\d:.])(\\d{1,2})\\.(\\d{1,2})\\.(\\d{2,4})?(?![\\d:])", in: line),
           let d = Int(m.groups[0]), let mo = Int(m.groups[1]), valid(mo, d) {
            line.removeSubrange(m.range)
            if let y = Int(m.groups[2]) {
                return DateComponents(year: y < 100 ? 2000 + y : y, month: mo, day: d)
            }
            return DateComponents(year: yearFor(month: mo, day: d, today: today, calendar: calendar), month: mo, day: d)
        }
        // 15. Januar 2027, 15 January
        if let m = firstMatch("\\b(\\d{1,2})\\.?\\s+([A-Za-zÄÖÜäöü]{3,9})\\.?(?:\\s+(\\d{4}))?\\b", in: line),
           let d = Int(m.groups[0]), let mo = months[m.groups[1].lowercased()], valid(mo, d) {
            line.removeSubrange(m.range)
            let y = Int(m.groups[2]) ?? yearFor(month: mo, day: d, today: today, calendar: calendar)
            return DateComponents(year: y, month: mo, day: d)
        }
        // January 15, 2027
        if let m = firstMatch("\\b([A-Za-zÄÖÜäöü]{3,9})\\s+(\\d{1,2})(?:,?\\s+(\\d{4}))?\\b", in: line),
           let mo = months[m.groups[0].lowercased()], let d = Int(m.groups[1]), valid(mo, d) {
            line.removeSubrange(m.range)
            let y = Int(m.groups[2]) ?? yearFor(month: mo, day: d, today: today, calendar: calendar)
            return DateComponents(year: y, month: mo, day: d)
        }
        // heute, morgen
        if let m = firstMatch("(?i)\\b(heute|today|übermorgen|morgen|tomorrow)\\b", in: line) {
            let word = m.groups[0].lowercased()
            let offset = word == "übermorgen" ? 2 : (word == "morgen" || word == "tomorrow" ? 1 : 0)
            line.removeSubrange(m.range)
            let date = calendar.date(byAdding: .day, value: offset, to: now) ?? now
            return calendar.dateComponents([.year, .month, .day], from: date)
        }
        // Montag, Mo: nur am Zeilenanfang, sonst wäre "so" oder "do" im Satz ein Wochentag
        if let m = firstMatch("^([A-Za-zÄÖÜäöü]{2,10})\\b\\.?,?", in: line),
           let weekday = weekdays[m.groups[0].lowercased()] {
            let isShortWord = m.groups[0].count <= 3
            let rest = line[m.range.upperBound...]
            // "Mo" zählt nur, wenn danach eine Uhrzeit oder nichts folgt.
            if !isShortWord || rest.trimmingCharacters(in: .whitespaces).isEmpty || firstMatch("^\\s*\\d{1,2}[:.]\\d{2}", in: String(rest)) != nil {
                line.removeSubrange(m.range)
                let current = calendar.component(.weekday, from: now)
                let offset = (weekday - current + 7) % 7
                let date = calendar.date(byAdding: .day, value: offset, to: now) ?? now
                return calendar.dateComponents([.year, .month, .day], from: date)
            }
        }
        return nil
    }

    private static func valid(_ month: Int, _ day: Int) -> Bool {
        (1...12).contains(month) && (1...31).contains(day)
    }

    /// Ohne Jahr: dieses Jahr. Liegt das lange zurück, ist das nächste gemeint.
    private static func yearFor(month: Int, day: Int, today: DateComponents, calendar: Calendar) -> Int {
        let year = today.year ?? 2000
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
              let now = calendar.date(from: today),
              let days = calendar.dateComponents([.day], from: date, to: now).day
        else { return year }
        return days > 60 ? year + 1 : year
    }

    // MARK: Uhrzeit und Dauer

    private struct Time {
        let hour: Int
        let minute: Int
        let minutes: Int?
    }

    private static func takeTime(_ line: inout String) -> Time? {
        // 16:00-17:30, 16.00 – 17.30 Uhr, 16-18 Uhr
        let range = "\\b(\\d{1,2})(?:[:.](\\d{2}))?\\s*(?:-|–|—|bis|to)\\s*(\\d{1,2})(?:[:.](\\d{2}))?\\s*(uhr|h\\b)?"
        if let m = firstMatch("(?i)" + range, in: line),
           !m.groups[1].isEmpty || !m.groups[3].isEmpty || !m.groups[4].isEmpty,
           let h1 = Int(m.groups[0]), let h2 = Int(m.groups[2]), h1 < 24, h2 <= 24 {
            let m1 = Int(m.groups[1]) ?? 0, m2 = Int(m.groups[3]) ?? 0
            let length = (h2 * 60 + m2) - (h1 * 60 + m1)
            if length > 0 {
                line.removeSubrange(m.range)
                return Time(hour: h1, minute: m1, minutes: length)
            }
        }
        // 16:00, 16.00 Uhr
        if let m = firstMatch("(?i)\\b(\\d{1,2}):(\\d{2})(?:\\s*uhr)?", in: line) ?? firstMatch("(?i)\\b(\\d{1,2})\\.(\\d{2})\\s*uhr", in: line),
           let h = Int(m.groups[0]), let mi = Int(m.groups[1]), h < 24, mi < 60 {
            line.removeSubrange(m.range)
            return Time(hour: h, minute: mi, minutes: nil)
        }
        // 16 Uhr
        if let m = firstMatch("(?i)\\b(\\d{1,2})\\s*uhr\\b", in: line), let h = Int(m.groups[0]), h < 24 {
            line.removeSubrange(m.range)
            return Time(hour: h, minute: 0, minutes: nil)
        }
        return nil
    }

    private static func takeDuration(_ line: inout String) -> Int? {
        // (90 min), 45 Minuten
        if let m = firstMatch("(?i)\\(?\\b(\\d{1,3})\\s*(?:min|minuten|minutes|mins)\\b\\.?\\)?", in: line), let v = Int(m.groups[0]), v > 0 {
            line.removeSubrange(m.range)
            return v
        }
        // 2h, 1,5 Std., 2 Stunden
        if let m = firstMatch("(?i)\\(?\\b(\\d{1,2}(?:[.,]\\d)?)\\s*(?:h|std|stunden|stunde|hours|hour)\\b\\.?\\)?", in: line),
           let v = Double(m.groups[0].replacingOccurrences(of: ",", with: ".")), v > 0 {
            line.removeSubrange(m.range)
            return Int(v * 60)
        }
        return nil
    }

    /// Was vom Text übrig ist, ohne Trennzeichen am Anfang und Ende.
    private static func titleText(_ line: String) -> String {
        let junk = CharacterSet(charactersIn: " \t-–—:,;|*_()[]")
        let collapsed = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(collapsed.trimmingCharacters(in: junk).prefix(300))
    }

    // MARK: Muster

    private struct Match {
        let range: Range<String.Index>
        let text: String
        /// Immer alle Gruppen; nicht gefundene sind leer.
        let groups: [String]
    }

    private static func firstMatch(_ pattern: String, in text: String) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(result.range, in: text)
        else { return nil }
        let groups = (1..<max(1, result.numberOfRanges)).map { index -> String in
            guard let group = Range(result.range(at: index), in: text) else { return "" }
            return String(text[group])
        }
        // Platz für optionale Gruppen, auf die ohne Prüfung zugegriffen wird.
        return Match(range: range, text: String(text[range]), groups: groups + ["", "", "", ""])
    }
}
