import SwiftUI

struct ModelEditorSheet: View {
    let editing: EditModelTarget?
    var initialServiceID: UUID? = nil

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var selectedPreset: String? = ServicePreset.all.first?.name
    @State private var serviceName = ServicePreset.all.first?.name ?? ""
    @State private var serviceSymbol = ServicePreset.all.first?.symbol ?? "cpu"
    @State private var tintHex = ServicePreset.all.first?.tintHex ?? "2E3A40"
    @State private var modelID = UUID()
    @State private var modelName = ""
    @State private var modelSymbol: String?
    @State private var limits: [UsageLimit] = ServicePreset.all.first?.defaultLimits.map { $0.makeLimit() } ?? []
    @State private var limitsTouched = false
    @State private var didLoad = false
    @State private var confirmDelete = false
    @State private var showNameAlert = false
    @State private var nameDraft = ""

    private static let customTints = ["2E3A40", "D97757", "10A37F", "4C8DF6", "7C6CF0", "E25C5C", "E9A23B", "3CBF8E"]

    private var isEditing: Bool { editing != nil }
    private var isCustom: Bool { selectedPreset == nil }
    private var currentPreset: ServicePreset? { ServicePreset.all.first { $0.name == selectedPreset } }

    private var canSave: Bool {
        !modelName.trimmingCharacters(in: .whitespaces).isEmpty
            && !serviceName.trimmingCharacters(in: .whitespaces).isEmpty
            && !limits.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    presetPicker
                }
                .listRowBackground(Theme.surface)

