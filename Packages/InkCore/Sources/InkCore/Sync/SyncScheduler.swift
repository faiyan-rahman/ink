import Foundation

/// Entscheidet, WANN synchronisiert wird.
///
/// - `request()` nach jeder Änderung: wartet kurz (Standard 2 s). Kommen in
///   der Zeit weitere Änderungen, wird nur EINMAL synchronisiert.
/// - `syncNow()` z. B. beim App-Start oder wenn die App wieder nach vorne kommt.
/// - Läuft schon ein Sync, wird danach genau noch einer angehängt.
public actor SyncScheduler {
    private let delay: Duration
    private let work: @Sendable () async -> Void
    private var pending: Task<Void, Never>?
    private var isRunning = false
    private var runAgain = false

    public init(delay: Duration = .seconds(2), work: @escaping @Sendable () async -> Void) {
        self.delay = delay
        self.work = work
    }

    public func request() {
        pending?.cancel()
        pending = Task { [delay] in
            try? await Task.sleep(for: delay)
            if Task.isCancelled { return }
            await self.fire()
        }
    }

    public func syncNow() async {
        pending?.cancel()
        pending = nil
        await fire()
    }

    private func fire() async {
        if isRunning {
            runAgain = true
            return
        }
        isRunning = true
        repeat {
            runAgain = false
            await work()
        } while runAgain
        isRunning = false
    }
}
