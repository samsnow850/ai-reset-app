import SwiftUI

struct MarkExhaustedSheet: View {
    let ref: LimitRef
    var preselectUsedUp = true
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable {
        case resetsIn = "Resets In", duration = "Presets", exact = "Exact Time"
    }

    enum Field: Hashable { case days, hours, minutes }

    @State private var usedUp = true
    @State private var mode: Mode = .duration
    @State private var selectedDuration: TimeInterval = 5 * 3600
    @State private var exactDate: Date = .now.addingTimeInterval(5 * 3600)
    @State private var repeats = false
    @State private var notify = true
    @State private var didLoad = false
    @State private var haptic = 0
    @State private var daysText = ""
    @State private var hoursText = ""
    @State private var minutesText = ""
    @FocusState private var focused: Field?

    /// Typed countdown in seconds. Overflowing minutes/hours roll over (90 min = 1h 30m).
    private var typedInterval: TimeInterval {
        let d = Double(daysText.trimmingCharacters(in: .whitespaces)) ?? 0
        let h = Double(hoursText.trimmingCharacters(in: .whitespaces)) ?? 0
        let m = Double(minutesText.trimmingCharacters(in: .whitespaces)) ?? 0
        return max(0, d * 86_400 + h * 3600 + m * 60)
    }

    private var canSave: Bool {
        switch mode {
        case .resetsIn: typedInterval >= 60
        case .duration: true
        case .exact: exactDate > .now
        }
    }

    private var durations: [TimeInterval] {
        let base: [TimeInterval] = [1, 3, 5, 24].map { $0 * 3600 } + [7, 30].map { $0 * 86_400 }
        guard let limit = store.lookup(ref)?.limit, !base.contains(limit.duration) else { return base }
        return (base + [limit.duration]).sorted()
    }

    private var resetDate: Date {
        switch mode {
        case .resetsIn: Date().addingTimeInterval(typedInterval)
        case .duration: Date().addingTimeInterval(selectedDuration)
        case .exact: exactDate
        }
    }

    var body: some View {
        Group {
            if let found = store.lookup(ref) {
                content(service: found.service, model: found.model, limit: found.limit)
            } else {
                ContentUnavailableView("Model Removed", systemImage: "trash")
            }
        }
        .presentationDetents([.fraction(0.8), .large])
        .presentationBackground(Theme.canvas)
        .presentationCornerRadius(32)
        .sensoryFeedback(.selection, trigger: selectedDuration)
        .sensoryFeedback(.selection, trigger: usedUp)
        .sensoryFeedback(.success, trigger: haptic)
    }