                if isCustom {
                    Section("Service") {
                        TextField("Service name", text: $serviceName)
                            .textInputAutocapitalization(.words)
                        Picker(selection: $serviceSymbol) {
                            ForEach(SymbolChoice.all) { choice in
                                Label(choice.name, systemImage: choice.symbol).tag(choice.symbol)
                            }
                        } label: {
                            Label {
                                Text("Icon")
                            } icon: {
                                ServiceBadge(symbol: serviceSymbol, tintHex: tintHex, size: 28)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.secondaryText)
                        tintPicker
                    }
                    .listRowBackground(Theme.surface)
                }

                Section {
                    Button {
                        nameDraft = modelName
                        showNameAlert = true
                    } label: {
                        HStack(spacing: 10) {
                            Text("Model Name")
                                .foregroundStyle(Theme.ink)
                            Spacer(minLength: 12)
                            Text(modelName.isEmpty ? "Not set" : modelName)
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                            Image(systemName: "pencil")
                                .fontWeight(.semibold)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    Picker(selection: $modelSymbol) {
                        Label("Service Icon", systemImage: "square.dashed").tag(String?.none)
                        Divider()
                        ForEach(SymbolChoice.all) { choice in
                            Label(choice.name, systemImage: choice.symbol).tag(Optional(choice.symbol))
                        }
                    } label: {
                        Label {
                            Text("Icon")
                        } icon: {
                            ServiceBadge(symbol: modelSymbol ?? serviceSymbol, tintHex: tintHex, size: 28,
                                         brand: modelSymbol == nil ? serviceName : nil)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.secondaryText)
                } header: {
                    Text("Model")
                } footer: {
                    if let preset = currentPreset {
                        suggestions(preset.suggestedModels)
                    }
                }
                .listRowBackground(Theme.surface)

                Section {
                    ForEach($limits) { $limit in
                        NavigationLink {
                            LimitEditorView(limit: $limit)
                                .onAppear { limitsTouched = true }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: limit.isRecurring ? "calendar" : "timer")
                                    .foregroundStyle(Theme.ink)
                                    .frame(width: 22)
                                (Text(limit.label).fontWeight(.semibold)
                                 + Text(" · \(limit.isRecurring ? "repeats every " : "")\(TimeFormat.duration(limit.duration))")
                                    .foregroundStyle(Theme.secondaryText))
                                    .lineLimit(1)
                            }
                        }
                    }
                    .onDelete { offsets in
                        limitsTouched = true
                        limits.remove(atOffsets: offsets)
                    }
                    .onMove { from, to in
                        limitsTouched = true
                        limits.move(fromOffsets: from, toOffset: to)
                    }

                    Button {
                        limitsTouched = true
                        let used = Set(limits.map(\.label))
                        let next = LimitPreset.all.first { !used.contains($0.label) } ?? LimitPreset.all[3]
                        withAnimation { limits.append(next.makeLimit()) }
                    } label: {
                        Label("Add Another Limit", systemImage: "plus")
                    }
                } header: {
                    Text("Limits")
                } footer: {
                    Text("Track several windows for one model, like a 5-hour and a weekly limit.")
                }
                .listRowBackground(Theme.surface)

                if let editing {
                    Section {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label {
                                Text("Delete Model").foregroundStyle(.red)
                            } icon: {
                                Image(systemName: "trash").foregroundStyle(.red)
                            }
                        }
                        .tint(.red)
                    }
                    .listRowBackground(Theme.surface)
                    .alert("Are you sure you want to delete this?", isPresented: $confirmDelete) {
                        Button("Delete", role: .destructive) {
                            store.deleteModel(serviceID: editing.serviceID, modelID: editing.modelID)
                            dismiss()
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("\(modelName.isEmpty ? "This model" : modelName) and all of its limits will be removed.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(isEditing ? "Edit Model" : "Add Model")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Save" : "Add") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
        }
        .presentationBackground(Theme.canvas)
        .onAppear(perform: load)
        .alert("Model Name", isPresented: $showNameAlert) {
            TextField("e.g. Sonnet 4.5", text: $nameDraft)
                .textInputAutocapitalization(.words)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let trimmed = nameDraft.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { modelName = trimmed }
            }
        } message: {
            Text("What do you want to call this model?")
        }
    }

    // MARK: Pieces

    private static let customTag = "__custom__"

    /// Native menu picker: "Choose Model" on the left, the selection with a dropdown on the right.
    private var presetPicker: some View {
        Picker(selection: Binding(
            get: { selectedPreset ?? Self.customTag },
            set: { tag in
                if let preset = ServicePreset.all.first(where: { $0.name == tag }) {
                    choose(preset)
                } else {
                    chooseCustom()
                }
            }
        )) {
            ForEach(ServicePreset.all) { preset in
                Label(preset.name, systemImage: preset.symbol)
                    .tag(preset.name)
            }
            Divider()
            Label("Custom", systemImage: "slider.horizontal.3")
                .tag(Self.customTag)
        } label: {
            Label {
                Text("Choose Model")
            } icon: {
                ServiceBadge(symbol: isCustom ? serviceSymbol : (currentPreset?.symbol ?? "cpu"),
                             tintHex: tintHex, size: 28, brand: serviceName)
            }
        }
        .pickerStyle(.menu)
        .tint(Theme.secondaryText)
        .sensoryFeedback(.selection, trigger: selectedPreset)
    }

    private func chooseCustom() {
        withAnimation(.snappy) {
            selectedPreset = nil
            if ServicePreset.all.contains(where: { $0.name == serviceName }) {
                serviceName = ""
                serviceSymbol = "cpu"
                tintHex = "2E3A40"
            }
        }
    }

    private var tintPicker: some View {
        HStack {
            ForEach(Self.customTints, id: \.self) { hex in
                Button {
                    withAnimation(.snappy) { tintHex = hex }
                } label: {
                    Circle()
                        .fill(Color(hexString: hex))
                        .frame(width: 26, height: 26)
                        .overlay {
                            if hex == tintHex {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                            }
                        }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 4)
    }

    private func suggestions(_ names: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(names, id: \.self) { name in
                    Button(name) { modelName = name }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Theme.chip, in: Capsule())
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 4)
    }

    // MARK: Logic

    private func choose(_ preset: ServicePreset) {
        withAnimation(.snappy) {
            selectedPreset = preset.name
            serviceName = preset.name
            serviceSymbol = preset.symbol
            tintHex = preset.tintHex
            if !isEditing && !limitsTouched {
                limits = preset.defaultLimits.map { $0.makeLimit() }
            }
        }
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        if let editing,
           let service = store.service(editing.serviceID),
           let model = service.models.first(where: { $0.id == editing.modelID }) {
            apply(service: service)
            modelID = model.id
            modelName = model.name
            modelSymbol = model.symbol
            limits = model.limits
            limitsTouched = true
        } else if let initialServiceID, let service = store.service(initialServiceID) {
            apply(service: service)
            if let preset = currentPreset { limits = preset.defaultLimits.map { $0.makeLimit() } }
        }
    }

    private func apply(service: AIService) {
        selectedPreset = ServicePreset.all.first { $0.name.caseInsensitiveCompare(service.name) == .orderedSame }?.name
        serviceName = service.name
        serviceSymbol = service.symbol
        tintHex = service.tintHex
    }

    private func save() {
        let model = AIModel(
            id: modelID,
            name: modelName.trimmingCharacters(in: .whitespaces),
            symbol: modelSymbol,
            limits: limits
        )
        withAnimation {
            store.upsert(model: model, serviceName: serviceName, symbol: serviceSymbol, tintHex: tintHex)
        }
        dismiss()
    }
}

// MARK: - Limit editor

struct LimitEditorView: View {
    @Binding var limit: UsageLimit

    enum Unit: String, CaseIterable {
        case minutes = "Minutes", hours = "Hours", days = "Days"
        var seconds: TimeInterval {
            switch self {
            case .minutes: 60
            case .hours: 3600
            case .days: 86_400
            }
        }
    }

    @State private var amount = 5
    @State private var unit: Unit = .hours

    var body: some View {
        Form {
            Section("Name") {
                TextField("e.g. 5-hour", text: $limit.label)
            }
            .listRowBackground(Theme.surface)

            Section("Presets") {
                ForEach(LimitPreset.all, id: \.self) { preset in
                    Button {
                        limit.label = preset.label
                        limit.duration = preset.duration
                        syncFromDuration()
                    } label: {
                        HStack {
                            Text(preset.label).foregroundStyle(Theme.ink)
                            Spacer()
                            Text(TimeFormat.duration(preset.duration))
                                .foregroundStyle(Theme.secondaryText)
                            if preset.duration == limit.duration {
                                Image(systemName: "checkmark")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Theme.mint)
                            }
                        }
                    }
                }
            }
            .listRowBackground(Theme.surface)

            Section("Custom Window") {
                Stepper(value: $amount, in: 1...999) {
                    LabeledContent("Length", value: "\(amount) \(unit.rawValue.lowercased())")
                }
                Picker("Unit", selection: $unit) {
                    ForEach(Unit.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(Theme.surface)

            Section {
                Toggle("Recurring schedule", isOn: $limit.isRecurring.animation())
                    .tint(Theme.mint)
                if limit.isRecurring {
                    DatePicker("First reset", selection: $limit.anchor,
                               displayedComponents: [.date, .hourAndMinute])
                }
            } header: {
                Text("Schedule")
            } footer: {
                Text(limit.isRecurring
                     ? "Resets on a fixed schedule every \(TimeFormat.duration(limit.duration).lowercased()), like a weekly plan that renews Monday at 9 AM."
                     : "The countdown starts when you mark the limit as reached.")
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.canvas.ignoresSafeArea())
        .navigationTitle(limit.label.isEmpty ? "Limit" : limit.label)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: syncFromDuration)
        .onChange(of: amount) { _, _ in writeDuration() }
        .onChange(of: unit) { _, _ in writeDuration() }
    }

    private func syncFromDuration() {
        let s = Int(limit.duration)
        if s % 86_400 == 0 && s >= 86_400 * 2 {
            unit = .days; amount = s / 86_400
        } else if s % 3600 == 0 {
            unit = .hours; amount = max(1, s / 3600)
        } else {
            unit = .minutes; amount = max(1, s / 60)
        }
    }

    private func writeDuration() {
        let new = TimeInterval(amount) * unit.seconds
        if new != limit.duration { limit.duration = new }
    }
}

// MARK: - Icon choices

/// Icons offered in the native icon dropdowns.
struct SymbolChoice: Identifiable {
    let name: String
    let symbol: String
    var id: String { symbol }

    static let all: [SymbolChoice] = [
        .init(name: "Sparkles", symbol: "sparkles"),
        .init(name: "Asterisk", symbol: "asterisk"),
        .init(name: "Chat", symbol: "bubble.left"),
        .init(name: "Conversation", symbol: "bubble.left.and.bubble.right"),
        .init(name: "Terminal", symbol: "terminal"),
        .init(name: "Code", symbol: "chevron.left.forwardslash.chevron.right"),
        .init(name: "Cursor", symbol: "cursorarrow"),
        .init(name: "Rocket", symbol: "arrow.up.circle"),
        .init(name: "Brain", symbol: "brain"),
        .init(name: "Thinking", symbol: "brain.head.profile"),
        .init(name: "Chip", symbol: "cpu"),
        .init(name: "Bolt", symbol: "bolt"),
        .init(name: "Magic", symbol: "wand.and.stars"),
        .init(name: "Document", symbol: "doc.text"),
        .init(name: "Image", symbol: "photo"),
        .init(name: "Voice", symbol: "waveform"),
        .init(name: "Search", symbol: "magnifyingglass"),
        .init(name: "Globe", symbol: "globe"),
        .init(name: "Book", symbol: "book"),
        .init(name: "Lightbulb", symbol: "lightbulb"),
        .init(name: "Atom", symbol: "atom"),
        .init(name: "Flame", symbol: "flame"),
        .init(name: "Star", symbol: "star"),
        .init(name: "Fast", symbol: "hare"),
        .init(name: "Slow", symbol: "tortoise"),
    ]
}
