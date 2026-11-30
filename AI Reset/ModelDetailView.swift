import SwiftUI

struct ModelDetailView: View {
    let ref: LimitRef
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showExhaust = false
    @State private var exhaustUsedUp = true
    @State private var editTarget: EditModelTarget?
    @State private var confirmDelete = false
    @State private var haptic = 0

    var body: some View {
        Group {
            if let found = store.lookup(ref) {
                content(service: found.service, model: found.model, limit: found.limit)
                    .navigationTitle(found.model.name)
            } else {
                ContentUnavailableView("Model Removed", systemImage: "trash")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .background(Theme.canvas.ignoresSafeArea())
        .sheet(isPresented: $showExhaust) {
            MarkExhaustedSheet(ref: ref, preselectUsedUp: exhaustUsedUp)
        }
        .sheet(item: $editTarget) { ModelEditorSheet(editing: $0) }
        .sensoryFeedback(.success, trigger: haptic)
    }

    private func content(service: AIService, model: AIModel, limit: UsageLimit) -> some View {
        List {
            Section {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    CountdownRing(service: service, limit: limit, now: context.date)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)

                actionButtons(limit: limit)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }

            Section("Timer") {
                LabeledContent("Limit", value: "\(limit.label) · \(TimeFormat.duration(limit.duration))")
                if limit.resetAt != nil {
                    LabeledContent("State", value: limit.exhaustedAt == nil ? "Scheduled (not used up)" : "Used up")
                    DatePicker(
                        "Reset at",
                        selection: Binding(
                            get: { limit.resetAt ?? .now },
                            set: { store.setResetDate(ref, to: $0) }
                        ),
                        in: Date()...,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                } else {
                    LabeledContent("Reset at", value: "Not counting down")
                }
                LabeledContent("Repeats", value: limit.scheduleDescription)
                if limit.isRecurring {
                    LabeledContent("Next scheduled reset",
                                   value: TimeFormat.resetDate(limit.nextRecurringReset(after: .now)))
                }
            }
            .listRowBackground(Theme.surface)

            Section {
                Toggle("Notify when available", isOn: Binding(
                    get: { limit.notify },
                    set: { on in
                        store.setNotify(ref, on)
                        if on { NotificationManager.requestAuthorization() }
                    }
                ))
                .tint(Theme.mint)
            } header: {
                Text("Notifications")
            } footer: {
                Text("\u{201C}\(service.name) \(model.name) is available again! Your usage limit has reset.\u{201D}")
            }
            .listRowBackground(Theme.surface)

            Section {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Delete Limit", systemImage: "trash")
                        .foregroundStyle(Theme.coral)
                }
            }
            .listRowBackground(Theme.surface)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") {
                    editTarget = EditModelTarget(serviceID: service.id, modelID: model.id)
                }
            }
        }
        .confirmationDialog(
            model.limits.count == 1 ? "This is the last limit, so \(model.name) will be removed too." : "Delete the \(limit.label) limit?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Limit", role: .destructive) {
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    store.deleteLimit(ref)
                }
            }
        }
    }

    @ViewBuilder
    private func actionButtons(limit: UsageLimit) -> some View {
        if limit.resetAt == nil {
            VStack(spacing: 10) {
                Button {
                    exhaustUsedUp = true
                    showExhaust = true
                } label: {
                    Label("Limit Reached", systemImage: "hourglass")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.coral)
                .controlSize(.large)

                Button {
                    exhaustUsedUp = false
                    showExhaust = true
                } label: {
                    Label("Schedule Reset", systemImage: "calendar.badge.clock")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(Theme.ink)
                .controlSize(.large)
            }
        } else {
            HStack(spacing: 10) {
                pillButton("Reset Now", symbol: "arrow.counterclockwise") {
                    haptic += 1
                    withAnimation(.smooth) { store.resetNow(ref) }
                }
                pillButton("Edit Time", symbol: "calendar") {
                    exhaustUsedUp = limit.exhaustedAt != nil
                    showExhaust = true
                }
                if limit.pausedAt == nil {
                    pillButton("Pause", symbol: "pause.fill") {
                        withAnimation(.smooth) { store.pause(ref) }
                    }
                } else {
                    pillButton("Resume", symbol: "play.fill") {
                        withAnimation(.smooth) { store.resume(ref) }
                    }
                }
            }
        }
    }

    private func pillButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(Theme.ink)
        .controlSize(.large)
    }
}

struct CountdownRing: View {
    let service: AIService
    let limit: UsageLimit
    let now: Date

    var body: some View {
        let status = limit.status(at: now)
        // One solid color per state; the ring is the time left and drains toward reset.
        let fraction = max(limit.remainingFraction(at: now), 0.015)
        let ringColor: Color = {
            switch status {
            case .available: Theme.mint
            case .scheduled: Theme.amber
            case .limited: Theme.coral
            case .paused: Theme.secondaryText
            }
        }()
        ZStack {
            Circle()
                .stroke(Theme.track, style: StrokeStyle(lineWidth: 16))
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(ringColor, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth(duration: 0.8), value: fraction)

            VStack(spacing: 6) {
                ServiceBadge(symbol: service.symbol, tintHex: service.tintHex, size: 44, brand: service.name)
                    .padding(.bottom, 4)
                switch status {
                case .available:
                    Image(systemName: "checkmark")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(Theme.mint)
                        .transition(.scale.combined(with: .opacity))
                    Text("Available")
                        .font(.title3.weight(.semibold))
                    Text(limit.isRecurring
                         ? "Next scheduled reset \(TimeFormat.resetDate(limit.nextRecurringReset(after: now)))"
                         : "Use it until you hit the limit")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                case .limited(let remaining), .scheduled(let remaining), .paused(let remaining):
                    Text(TimeFormat.clock(remaining))
                        .font(.system(size: remaining >= 86_400 ? 36 : 48, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(status == .paused(remaining: remaining) ? "paused" : "until reset")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(Theme.secondaryText)
                    if let resetAt = limit.resetAt, limit.pausedAt == nil {
                        Text("Resets \(TimeFormat.resetDate(resetAt))")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .padding(36)
        }
        .frame(width: 270, height: 270)
        .overlay(alignment: .bottom) {
            legend(status: status, color: ringColor)
                .offset(y: 34)
        }
        .padding(.bottom, 34)
        .animation(.smooth, value: status.isAvailable)
        .accessibilityElement(children: .combine)
    }

    private func legend(status: UsageLimit.Status, color: Color) -> some View {
        let text: String = {
            switch status {
            case .available: "Ready to use"
            case .limited: "Used up · ring shows time left"
            case .scheduled: "Not used up · ring shows time left"
            case .paused: "Paused"
            }
        }()
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(Theme.secondaryText)
    }
}
