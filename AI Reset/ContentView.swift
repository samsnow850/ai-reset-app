import SwiftUI

struct EditModelTarget: Identifiable {
    let serviceID: UUID
    let modelID: UUID
    var id: UUID { modelID }
}

struct AddRequest: Identifiable {
    let id = UUID()
    var serviceID: UUID?
}

struct ExhaustRequest: Identifiable {
    let id = UUID()
    let ref: LimitRef
    /// true = the limit was used up; false = only scheduling the reset.
    let usedUp: Bool
}

struct ContentView: View {
    @Environment(AppStore.self) private var store
    @State private var path: [LimitRef] = []
    @State private var addRequest: AddRequest?
    @State private var showReorder = false
    @State private var editTarget: EditModelTarget?
    @State private var exhaustRequest: ExhaustRequest?
    @State private var deleteTarget: EditModelTarget?
    @State private var haptic = 0

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.services.isEmpty {
                    emptyState
                } else {
                    dashboard
                }
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("AI Reset")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !store.services.isEmpty {
                        Button { showReorder = true } label: {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                        .accessibilityLabel("Reorder")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { addRequest = AddRequest() } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Model")
                }
            }
            .navigationDestination(for: LimitRef.self) { ref in
                ModelDetailView(ref: ref)
            }
        }
        .sheet(item: $addRequest) { request in
            ModelEditorSheet(editing: nil, initialServiceID: request.serviceID)
        }
        .sheet(item: $editTarget) { target in
            ModelEditorSheet(editing: target)
        }
        .sheet(item: $exhaustRequest) { request in
            MarkExhaustedSheet(ref: request.ref, preselectUsedUp: request.usedUp)
        }
        .sheet(isPresented: $showReorder) {
            ReorderSheet()
        }
        .alert(
            "Are you sure you want to delete this?",
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })
        ) {
            Button("Delete", role: .destructive) {
                if let t = deleteTarget {
                    withAnimation { store.deleteModel(serviceID: t.serviceID, modelID: t.modelID) }
                }
                deleteTarget = nil
            }
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("This model and all of its limits will be removed.")
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: haptic)
    }

    // MARK: Dashboard

    private var dashboard: some View {
        List {
            Section {
                SummaryRow()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }

            ForEach(store.services) { service in
                Section {
                    ServiceHeaderRow(service: service)
                        .listRowSeparator(.hidden)
                        .contextMenu {
                            Button("Add Model to \(service.name)", systemImage: "plus") {
                                addRequest = AddRequest(serviceID: service.id)
                            }
                            Button("Delete \(service.name)", systemImage: "trash", role: .destructive) {
                                withAnimation { store.deleteService(service.id) }
                            }
                        }

                    ForEach(service.models) { model in
                        ForEach(model.limits) { limit in
                            let ref = LimitRef(serviceID: service.id, modelID: model.id, limitID: limit.id)
                            NavigationLink(value: ref) {
                                LimitRow(model: model, limit: limit)
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                leadingSwipe(ref: ref, limit: limit)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                // No destructive role here: it would slide the row away before the alert answers.
                                Button {
                                    deleteTarget = EditModelTarget(serviceID: service.id, modelID: model.id)
                                } label: { Label("Delete", systemImage: "trash") }
                                .tint(.red)
                                Button {
                                    editTarget = EditModelTarget(serviceID: service.id, modelID: model.id)
                                } label: { Label("Edit", systemImage: "pencil") }
                                .tint(Theme.secondaryText)
                            }
                            .contextMenu {
                                contextMenu(ref: ref, limit: limit, service: service, model: model)
                            }
                        }
                    }
                }
                .listRowBackground(Theme.surface)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(16)
        .scrollContentBackground(.hidden)
        .animation(.smooth, value: store.services)
    }

    @ViewBuilder
    private func leadingSwipe(ref: LimitRef, limit: UsageLimit) -> some View {
        if limit.resetAt == nil {
            Button {
                exhaustRequest = ExhaustRequest(ref: ref, usedUp: true)
            } label: { Label("Limit Reached", systemImage: "hourglass") }
            .tint(Theme.coral)
        } else {
            Button {
                haptic += 1
                withAnimation { store.resetNow(ref) }
            } label: { Label("Reset", systemImage: "arrow.counterclockwise") }
            .tint(Theme.mint)
        }
    }

    @ViewBuilder
    private func contextMenu(ref: LimitRef, limit: UsageLimit, service: AIService, model: AIModel) -> some View {
        if limit.resetAt == nil {
            Button("Limit Reached…", systemImage: "hourglass") {
                exhaustRequest = ExhaustRequest(ref: ref, usedUp: true)
            }
            Button("Schedule Reset…", systemImage: "calendar.badge.clock") {
                exhaustRequest = ExhaustRequest(ref: ref, usedUp: false)
            }
            Button("Start \(TimeFormat.duration(limit.duration)) Timer", systemImage: "timer") {
                haptic += 1
                withAnimation { store.restart(ref) }
            }
        } else {
            Button("Reset Now", systemImage: "arrow.counterclockwise") {
                withAnimation { store.resetNow(ref) }
            }
            Button("Restart", systemImage: "arrow.clockwise") {
                withAnimation { store.restart(ref) }
            }
            if limit.pausedAt == nil {
                Button("Pause", systemImage: "pause") { store.pause(ref) }
            } else {
                Button("Resume", systemImage: "play") { store.resume(ref) }
            }
            Button("Change Reset Time…", systemImage: "calendar") {
                exhaustRequest = ExhaustRequest(ref: ref, usedUp: limit.exhaustedAt != nil)
            }
        }
        Divider()
        Button("Edit Model", systemImage: "pencil") {
            editTarget = EditModelTarget(serviceID: service.id, modelID: model.id)
        }
        Button("Delete Model", systemImage: "trash", role: .destructive) {
            deleteTarget = EditModelTarget(serviceID: service.id, modelID: model.id)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Models Yet", systemImage: "timer")
        } description: {
            Text("Add the AI services you use and track when each usage limit resets.")
        } actions: {
            Button("Add Model") { addRequest = AddRequest() }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Theme.onInk)
        }
    }
}

