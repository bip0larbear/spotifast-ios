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
                    Section("Next up") {
                        ForEach(Array(model.queue.enumerated()).filter { $0.offset > model.index }, id: \.offset) { pair in
                            row(pair.element, at: pair.offset)
                        }
                        .onMove { from, to in
                            let base = model.index + 1
                            model.moveQueue(from: IndexSet(from.map { $0 + base }), to: to + base)
                        }
                        .onDelete { offsets in
                            let base = model.index + 1
                            model.removeFromQueue(at: IndexSet(offsets.map { $0 + base }))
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
