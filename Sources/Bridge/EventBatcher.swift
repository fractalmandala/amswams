import Foundation

/// Buffers native -> web events. Burst events merge inside a 16 ms window; everything else keeps
/// strict order. Merging is lossless — a `run.delta` merge concatenates the text instead of dropping
/// the earlier frame, and events from different chats never merge with each other.
@MainActor
public final class EventBatcher {
    public static var coalescedEvents: Set<String> = ["run.delta"]

    private var seq = 0
    private var coalesced: [String: (event: String, data: [String: Any])] = [:]
    private var coalescedOrder: [String] = []
    private var outbox: [[String: Any]] = []
    private var coalesceScheduled = false
    private var turnScheduled = false
    private var inFlight = false

    public var deliverBatch: (([[String: Any]], @escaping @MainActor () -> Void) -> Void)?

    public init() {}

    public func send(event: String, data: [String: Any], coalesce: Bool) {
        if coalesce || Self.coalescedEvents.contains(event) {
            let key = Self.mergeKey(event: event, data: data)
            if var existing = coalesced[key] {
                existing.data = Self.merged(existing.data, data, for: event)
                coalesced[key] = existing
            } else {
                coalesced[key] = (event, data)
                coalescedOrder.append(key)
            }
            scheduleCoalescedFlush()
            return
        }
        drainCoalescedIntoOutbox()
        outbox.append(stamp(event: event, data: data))
        scheduleTurnFlush()
    }

    public func resetInFlight() {
        inFlight = false
        flush()
    }

    // MARK: - Merging

    private static func mergeKey(event: String, data: [String: Any]) -> String {
        switch event {
        case "run.delta":
            return "\(event)|\(data["chatId"] as? String ?? "")|\(data["messageId"] as? String ?? "")"
        default:
            return event
        }
    }

    private static func merged(_ older: [String: Any], _ newer: [String: Any], for event: String) -> [String: Any] {
        switch event {
        case "run.delta":
            var out = newer
            if let a = older["delta"] as? String, let b = newer["delta"] as? String {
                out["delta"] = a + b
            }
            return out
        default:
            return newer
        }
    }

    // MARK: - Scheduling

    private func scheduleCoalescedFlush() {
        guard !coalesceScheduled, !inFlight else { return }
        coalesceScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { [weak self] in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.coalesceScheduled = false
                self.drainCoalescedIntoOutbox()
                self.flush()
            }
        }
    }

    private func scheduleTurnFlush() {
        guard !turnScheduled else { return }
        turnScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.turnScheduled = false
                self.flush()
            }
        }
    }

    private func drainCoalescedIntoOutbox() {
        guard !coalesced.isEmpty else { return }
        for key in coalescedOrder {
            if let entry = coalesced[key] {
                outbox.append(stamp(event: entry.event, data: entry.data))
            }
        }
        coalesced.removeAll(keepingCapacity: true)
        coalescedOrder.removeAll(keepingCapacity: true)
    }

    private func stamp(event: String, data: [String: Any]) -> [String: Any] {
        seq += 1
        return [
            "seq": seq,
            "event": event,
            "data": data
        ]
    }

    private func flush() {
        guard !inFlight else { return }
        drainCoalescedIntoOutbox()
        guard !outbox.isEmpty, let deliverBatch else { return }
        let batch = outbox
        outbox.removeAll(keepingCapacity: true)
        inFlight = true
        deliverBatch(batch) { [weak self] in
            guard let self else { return }
            self.inFlight = false
            if !self.outbox.isEmpty {
                self.flush()
            } else if !self.coalesced.isEmpty {
                self.scheduleCoalescedFlush()
            }
        }
    }
}
