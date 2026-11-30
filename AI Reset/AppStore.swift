import Foundation
import Observation
import SwiftUI

@Observable
final class AppStore {
    var services: [AIService] = [] {
        didSet {
            guard isLoaded else { return }
            persist()
        }
    }

    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ai-reset.json")
    }()

    init() {
        load()
    }

    // MARK: Persistence

    private func load() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([AIService].self, from: data) {
            services = decoded
        } else {
            services = Self.seed
        }
        // Built-in services added in updates appear automatically on
        // devices that already have saved data.
        if !services.contains(where: { $0.name.caseInsensitiveCompare("Antigravity") == .orderedSame }) {
            services.append(Self.defaultAntigravity())
        }
        isLoaded = true
        refresh()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(services) {
            try? data.write(to: fileURL, options: .atomic)
        }
        NotificationManager.sync(services)
    }

    /// Clears countdowns whose saved reset time has passed and re-syncs notifications.
    func refresh(now: Date = .now) {
        var changed = false
        var copy = services
        for s in copy.indices {
            for m in copy[s].models.indices {
                for l in copy[s].models[m].limits.indices {
                    let limit = copy[s].models[m].limits[l]
                    if limit.pausedAt == nil, let r = limit.resetAt, r <= now {
                        copy[s].models[m].limits[l].resetAt = nil
                        copy[s].models[m].limits[l].exhaustedAt = nil
                        changed = true
                    }
                }
            }
        }
        if changed {
            services = copy
        } else {
            NotificationManager.sync(services)
        }
    }

    // MARK: Lookup

    func service(_ id: UUID) -> AIService? { services.first { $0.id == id } }

    func lookup(_ ref: LimitRef) -> (service: AIService, model: AIModel, limit: UsageLimit)? {
        guard let s = services.first(where: { $0.id == ref.serviceID }),
              let m = s.models.first(where: { $0.id == ref.modelID }),
              let l = m.limits.first(where: { $0.id == ref.limitID }) else { return nil }
        return (s, m, l)
    }

    private func update(_ ref: LimitRef, _ change: (inout UsageLimit) -> Void) {
        guard let s = services.firstIndex(where: { $0.id == ref.serviceID }),
              let m = services[s].models.firstIndex(where: { $0.id == ref.modelID }),
              let l = services[s].models[m].limits.firstIndex(where: { $0.id == ref.limitID }) else { return }
        change(&services[s].models[m].limits[l])
    }

    // MARK: Timer actions

    func markExhausted(_ ref: LimitRef, resetAt: Date, recurring: Bool, notify: Bool) {
        let now = Date()
        update(ref) { limit in
            limit.exhaustedAt = now
            limit.resetAt = resetAt
            limit.pausedAt = nil
            limit.notify = notify
            if recurring { limit.anchor = resetAt }
            limit.isRecurring = recurring
        }
    }

    /// Schedules a reset countdown without marking the limit as used up
    /// (for example a weekly window that resets Saturday at 11 AM).
    func scheduleReset(_ ref: LimitRef, resetAt: Date, recurring: Bool, notify: Bool) {
        update(ref) { limit in
            limit.exhaustedAt = nil
            limit.resetAt = resetAt
            limit.pausedAt = nil
            limit.notify = notify
            if recurring { limit.anchor = resetAt }
            limit.isRecurring = recurring
        }
    }

    func resetNow(_ ref: LimitRef) {
        update(ref) { limit in
            limit.resetAt = nil
            limit.exhaustedAt = nil
            limit.pausedAt = nil
        }
    }

    func restart(_ ref: LimitRef) {
        let now = Date()
        update(ref) { limit in
            limit.exhaustedAt = now
            limit.resetAt = limit.defaultResetDate(from: now)
            limit.pausedAt = nil
        }
    }

    func pause(_ ref: LimitRef) {
        update(ref) { limit in
            guard limit.resetAt != nil, limit.pausedAt == nil else { return }
            limit.pausedAt = .now
        }
    }

    func resume(_ ref: LimitRef) {
        update(ref) { limit in
            guard let pausedAt = limit.pausedAt else { return }
            let shift = Date().timeIntervalSince(pausedAt)
            limit.resetAt = limit.resetAt?.addingTimeInterval(shift)
            limit.exhaustedAt = limit.exhaustedAt?.addingTimeInterval(shift)
            limit.pausedAt = nil
        }
    }

    func setResetDate(_ ref: LimitRef, to date: Date) {
        update(ref) { limit in
            if let pausedAt = limit.pausedAt {
                // Keep the paused remaining time consistent with the new date.
                limit.pausedAt = min(pausedAt, date)
            }
            if limit.exhaustedAt == nil || limit.exhaustedAt! >= date {
                limit.exhaustedAt = Date()
            }
            limit.resetAt = date
        }
    }

    func setNotify(_ ref: LimitRef, _ on: Bool) {
        update(ref) { $0.notify = on }
    }

    // MARK: Model management

    func deleteLimit(_ ref: LimitRef) {
        guard let s = services.firstIndex(where: { $0.id == ref.serviceID }),
              let m = services[s].models.firstIndex(where: { $0.id == ref.modelID }) else { return }
        var copy = services
        copy[s].models[m].limits.removeAll { $0.id == ref.limitID }
        if copy[s].models[m].limits.isEmpty { copy[s].models.remove(at: m) }
        if copy[s].models.isEmpty { copy.remove(at: s) }
        services = copy
    }

    func deleteModel(serviceID: UUID, modelID: UUID) {
        guard let s = services.firstIndex(where: { $0.id == serviceID }) else { return }
        var copy = services
        copy[s].models.removeAll { $0.id == modelID }
        if copy[s].models.isEmpty { copy.remove(at: s) }
        services = copy
    }

    func deleteService(_ id: UUID) {
        services.removeAll { $0.id == id }
    }

    /// Inserts or updates a model under the named service, creating the service when needed.
    func upsert(model: AIModel, serviceName: String, symbol: String, tintHex: String) {
        var copy = services
        var originalPosition: (service: UUID, index: Int)?
        for s in copy.indices {
            if let i = copy[s].models.firstIndex(where: { $0.id == model.id }) {
                originalPosition = (copy[s].id, i)
                copy[s].models.remove(at: i)
            }
        }

        let name = serviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let s = copy.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            copy[s].symbol = symbol
            copy[s].tintHex = tintHex
            if let original = originalPosition, original.service == copy[s].id {
                copy[s].models.insert(model, at: min(original.index, copy[s].models.count))
            } else {
                copy[s].models.append(model)
            }
        } else {
            copy.append(AIService(name: name, symbol: symbol, tintHex: tintHex, models: [model]))
        }
        copy.removeAll { $0.models.isEmpty }
        services = copy
    }

    func moveServices(from source: IndexSet, to destination: Int) {
        services.move(fromOffsets: source, toOffset: destination)
    }

    func moveModels(in serviceID: UUID, from source: IndexSet, to destination: Int) {
        guard let s = services.firstIndex(where: { $0.id == serviceID }) else { return }
        services[s].models.move(fromOffsets: source, toOffset: destination)
    }

    // MARK: Seed

    /// Built-in Antigravity structure matching Google's Models & Usage panel:
    /// shared 5-hour and weekly buckets for Gemini and Claude/GPT models,
    /// plus a separate weekly bucket for Gemini 4 Argon.
    static func defaultAntigravity() -> AIService {
        let h = LimitPreset.hour, d = LimitPreset.day
        return AIService(
            name: "Antigravity", symbol: "arrow.up.circle", tintHex: "7C6CF0",
            models: [
                AIModel(name: "Gemini Models", limits: [
                    UsageLimit(label: "5-hour", duration: 5 * h),
                    UsageLimit(label: "Weekly", duration: 7 * d),
                ]),
                AIModel(name: "Claude and GPT Models", limits: [
                    UsageLimit(label: "5-hour", duration: 5 * h),
                    UsageLimit(label: "Weekly", duration: 7 * d),
                ]),
                AIModel(name: "Gemini 4 Argon", limits: [
                    UsageLimit(label: "Weekly", duration: 7 * d),
                ]),
            ]
        )
    }

    private static var seed: [AIService] {
        let h = LimitPreset.hour, d = LimitPreset.day
        return [
            AIService(name: "Claude", symbol: "asterisk", tintHex: "D97757", models: [
                AIModel(name: "Sonnet 4.5", limits: [
                    UsageLimit(label: "5-hour", duration: 5 * h),
                    UsageLimit(label: "Weekly", duration: 7 * d),
                ]),
                AIModel(name: "Opus 4.1", limits: [UsageLimit(label: "Weekly", duration: 7 * d)]),
            ]),
            AIService(name: "ChatGPT", symbol: "bubble.left", tintHex: "10A37F", models: [
                AIModel(name: "GPT-5 Thinking", limits: [UsageLimit(label: "Weekly", duration: 7 * d)]),
                AIModel(name: "GPT-5", limits: [UsageLimit(label: "3-hour", duration: 3 * h)]),
            ]),
            AIService(name: "Cursor", symbol: "cursorarrow", tintHex: "2E3A40", models: [
                AIModel(name: "Premium requests", limits: [UsageLimit(label: "Monthly", duration: 30 * d)]),
            ]),
        ]
    }
}
