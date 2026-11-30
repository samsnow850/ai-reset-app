import Foundation

struct UsageLimit: Identifiable, Codable, Hashable {
    var id = UUID()
    /// Short name such as "5-hour" or "Weekly".
    var label: String
    /// Length of the usage window in seconds.
    var duration: TimeInterval
    /// Recurring schedules reset every `duration` starting from `anchor`.
    var isRecurring: Bool = false
    var anchor: Date = .now
    /// When the limit was hit. Used for progress.
    var exhaustedAt: Date?
    /// Saved timestamp of the next reset. nil = available.
    var resetAt: Date?
    /// Set while the timer is paused.
    var pausedAt: Date?
    var notify: Bool = true

    enum Status: Equatable {
        case available
        /// Used up, counting down to reset.
        case limited(remaining: TimeInterval)
        /// Scheduled reset without the limit being used up.
        case scheduled(remaining: TimeInterval)
        case paused(remaining: TimeInterval)

        var isAvailable: Bool { self == .available }
    }

    func status(at now: Date) -> Status {
        guard let resetAt else { return .available }
        if let pausedAt {
            return .paused(remaining: max(0, resetAt.timeIntervalSince(pausedAt)))
        }
        let remaining = resetAt.timeIntervalSince(now)
        guard remaining > 0 else { return .available }
        return exhaustedAt == nil ? .scheduled(remaining: remaining) : .limited(remaining: remaining)
    }

    /// Fraction of the window that has elapsed (1 = available).
    func progress(at now: Date) -> Double {
        guard let resetAt, status(at: now) != .available else { return 1 }
        // Used-up limits measure from when they were exhausted; scheduled
        // ones measure across the current window ending at the reset.
        let start = exhaustedAt ?? resetAt.addingTimeInterval(-duration)
        let total = resetAt.timeIntervalSince(start)
        guard total > 0 else { return 1 }
        let reference = pausedAt ?? now
        return min(max(reference.timeIntervalSince(start) / total, 0), 1)
    }

    /// Fraction of the current window still left before reset
    /// (1 = just started, 0 = about to reset). Available limits report 1.
    func remainingFraction(at now: Date) -> Double {
        status(at: now).isAvailable ? 1 : 1 - progress(at: now)
    }

    /// Next reset for a recurring schedule, strictly after `now`.
    func nextRecurringReset(after now: Date) -> Date {
        guard duration > 0 else { return now }
        if anchor > now { return anchor }
        let periods = floor(now.timeIntervalSince(anchor) / duration) + 1
        return anchor.addingTimeInterval(periods * duration)
    }

    /// Reset date that a fresh countdown started now would use.
    func defaultResetDate(from now: Date) -> Date {
        isRecurring ? nextRecurringReset(after: now) : now.addingTimeInterval(duration)
    }

    var scheduleDescription: String {
        if isRecurring {
            return "Every \(TimeFormat.duration(duration).lowercased())"
        }
        return "After each use"
    }
}

struct AIModel: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    /// Optional custom SF Symbol. Falls back to the service symbol.
    var symbol: String?
    var limits: [UsageLimit]
}

struct AIService: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var symbol: String
    var tintHex: String
    var models: [AIModel]
}

struct LimitRef: Hashable, Identifiable {
    let serviceID: UUID
    let modelID: UUID
    let limitID: UUID
    var id: UUID { limitID }
}

struct LimitPreset: Hashable {
    let label: String
    let duration: TimeInterval

    static let hour: TimeInterval = 3600
    static let day: TimeInterval = 86_400

    static let all: [LimitPreset] = [
        .init(label: "1-hour", duration: hour),
        .init(label: "3-hour", duration: 3 * hour),
        .init(label: "5-hour", duration: 5 * hour),
        .init(label: "Daily", duration: day),
        .init(label: "Weekly", duration: 7 * day),
        .init(label: "Monthly", duration: 30 * day),
    ]

    func makeLimit() -> UsageLimit { UsageLimit(label: label, duration: duration) }
}

struct ServicePreset: Identifiable, Hashable {
    let name: String
    let symbol: String
    let tintHex: String
    let suggestedModels: [String]
    let defaultLimits: [LimitPreset]
    var id: String { name }

    static let all: [ServicePreset] = [
        .init(name: "Claude", symbol: "asterisk", tintHex: "D97757",
              suggestedModels: ["Sonnet 4.5", "Opus 4.1", "Haiku 4.5"],
              defaultLimits: [LimitPreset.all[2], LimitPreset.all[4]]),
        .init(name: "ChatGPT", symbol: "bubble.left", tintHex: "10A37F",
              suggestedModels: ["GPT-5", "GPT-5 Thinking", "GPT-5 Pro"],
              defaultLimits: [LimitPreset.all[1]]),
        .init(name: "Codex", symbol: "terminal", tintHex: "3D4A52",
              suggestedModels: ["GPT-5 Codex", "Codex Cloud"],
              defaultLimits: [LimitPreset.all[2], LimitPreset.all[4]]),
        .init(name: "Gemini", symbol: "sparkles", tintHex: "4C8DF6",
              suggestedModels: ["2.5 Pro", "2.5 Flash", "Deep Research"],
              defaultLimits: [LimitPreset.all[3]]),
        .init(name: "Antigravity", symbol: "arrow.up.circle", tintHex: "7C6CF0",
              suggestedModels: ["Gemini Models", "Claude and GPT Models", "Gemini 4 Argon"],
              defaultLimits: [LimitPreset.all[2], LimitPreset.all[4]]),
        .init(name: "Cursor", symbol: "cursorarrow", tintHex: "2E3A40",
              suggestedModels: ["Premium requests", "Agent", "Tab completions"],
              defaultLimits: [LimitPreset.all[5]]),
    ]
}

enum TimeFormat {
    /// "2h 34m", "3d 4h", "42m", "8m 12s"
    static func compact(_ interval: TimeInterval) -> String {
        let s = max(0, Int(interval.rounded(.up)))
        let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60, sec = s % 60
        if d > 0 { return h > 0 ? "\(d)d \(h)h" : "\(d)d" }
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        if m >= 10 { return "\(m)m" }
        if m > 0 { return "\(m)m \(sec)s" }
        return "\(sec)s"
    }

    /// "2:34:18" or "3d 04:12:09"
    static func clock(_ interval: TimeInterval) -> String {
        let s = max(0, Int(interval.rounded(.up)))
        let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60, sec = s % 60
        let mmss = String(format: "%02d:%02d", m, sec)
        if d > 0 { return "\(d)d \(String(format: "%02d", h)):\(mmss)" }
        return "\(h):\(mmss)"
    }

    /// "5 hours", "7 days", "90 minutes"
    static func duration(_ interval: TimeInterval) -> String {
        let s = Int(interval)
        if s > 0, s % 86_400 == 0 {
            let d = s / 86_400
            return d == 1 ? "24 hours" : "\(d) days"
        }
        if s > 0, s % 3600 == 0 {
            let h = s / 3600
            return h == 1 ? "1 hour" : "\(h) hours"
        }
        let m = max(1, s / 60)
        return m == 1 ? "1 minute" : "\(m) minutes"
    }

    /// "Today, 6:42 PM", "Tomorrow, 9:00 AM", "Mon, Nov 24, 9:00 AM"
    static func resetDate(_ date: Date) -> String {
        let cal = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if cal.isDateInToday(date) { return "Today, \(time)" }
        if cal.isDateInTomorrow(date) { return "Tomorrow, \(time)" }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
    }
}
