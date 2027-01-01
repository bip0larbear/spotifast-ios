import ImageIO
import SwiftUI
import UIKit
import Vision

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
        cache.countLimit = 3
        return cache
    }()

    private static func file(_ id: String) -> URL { PackedPhoto.of(id)?.url ?? folder.appendingPathComponent(id + ".jpg") }

    static func image(_ id: String) -> UIImage? {
        if let kept = memory.object(forKey: id as NSString) { return kept }
        guard let raw = UIImage(contentsOfFile: file(id).path) else { return nil }
        // Decoded once, here, not each time a page is drawn.
        let ready = raw.preparingForDisplay() ?? raw
        memory.setObject(ready, forKey: id as NSString)
        return ready
    }

    /// The picture as the theme prints it. Made once, kept beside the photo.
    static func image(_ id: String, look: PictureLook, dark: Color, light: Color) -> UIImage? {
        guard look != .natural else { return image(id) }
        // The number goes up when the print changes, so it's printed again.
        let name = "\(id)~\(look.rawValue)" + (look.sparesSubject ? "4" : "") + (look == .twoColours ? "~\(dark.hex.dropFirst())\(light.hex.dropFirst())" : "")
        if let kept = image(name) { return kept }
        guard let photo = image(id)?.cgImage else { return nil }
        let made = UIImage(cgImage: look.treat(photo, dark: UIColor(dark), light: UIColor(light), alone: look.sparesSubject ? alone(id) : nil))
        memory.setObject(made, forKey: name as NSString)
        if look != .twoColours { try? made.jpegData(compressionQuality: 0.82)?.write(to: file(name), options: .atomic) }
        return made
    }

    /// The same, thumbnail sized.
    static func small(_ id: String, look: PictureLook, dark: Color, light: Color) -> UIImage? {
        let name = "\(id) \(look.rawValue) \(look == .twoColours ? dark.hex + light.hex : "")" as NSString
        if let kept = thumbs.object(forKey: name) { return kept }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 360] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(file(id) as CFURL, nil), let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        let made = UIImage(cgImage: look.treat(thumb, dark: UIColor(dark), light: UIColor(light), alone: look.sparesSubject ? alone(id) : nil))
        thumbs.setObject(made, forKey: name)
        return made
    }
    /// Printed once each: a row of moods is drawn again at every tap.
    private static let thumbs: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 24
        return cache
    }()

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

    /// Cut-outs have a memory of their own: a theme can have a few at once.
    private static let cuts: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = ThemeLayer.most
        return cache
    }()
    static let longestCut = 1000

    static func cut(_ id: String) -> UIImage? {
        if let kept = cuts.object(forKey: id as NSString) { return kept }
        guard let raw = UIImage(contentsOfFile: folder.appendingPathComponent(id + ".png").path) else { return nil }
        let ready = raw.preparingForDisplay() ?? raw
        cuts.setObject(ready, forKey: id as NSString)
        return ready
    }

    /// Who or what stands out in a photo, without the rest of it; nil if nothing does.
    /// Found on the phone, as when you hold a photo in Photos.
    static func cutOut(_ data: Data) -> (id: String, tall: Double)? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: longest] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let photo = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let found = Demo.cutOut ?? subject(of: photo), found.width > 8, found.height > 8 else { return nil }
        // Small enough to be drawn with a page, sharp enough for the whole width of the screen.
        let scale = min(1, CGFloat(longestCut) / CGFloat(max(found.width, found.height)))
        let size = CGSize(width: CGFloat(found.width) * scale, height: CGFloat(found.height) * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = false
        let png = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in UIImage(cgImage: found).draw(in: CGRect(origin: .zero, size: size)) }
        let id = UUID().uuidString.lowercased()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try png.write(to: folder.appendingPathComponent(id + ".png"), options: .atomic)
        } catch { return nil }
        return (id, Double(size.height / size.width))
    }

    /// Found once for a photo, also when there's nobody in it.
    private static let found: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 2
        return cache
    }()

    /// Who or what the photo is of, where it is in the photo, the rest see-through.
    private static func alone(_ id: String) -> CGImage? {
        if let kept = found.object(forKey: id as NSString) { return kept.cgImage }
        guard let photo = image(id)?.cgImage else { return nil }
        let one = Demo.alone(in: CGSize(width: photo.width, height: photo.height)) ?? subject(of: photo, whole: true)
        found.setObject(one.map { UIImage(cgImage: $0) } ?? UIImage(), forKey: id as NSString)
        return one
    }

    /// The same, kept on the phone beside the photo: finding it takes a moment.
    static func who(_ id: String) -> UIImage? {
        if let ready = whoReady(id) { return ready }
        let kept = folder.appendingPathComponent(id + "~who.png")
        if let raw = UIImage(contentsOfFile: kept.path) {
            let ready = raw.preparingForDisplay() ?? raw
            cuts.setObject(ready, forKey: (id + "~who") as NSString)
            return ready
        }
        guard let found = alone(id) else { return nil }
        let scale = min(1, 1400 / CGFloat(max(found.width, found.height))), format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = false
        let size = CGSize(width: CGFloat(found.width) * scale, height: CGFloat(found.height) * scale)
        let made = UIGraphicsImageRenderer(size: size, format: format).image { _ in UIImage(cgImage: found).draw(in: CGRect(origin: .zero, size: size)) }
        try? made.pngData()?.write(to: kept, options: .atomic)
        cuts.setObject(made, forKey: (id + "~who") as NSString)
        return made
    }
    static func whoReady(_ id: String) -> UIImage? { cuts.object(forKey: (id + "~who") as NSString) }

    private static func subject(of photo: CGImage, whole: Bool = false) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: photo)
        guard (try? handler.perform([request])) != nil, let result = request.results?.first, !result.allInstances.isEmpty,
              let cut = try? result.generateMaskedImage(ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: !whole) else { return nil }
        let image = CIImage(cvPixelBuffer: cut)
        return CIContext().createCGImage(image, from: image.extent)
    }

    /// Removes pictures no theme uses any more. Not new ones: a theme being
    /// made isn't saved yet.
    static func tidy(keeping used: Set<String>, olderThan age: TimeInterval = 86_400, now: Date = Date()) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where !used.contains(String(file.deletingPathExtension().lastPathComponent.prefix { $0 != "~" })) {
            let made = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? now
            if now.timeIntervalSince(made) >= age { try? FileManager.default.removeItem(at: file) }
        }
    }
}