// MARK: - Rows

struct SummaryRow: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let statuses = store.services.flatMap { $0.models.flatMap { $0.limits.map { $0.status(at: context.date) } } }
            let available = statuses.filter(\.isAvailable).count
            let limited = statuses.count - available
            let next = statuses.compactMap { status -> TimeInterval? in
                if case .limited(let r) = status { return r }
                if case .scheduled(let r) = status { return r }
                return nil
            }.min()

            HStack(spacing: 8) {
                pill(value: "\(available)", label: "Available", color: Theme.mint)
                pill(value: "\(limited)", label: "Limited", color: Theme.coral)
                if let next {
                    pill(value: TimeFormat.compact(next), label: "Next:", color: Theme.amber, valueFirst: false)
                } else {
                    pill(value: "", label: "All clear", color: Theme.mint, valueFirst: false)
                }
            }
        }
    }

    private func pill(value: String, label: String, color: Color, valueFirst: Bool = true) -> some View {
        HStack(spacing: 4) {
            if valueFirst {
                Text(value).fontWeight(.bold).foregroundStyle(color)
                Text(label).foregroundStyle(.primary.opacity(0.8))
            } else {
                Text(label).foregroundStyle(.primary.opacity(0.8))
                if !value.isEmpty {
                    Text(value).fontWeight(.bold).foregroundStyle(color)
                        .contentTransition(.numericText())
                }
            }
        }
        .font(.subheadline)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(color.opacity(0.15), in: Capsule())
    }
}

struct ServiceHeaderRow: View {
    let service: AIService

    var body: some View {
        HStack(spacing: 12) {
            ServiceBadge(symbol: service.symbol, tintHex: service.tintHex, brand: service.name)
            Text(service.name)
                .font(.title3.weight(.semibold))
            Spacer()
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

struct LimitRow: View {
    let model: AIModel
    let limit: UsageLimit

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let status = limit.status(at: context.date)
            let fraction = limit.remainingFraction(at: context.date)
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if let symbol = model.symbol {
                            Image(systemName: symbol)
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        Text(model.name)
                            .fontWeight(.semibold)
                            .lineLimit(2)
                    }
                    Text("\(limit.label) limit")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                    statusText(status)
                        .padding(.top, 2)
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                CapsuleBar(fraction: fraction, color: barColor(status))
                    .frame(width: 96)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }

    private func statusText(_ status: UsageLimit.Status) -> Text {
        switch status {
        case .available:
            return Text("Available").foregroundStyle(Theme.mint)
        case .limited(let remaining):
            return Text("Resets in \(TimeFormat.compact(remaining))").foregroundStyle(Theme.coral)
        case .scheduled(let remaining):
            return Text("Resets in \(TimeFormat.compact(remaining))").foregroundStyle(Theme.amber)
        case .paused(let remaining):
            return Text("Paused · \(TimeFormat.compact(remaining)) left").foregroundStyle(Theme.secondaryText)
        }
    }

    private func barColor(_ status: UsageLimit.Status) -> Color {
        switch status {
        case .available: Theme.mint
        case .limited: Theme.coral
        case .scheduled: Theme.amber
        case .paused: Theme.secondaryText.opacity(0.6)
        }
    }
}
