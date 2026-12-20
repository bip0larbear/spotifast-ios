import SwiftUI

struct QueueView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                if model.queue.isEmpty {
                    Text("Nothing is queued. Play a playlist or an album and its songs show here.")
                        .foregroundStyle(theme.dim).listRowBackground(Color.clear)
                } else {
                    if model.queue.indices.contains(model.index) {
                        Section("Now playing") {
                            row(model.queue[model.index], at: model.index)
                        }
                    }
                    let yours = model.index + 1
                    let rest = yours + model.userQueued
                    if model.userQueued > 0 {
                        Section("Queued by you") {
                            ForEach(Array(model.queue.enumerated()).filter { $0.offset >= yours && $0.offset < rest }, id: \.offset) { pair in
                                row(pair.element, at: pair.offset)
                            }
                            .onMove { from, to in
                                model.moveQueue(from: IndexSet(from.map { $0 + yours }), to: to + yours)
                            }
                            .onDelete { offsets in
                                model.removeFromQueue(at: IndexSet(offsets.map { $0 + yours }))
                            }
                        }
                    }
                    Section(model.playingFrom.isEmpty ? "Next up" : "Next from \(model.playingFrom)") {
                        ForEach(Array(model.queue.enumerated()).filter { $0.offset >= rest }, id: \.offset) { pair in
                            row(pair.element, at: pair.offset)
                        }
                        .onMove { from, to in
                            model.moveQueue(from: IndexSet(from.map { $0 + rest }), to: to + rest)
                        }
                        .onDelete { offsets in
                            model.removeFromQueue(at: IndexSet(offsets.map { $0 + rest }))
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.background)
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .bottomBar) { Button("Clear upcoming", role: .destructive) { model.clearUpcoming() } }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }

    private func row(_ track: Track, at offset: Int) -> some View {
        Button { model.jump(to: offset) } label: { TrackRow(track: track) }
            .buttonStyle(.plain)
            .listRowBackground(theme.background)
    }
}