/// What lies behind a page: the theme's colour, and your picture under it if
/// the theme has one.
struct PageBackground: View {
    @Environment(\.theme) private var theme
    /// Only the colours: the photo and stickers are elsewhere on the page.
    var plain = false
    var body: some View {
        ground.overlay { if !plain { LayerArt(look: theme, place: .pages) } }
    }

    @ViewBuilder private var ground: some View {
        if !plain, let image = theme.ownPicture {
            PictureFill(image: image, spot: theme.pictureSpot).overlay(theme.background.opacity(theme.pictureFade))
        } else if let foot = theme.fadeTo {
            LinearGradient(colors: [theme.background, foot], startPoint: .top, endPoint: .bottom)
        } else {
            theme.background
        }
    }
}

/// Fills its place without pushing it wider.
struct PictureFill: View {
    let image: UIImage
    var spot = PictureSpot()
    var phone: CGSize?
    var body: some View {
        Color.clear.overlay {
            GeometryReader { room in
                let place = spot.frame(of: image.size, in: room.size, like: phone)
                Image(uiImage: image).resizable().frame(width: place.width, height: place.height).offset(x: place.minX, y: place.minY)
            }
        }
        .clipped().accessibilityHidden(true)
    }
}

extension View {
    func pageBackground() -> some View { background { PageBackground().ignoresSafeArea() } }
}
