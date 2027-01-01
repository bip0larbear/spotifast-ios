import SwiftUI
import UIKit

/// Five colours for a theme out of a photo: a dark page in the photo's main
/// colour and its liveliest colour for what's lit. The words always stay
/// readable, whatever the photo.
enum PhotoColours {
    static func palette(from image: CGImage) -> Palette? { palettes(from: image)?.dark }

    /// A dark set, and a pale one with dark words.
    static func palettes(from image: CGImage) -> (dark: Palette, bright: Palette)? {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

        // Twelve kinds of colour; how much of each, and how lively it is.
        var amount = [Double](repeating: 0, count: 12), lively = amount, x = amount, y = amount
        for i in 0..<(side * side) {
            let (h, s, b) = hsb(Double(pixels[i * 4]) / 255, Double(pixels[i * 4 + 1]) / 255, Double(pixels[i * 4 + 2]) / 255)
            let kind = min(11, Int(h * 12)), weight = s * b
            amount[kind] += weight
            lively[kind] += weight * weight
            x[kind] += cos(h * 2 * .pi) * weight; y[kind] += sin(h * 2 * .pi) * weight
        }
        let total = amount.reduce(0, +) / Double(side * side)
        func hue(_ kind: Int) -> Double { (atan2(y[kind], x[kind]) / (2 * .pi) + 1).truncatingRemainder(dividingBy: 1) }
        // A black and white photo gets greys, not a colour made up from noise.
        let grey = total < 0.04
        let main = amount.indices.max { amount[$0] < amount[$1] } ?? 0
        let bright = lively.indices.max { lively[$0] < lively[$1] } ?? 0
        let ground = hue(main), lit = hue(bright), tint = grey ? 0 : 1.0
        let night = Palette(name: "Your photo", background: hex(ground, 0.45 * tint, 0.10), tile: hex(ground, 0.38 * tint, 0.21),
                       text: hex(ground, 0.05 * tint, 0.98), dim: hex(ground, 0.14 * tint, 0.74), accent: hex(lit, 0.55 * tint, 0.96))
        let day = Palette(name: "Your photo, bright", background: hex(ground, 0.05 * tint, 0.97), tile: hex(ground, 0.10 * tint, 0.90),
                             text: hex(ground, 0.45 * tint, 0.13), dim: hex(ground, 0.30 * tint, 0.36), accent: hex(lit, 0.85 * tint, 0.55), dark: false)
        return (night, day)
    }

    private static func hsb(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let top = max(r, g, b), span = top - min(r, g, b)
        guard span > 0 else { return (0, 0, top) }
        let h = top == r ? (g - b) / span : top == g ? (b - r) / span + 2 : (r - g) / span + 4
        return ((h / 6 + 1).truncatingRemainder(dividingBy: 1), span / top, top)
    }

    private static func hex(_ h: Double, _ s: Double, _ b: Double) -> String { Color(hue: h, saturation: s, brightness: b).hex }
}

/// Which part of your picture shows: 0 is its left or top edge, 1 the other.
struct PictureSpot: Equatable {
    var x = 0.5, y = 0.5, zoom = 1.0
    static let zooms = 1.0...4.0

    init(x: Double? = nil, y: Double? = nil, zoom: Double? = nil) {
        func kept(_ v: Double?, _ range: ClosedRange<Double>, _ usual: Double) -> Double {
            guard let v, v.isFinite else { return usual }
            return min(max(v, range.lowerBound), range.upperBound)
        }
        self.x = kept(x, 0...1, 0.5); self.y = kept(y, 0...1, 0.5); self.zoom = kept(zoom, Self.zooms, 1)
    }

    /// Where the picture lies so that it fills `room`.
    func frame(of picture: CGSize, in room: CGSize) -> CGRect {
        guard picture.width > 0, picture.height > 0 else { return CGRect(origin: .zero, size: room) }
        let scale = max(room.width / picture.width, room.height / picture.height) * zoom
        let size = CGSize(width: picture.width * scale, height: picture.height * scale)
        return CGRect(origin: CGPoint(x: (room.width - size.width) * x, y: (room.height - size.height) * y), size: size)
    }

