import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SpotifastWidgets: WidgetBundle {
    var body: some Widget {
        ShortcutsWidget()
        ResumeWidget()
        LikedWidget()
        LyricsLiveActivity()
    }
}

// MARK: Widgets

/// Nothing to refresh: these are ways into the app, so they cost no battery.
private struct Still: TimelineEntry { let date = Date() }

private struct StillProvider: TimelineProvider {
    func placeholder(in context: Context) -> Still { Still() }
    func getSnapshot(in context: Context, completion: @escaping (Still) -> Void) { completion(Still()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Still>) -> Void) {
        completion(Timeline(entries: [Still()], policy: .never))
    }
}

private extension WidgetLink {
    var title: String {
        switch self {
        case .resume: "Play"
        case .liked: "Liked Songs"
        case .search: "Search"
        case .library: "Library"
        }
    }

    var symbol: String {
        switch self {
        case .resume: "play.fill"
        case .liked: "heart.fill"
        case .search: "magnifyingglass"
        case .library: "books.vertical.fill"
        }
    }
}

private struct Backdrop: View {
    var body: some View { LinearGradient(colors: [Color(white: 0.2), Color(white: 0.08)], startPoint: .top, endPoint: .bottom) }
}

/// Play, Liked Songs, Search and Library in a row.
private struct ShortcutsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "shortcuts", provider: StillProvider()) { _ in
            HStack(spacing: 10) {
                ForEach(WidgetLink.allCases, id: \.self) { link in
                    Link(destination: link.url) {
                        VStack(spacing: 8) {
                            Image(systemName: link.symbol).font(.title2.weight(.semibold))
                                .frame(maxWidth: .infinity).frame(height: 56)
                                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            Text(link.title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    .accessibilityLabel(link.title)
                }
            }
            .foregroundStyle(.white)
            .containerBackground(for: .widget) { Backdrop() }
        }
        .configurationDisplayName("Shortcuts")
        .description("Play, Liked Songs, Search and Library.")
        .supportedFamilies([.systemMedium])
    }
}

private struct ResumeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "resume", provider: StillProvider()) { _ in OneLink(link: .resume, detail: "Carry on where you left off") }
            .configurationDisplayName("Play")
            .description("Carries on with your music.")
            .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

private struct LikedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "liked", provider: StillProvider()) { _ in OneLink(link: .liked, detail: "Tap to play") }
            .configurationDisplayName("Liked Songs")
            .description("Plays your Liked Songs.")
            .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

private struct OneLink: View {
    @Environment(\.widgetFamily) private var family
    let link: WidgetLink
    let detail: String

    var body: some View {
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: link.symbol).font(.title2.weight(.semibold))
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: link.symbol).font(.title.weight(.semibold))
                    Spacer(minLength: 0)
                    Text(link.title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .foregroundStyle(.white)
            }
        }
        .containerBackground(for: .widget) { Backdrop() }
        .widgetURL(link.url)
        .accessibilityLabel(link.title)
    }
}

// MARK: The line being sung, on the Lock Screen and in the Dynamic Island

/// Has no buttons: Apple's own player is right beside it and has them.
private struct LyricsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsAttributes.self) { context in
            SungLine(state: context.state, stale: context.isStale)
                .padding(16)
                .activityBackgroundTint(.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { SungLine(state: context.state, stale: context.isStale) }
            } compactLeading: {
                Image(systemName: "quote.bubble.fill")
            } compactTrailing: {
                Text(context.state.title).font(.caption2.weight(.semibold)).lineLimit(1).frame(maxWidth: 64)
            } minimal: {
                Image(systemName: "quote.bubble.fill")
            }
        }
    }
}

private struct SungLine: View {
    let state: LyricsAttributes.ContentState
    /// The app stopped sending: the line would be an old one.
    let stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(state.title) · \(state.artist)").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            if !stale {
                Text(state.line.isEmpty ? "♪" : state.line).font(.title3.weight(.bold)).lineLimit(2)
                    .opacity(state.playing ? 1 : 0.6)
                if !state.next.isEmpty {
                    Text(state.next).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
