import SwiftUI

/// The app's icon in other colors, made by `tools/make-icons.py`.
enum AppIcon: String, CaseIterable, Identifiable {
    case green = "Green", blue = "Blue", purple = "Purple", pink = "Pink", red = "Red", orange = "Orange", gold = "Gold", silver = "Silver"
    var id: String { rawValue }
    /// As iOS knows it; nil is the app's own.
    var file: String? { self == .green ? nil : "AppIcon-\(rawValue)" }
    var preview: String { "IconPreview-\(rawValue)" }

    @MainActor static var now: AppIcon {
        let name = UIApplication.shared.alternateIconName
        return allCases.first { $0.file == name } ?? .green
    }
}

struct AppIconView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @State private var now = AppIcon.now

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 16)], spacing: 20) {
                ForEach(AppIcon.allCases) { icon in
                    Button { Task { await pick(icon) } } label: {
                        VStack(spacing: 8) {
                            Image(icon.preview).resizable().scaledToFit()
                                .frame(width: 76, height: 76)
                                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                                .padding(4)
                                .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous)
                                    .strokeBorder(theme.text, lineWidth: 2.5).opacity(icon == now ? 1 : 0))
                            Text(icon.rawValue).font(.footnote.weight(icon == now ? .bold : .regular)).foregroundStyle(theme.text)
                        }
                    }
                    .buttonStyle(CleanTapStyle())
                    .accessibilityLabel(icon.rawValue)
                    .accessibilityAddTraits(icon == now ? .isSelected : [])
                    .accessibilityIdentifier("icon-\(icon.rawValue)")
                }
            }
            .padding(20)
        }
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func pick(_ icon: AppIcon) async {
        guard icon != now else { return }
        do {
            try await UIApplication.shared.setAlternateIconName(icon.file)
            now = icon
        } catch {
            model.say("The icon couldn’t be changed", icon: "exclamationmark.circle")
        }
    }
}
