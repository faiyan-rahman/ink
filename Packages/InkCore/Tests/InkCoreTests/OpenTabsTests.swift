import Foundation
import Testing
@testable import InkCore

@Suite("Offene Tabs")
struct OpenTabsTests {
    @Test("Derselbe Tab öffnet sich nur einmal")
    func noDuplicates() {
        let id = UUID()
        var tabs = OpenTabs()
        tabs.open(id)
        tabs.open(id)
        #expect(tabs.ids == [id])
    }

    @Test("Bei zu vielen Tabs geht der älteste, nie der neue")
    func limit() {
        let all = (0...OpenTabs.limit).map { _ in UUID() }
        var tabs = OpenTabs()
        for id in all { tabs.open(id) }
        #expect(tabs.ids.count == OpenTabs.limit)
        #expect(!tabs.ids.contains(all[0]))
        #expect(tabs.ids.last == all.last)
    }

    @Test("Schließen wechselt zum Nachbarn, beim letzten Tab zu keinem")
    func closeNeighbor() {
        let a = UUID(), b = UUID(), c = UUID()
        var tabs = OpenTabs(ids: [a, b, c])
        #expect(tabs.close(b) == c)
        #expect(tabs.close(c) == a)
        #expect(tabs.close(a) == nil)
        #expect(tabs.ids.isEmpty)
    }

    @Test("Tabs gelöschter Notizbücher verschwinden")
    func keepValid() {
        let a = UUID(), b = UUID()
        var tabs = OpenTabs(ids: [a, b])
        tabs.keep(only: [b])
        #expect(tabs.ids == [b])
    }
}
