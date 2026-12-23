import Foundation

/// Where a widget's tap leads in the app. A widget can only name one of
/// these: anything else in a link is ignored.
enum WidgetLink: String, CaseIterable {
    case resume, liked, search, library

    var url: URL { URL(string: "spotifast://widget/\(rawValue)")! }

    init?(_ url: URL) {
        guard url.scheme == "spotifast", url.host() == "widget", url.pathComponents.count == 2,
              let link = WidgetLink(rawValue: url.lastPathComponent) else { return nil }
        self = link
    }
}
