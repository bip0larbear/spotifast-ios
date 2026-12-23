import ImageIO
import SwiftUI
import UIKit

/// Your own picture behind a theme of yours. Made smaller and written again
/// without its details (place, camera) when picked, and kept only on this
/// phone: a shared theme never has it or names it.
enum OwnPicture {
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Theme pictures", isDirectory: true)
    /// Sharp on the biggest iPhone, about half a megabyte.
    static let longest = 1800
    /// How much of the theme's background lies over it, so words stay readable.
    static let fades = 0.45...0.9
    static let usualFade = 0.6

    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 2
        return cache
    }()

    private static func file(_ id: String) -> URL { folder.appendingPathComponent(id + ".jpg") }

    static func image(_ id: String) -> UIImage? {
        if let kept = memory.object(forKey: id as NSString) { return kept }
        guard let raw = UIImage(contentsOfFile: file(id).path) else { return nil }
        // Decoded once, here, not each time a page is drawn.
        let ready = raw.preparingForDisplay() ?? raw
        memory.setObject(ready, forKey: id as NSString)
        return ready
    }

    /// The picture's name for the theme, or nil if it can't be read.
    static func keep(_ data: Data) -> String? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: longest] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let jpeg = UIImage(cgImage: small).jpegData(compressionQuality: 0.82) else { return nil }
        let id = UUID().uuidString.lowercased()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try jpeg.write(to: file(id), options: .atomic)
        } catch { return nil }
        return id
    }

    /// Removes pictures no theme uses any more. Not new ones: a theme being
    /// made isn't saved yet.
    static func tidy(keeping used: Set<String>, olderThan age: TimeInterval = 86_400, now: Date = Date()) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where !used.contains(file.deletingPathExtension().lastPathComponent) {
            let made = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? now
            if now.timeIntervalSince(made) >= age { try? FileManager.default.removeItem(at: file) }
        }
    }
}

/// What lies behind a page: the theme's colour, and your picture under it if
/// the theme has one.
struct PageBackground: View {
    @Environment(\.theme) private var theme
    var body: some View {
        if let id = theme.picture, let image = OwnPicture.image(id) {
            PictureFill(image: image, spot: theme.pictureSpot).overlay(theme.background.opacity(theme.pictureFade))
        } else {
            theme.background
        }
    }
}

/// Fills its place without pushing it wider.
struct PictureFill: View {
    let image: UIImage
    var spot = PictureSpot()
    var body: some View {
        Color.clear.overlay {
            GeometryReader { room in
                let place = spot.frame(of: image.size, in: room.size)
                Image(uiImage: image).resizable().frame(width: place.width, height: place.height).offset(x: place.minX, y: place.minY)
            }
        }
        .clipped().accessibilityHidden(true)
    }
}

extension View {
    func pageBackground() -> some View { background { PageBackground().ignoresSafeArea() } }
}
