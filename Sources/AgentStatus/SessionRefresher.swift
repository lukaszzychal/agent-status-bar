import Foundation

/// Reads the sessions off the main thread, one read at a time. A refresh asked for during a read is
/// skipped: on a busy Mac a read can take longer than the refresh interval, and queued reads would
/// pile up without end, each one holding on to its memory.
@MainActor
final class SessionRefresher {
    private let source: SessionSource
    /// `.workItem`: temporary Foundation objects are freed after every read, not when the queue goes idle.
    private let queue = DispatchQueue(label: "agent-status.read", qos: .utility, autoreleaseFrequency: .workItem)
    private var isReading = false

    init(source: SessionSource) {
        self.source = source
    }

    func refresh(deliver: @escaping @MainActor (SessionReading, Date) -> Void) {
        guard !isReading else { return }
        isReading = true
        let source = source
        queue.async {
            let now = Date()
            let reading = source.read(now: now)
            Task { @MainActor in
                self.isReading = false
                deliver(reading, now)
            }
        }
    }
}