    /// In a room of another shape than the phone's: what's in the upper middle of
    /// the phone's screen stays in the upper middle here, so a face isn't cut off.
    func frame(of picture: CGSize, in room: CGSize, like phone: CGSize?) -> CGRect {
        let here = frame(of: picture, in: room)
        guard let phone, phone.width > 0, phone.height > 0, here.width > 0, here.height > 0 else { return here }
        let there = frame(of: picture, in: phone)
        let x = room.width * 0.5 - (phone.width * 0.5 - there.minX) / there.width * here.width
        let y = room.height * 0.26 - (phone.height * 0.26 - there.minY) / there.height * here.height
        return CGRect(x: min(0, max(room.width - here.width, x)), y: min(0, max(room.height - here.height, y)), width: here.width, height: here.height)
    }

    /// Dragged by a finger: the picture goes along and stops at its edges.
    func moved(by drag: CGSize, picture: CGSize, room: CGSize) -> PictureSpot {
        let size = frame(of: picture, in: room).size
        let spareX = size.width - room.width, spareY = size.height - room.height
        return PictureSpot(x: spareX > 1 ? x - drag.width / spareX : x, y: spareY > 1 ? y - drag.height / spareY : y, zoom: zoom)
    }
}

/// Move and zoom your picture, on the real screen it lies behind. A slider
/// does what a pinch does, so nothing here has to be guessed.
struct PictureMover: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    let look: Theme
    let image: UIImage
    let done: (PictureSpot, Double) -> Void
    @State private var fade: Double
    @State private var spot: PictureSpot
    @State private var from: PictureSpot?
    @State private var pinchedFrom: Double?

    init(look: Theme, image: UIImage, done: @escaping (PictureSpot, Double) -> Void) {
        self.look = look; self.image = image; self.done = done
        _spot = State(initialValue: look.pictureSpot)
        _fade = State(initialValue: look.pictureFade)
    }

    var body: some View {
        GeometryReader { geo in
            let room = PhoneShape.size
            // Full-screen art hides the picture on Now Playing.
            PhonePreview(look: look.with { $0.pictureSpot = spot; $0.pictureFade = fade }, screen: look.layout == .fullArt || look.artBlur ? .home : .nowPlaying)
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2)
                    .onChanged { g in
                        let start = from ?? spot
                        from = start
                        var next = start.moved(by: g.translation, picture: image.size, room: room)
                        next.zoom = spot.zoom
                        spot = next
                    }
                    .onEnded { _ in from = nil })
                .simultaneousGesture(MagnifyGesture()
                    .onChanged { g in
                        let start = pinchedFrom ?? spot.zoom
                        pinchedFrom = start
                        spot = PictureSpot(x: spot.x, y: spot.y, zoom: start * g.magnification)
                    }
                    .onEnded { _ in pinchedFrom = nil })
                .accessibilityElement()
                .accessibilityLabel("Your picture").accessibilityHint("Drag to move it")
                .accessibilityIdentifier("pictureStage")
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottom) {
            VStack(spacing: 6) {
                Text("Drag your picture to where you want it").font(.subheadline.weight(.semibold))
                HStack(spacing: 12) {
                    Image(systemName: "minus.magnifyingglass").accessibilityHidden(true)
                    Slider(value: Binding(get: { spot.zoom }, set: { spot = PictureSpot(x: spot.x, y: spot.y, zoom: $0) }), in: PictureSpot.zooms)
                        .tint(.white).accessibilityLabel("Zoom").accessibilityIdentifier("pictureZoom")
                    Image(systemName: "plus.magnifyingglass").accessibilityHidden(true)
                }
                HStack(spacing: 12) {
                    Text("Clear").font(.caption)
                    Slider(value: $fade, in: OwnPicture.fades)
                        .tint(.white).accessibilityLabel(look.scheme == .dark ? "Darker" : "Paler").accessibilityIdentifier("pictureFadeHere")
                    Text(look.scheme == .dark ? "Dark" : "Pale").font(.caption)
                }
                HStack {
                    BarButton("Cancel") { dismiss() }
                    Spacer()
                    if spot != look.pictureSpot {
                        BarButton("Put it back") { withAnimation(.easeInOut(duration: 0.2)) { spot = look.pictureSpot } }.accessibilityIdentifier("pictureBack")
                        Spacer()
                    }
                    BarButton("Done", bold: true) { done(spot, fade); dismiss() }.accessibilityIdentifier("pictureDone")
                }
            }
            .foregroundStyle(.white)
            .padding(16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, 12).padding(.bottom, 8)
            // Out of the way while the picture moves: the buttons under it are what it has to fit.
            .opacity(from == nil && pinchedFrom == nil ? 1 : 0.12)
            .animation(.easeInOut(duration: 0.2), value: from == nil && pinchedFrom == nil)
        }
        .environment(\.theme, .midnight)
        .preferredColorScheme(.dark)
    }
}