    private func content(service: AIService, model: AIModel, limit: UsageLimit) -> some View {
        VStack(spacing: 20) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 14) {
                        ServiceBadge(symbol: service.symbol, tintHex: service.tintHex, size: 52, brand: service.name)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(service.name) \(model.name)")
                                .font(.title2.weight(.bold))
                                .lineLimit(2)
                            Text(usedUp
                                 ? "When does your \(limit.label.lowercased()) usage come back?"
                                 : "When does your \(limit.label.lowercased()) reset? You still have usage left.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }

                    Picker("Usage", selection: $usedUp.animation(.smooth)) {
                        Text("Used Up").tag(true)
                        Text("Schedule Only").tag(false)
                    }
                    .pickerStyle(.segmented)

                    Picker("Mode", selection: $mode.animation(.smooth)) {
                        ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)

                    if mode == .resetsIn {
                        resetsInInput
                            .transition(.opacity)
                    } else if mode == .duration {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                            ForEach(durations, id: \.self) { d in
                                let selected = d == selectedDuration
                                Button {
                                    withAnimation(.snappy) { selectedDuration = d }
                                } label: {
                                    Text(TimeFormat.duration(d))
                                        .font(.body.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 16)
                                        .foregroundStyle(selected ? Theme.onInk : Theme.ink)
                                        .background(selected ? Theme.ink : Theme.surface,
                                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }
                        .transition(.opacity)
                    } else {
                        DatePicker("Reset time", selection: $exactDate, in: Date()...,
                                   displayedComponents: [.date, .hourAndMinute])
                            .datePickerStyle(.wheel)
                            .labelsHidden()
                            .frame(maxWidth: .infinity)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .transition(.opacity)
                    }

                    VStack(spacing: 0) {
                        settingsRow(symbol: "calendar") {
                            Text("Resets")
                            Spacer()
                            TimelineView(.periodic(from: .now, by: 30)) { _ in
                                Text(TimeFormat.resetDate(resetDate))
                                    .foregroundStyle(Theme.secondaryText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Theme.chip, in: Capsule())
                            }
                        }
                        Divider().padding(.leading, 52)
                        settingsRow(symbol: "arrow.triangle.2.circlepath") {
                            Toggle("Repeat this limit", isOn: $repeats).tint(Theme.mint)
                        }
                        Divider().padding(.leading, 52)
                        settingsRow(symbol: "bell") {
                            Toggle("Notify me", isOn: $notify).tint(Theme.mint)
                        }
                    }
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    if repeats {
                        Text("Repeats every \(TimeFormat.duration(limit.duration).lowercased()) from this reset time.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 28)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)

            Button {
                if usedUp {
                    store.markExhausted(ref, resetAt: resetDate, recurring: repeats, notify: notify)
                } else {
                    store.scheduleReset(ref, resetAt: resetDate, recurring: repeats, notify: notify)
                }
                if notify { NotificationManager.requestAuthorization() }
                haptic += 1
                dismiss()
            } label: {
                Text(usedUp
                     ? (limit.resetAt == nil ? "Start Countdown" : "Update Countdown")
                     : "Save Schedule")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 17)
                    .foregroundStyle(Theme.onInk)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .opacity(canSave ? 1 : 0.4)
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .onAppear { load(limit) }
    }

    private var resetsInInput: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                numberField("0", text: $daysText, unit: "days", field: .days)
                numberField("0", text: $hoursText, unit: "hours", field: .hours)
                numberField("0", text: $minutesText, unit: "min", field: .minutes)
            }
            Group {
                if typedInterval >= 60 {
                    Text("Resets in \(TimeFormat.compact(typedInterval))")
                        .foregroundStyle(Theme.ink)
                } else {
                    Text("Type what your AI app says, like 4 hours 19 minutes.")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 4)
            .contentTransition(.numericText())
            .animation(.snappy, value: typedInterval)
        }
    }

    private func numberField(_ placeholder: String, text: Binding<String>, unit: String, field: Field) -> some View {
        VStack(spacing: 4) {
            TextField(placeholder, text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.system(size: 34, weight: .bold))
                .monospacedDigit()
                .focused($focused, equals: field)
                .onChange(of: text.wrappedValue) { _, new in
                    let digits = String(new.filter(\.isNumber).prefix(4))
                    if digits != new { text.wrappedValue = digits }
                }
            Text(unit)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(focused == field ? Theme.ink.opacity(0.5) : .clear, lineWidth: 1.5)
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = field }
    }

    private func settingsRow<Content: View>(symbol: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(Theme.ink)
                .frame(width: 24)
            content()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 54)
    }

    private func load(_ limit: UsageLimit) {
        guard !didLoad else { return }
        didLoad = true
        usedUp = preselectUsedUp
        if limit.resetAt != nil || limit.exhaustedAt != nil {
            usedUp = limit.exhaustedAt != nil
        }
        notify = limit.notify
        repeats = limit.isRecurring
        selectedDuration = limit.duration
        if let resetAt = limit.resetAt, resetAt > .now {
            mode = .exact
            exactDate = resetAt
        } else if limit.isRecurring {
            mode = .exact
            exactDate = limit.nextRecurringReset(after: .now)
        } else {
            exactDate = Date().addingTimeInterval(limit.duration)
            // Schedule-only usually means copying "resets in 4h 19m" from the AI app.
            mode = usedUp ? .duration : .resetsIn
        }
    }
}
