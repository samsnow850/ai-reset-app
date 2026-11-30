import SwiftUI

struct ReorderSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Services") {
                    ForEach(store.services) { service in
                        HStack(spacing: 12) {
                            ServiceBadge(symbol: service.symbol, tintHex: service.tintHex, size: 28, brand: service.name)
                            Text(service.name)
                        }
                    }
                    .onMove { store.moveServices(from: $0, to: $1) }
                    .onDelete { offsets in
                        let ids = offsets.map { store.services[$0].id }
                        for id in ids { store.deleteService(id) }
                    }
                }
                .listRowBackground(Theme.surface)

                ForEach(store.services) { service in
                    Section(service.name) {
                        ForEach(service.models) { model in
                            HStack {
                                Text(model.name)
                                Spacer()
                                Text(model.limits.map(\.label).joined(separator: ", "))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .onMove { store.moveModels(in: service.id, from: $0, to: $1) }
                        .onDelete { offsets in
                            let ids = offsets.map { service.models[$0].id }
                            for id in ids { store.deleteModel(serviceID: service.id, modelID: id) }
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Reorder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .presentationBackground(Theme.canvas)
    }
}
