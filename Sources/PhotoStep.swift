import SwiftUI
import Vision

/// Who the photo is of, found on the phone; nothing leaves it.
enum PhotoSubject {
    /// The faces, or else the pets, in one frame: 0 to 1 from the top left.
    static func find(_ image: CGImage) -> CGRect? {
        let faces = VNDetectFaceRectanglesRequest(), pets = VNRecognizeAnimalsRequest()
        // One at a time: where one can't run, the other still can.
        for request in [faces, pets] as [VNImageBasedRequest] {
            try? VNImageRequestHandler(cgImage: image).perform([request])
            let boxes = (request.results as? [VNDetectedObjectObservation])?.filter { $0.confidence > 0.5 }.map(\.boundingBox) ?? []
            // Somebody small in the distance doesn't count beside a big face.
            let most = boxes.map { $0.width * $0.height }.max() ?? 0
            let main = boxes.filter { $0.width * $0.height > most * 0.3 }
            if let first = main.first {
                let all = main.dropFirst().reduce(first) { $0.union($1) }
                return CGRect(x: all.minX, y: 1 - all.maxY, width: all.width, height: all.height)
            }
        }
        return nil
    }
}

extension PictureSpot {
    /// The subject in the middle and in the upper third, clear of the title and the buttons.
    init(keeping subject: CGRect, of picture: CGSize, in room: CGSize) {
        let high = room.height * 0.26
        var best = PictureSpot(), miss = CGFloat.infinity
        // A little closer when there's no room to move it, never so close that it's cut off.
        for zoom in [1, 1.15, 1.3] {
            let size = PictureSpot(zoom: zoom).frame(of: picture, in: room).size
            if zoom > 1, subject.width * size.width > room.width * 0.9 { break }
            let spareX = room.width - size.width, spareY = room.height - size.height
            let spot = PictureSpot(x: abs(spareX) > 1 ? (room.width * 0.5 - subject.midX * size.width) / spareX : 0.5,
                                   y: abs(spareY) > 1 ? (high - subject.midY * size.height) / spareY : 0.5, zoom: zoom)
            let there = spot.frame(of: picture, in: room)
            let off = abs(there.minY + subject.midY * there.height - high)
            if off < miss - room.height * 0.02 { best = spot; miss = off }
        }
        self = best
    }
}

/// Right after a photo is picked: the real Now Playing with it, a few finished
/// moods, how dark, and it's done. Everything else waits behind "Change more".
struct PhotoStep: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var spec: ThemeSpec
    @State private var from: PictureSpot?
    @State private var pinchedFrom: Double?
    /// The mood just touched, lit while its picture is being printed.
    @State private var coming: String?
    /// Whether you hid or showed the cover yourself: then every mood keeps it so.
    @State private var ownCover: Bool?
    let image: UIImage
    let colours: (dark: Palette, bright: Palette)?
    let dress: (Theme) -> Theme
    /// The theme as it is here, and whether that's all.
    let done: (ThemeSpec, Bool) -> Void

    init(spec: ThemeSpec, image: UIImage, colours: (dark: Palette, bright: Palette)?, dress: @escaping (Theme) -> Theme,
         done: @escaping (ThemeSpec, Bool) -> Void) {
        _spec = State(initialValue: spec)
        self.image = image; self.colours = colours; self.dress = dress; self.done = done
    }

    private var look: Theme { dress(spec.theme() ?? theme) }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                BarButton("Cancel") { dismiss() }.accessibilityIdentifier("photoCancel")
                Spacer()
                BarButton("Change more") { done(spec, false); dismiss() }.accessibilityIdentifier("photoMore")
            }
            .overlay { Text("Your photo").font(.headline).foregroundStyle(theme.text) }
            .padding(.horizontal, 12).frame(height: 44)
            stage
            HStack {
                Text("Drag or pinch the photo").font(.caption).foregroundStyle(theme.dim)
                Spacer(minLength: 8)
                Button(spec.noCover == true ? "Show the cover" : "Hide the cover") {
                    let hide = spec.noCover != true
                    ownCover = hide
                    withAnimation(.easeInOut(duration: 0.2)) { spec.noCover = hide; spec.smallCover = !hide }
                }
                .font(.caption.weight(.semibold)).foregroundStyle(theme.text).frame(minHeight: 32)
                .accessibilityIdentifier("photoHidesCover")
            }
            .padding(.horizontal, 20)
            moods
            HStack(spacing: 10) {
                Text("Clear").font(.caption).foregroundStyle(theme.dim)
                Slider(value: Binding(get: { spec.pictureFade ?? OwnPicture.usualFade }, set: { spec.pictureFade = $0 }), in: OwnPicture.fades)
                    .tint(look.switchOn)
                    .accessibilityLabel(look.scheme == .dark ? "Darker" : "Paler").accessibilityIdentifier("photoDarker")
                Text(look.scheme == .dark ? "Darker" : "Paler").font(.caption).foregroundStyle(theme.dim)
            }
            .padding(.horizontal, 20)
            Button { done(spec, true); dismiss() } label: {
                Text("Use this").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    .background(look.switchOn, in: Capsule())
                    .foregroundStyle(look.switchOn.ink(preferring: .white))
            }
            .accessibilityIdentifier("photoUse")
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.background.ignoresSafeArea())
        .preferredColorScheme(theme.scheme)
    }

    private var stage: some View {
        GeometryReader { geo in
            let room = PhoneShape.size
            let scale = min(geo.size.width / room.width, geo.size.height / room.height)
            PhonePreview(look: look)
                .frame(width: room.width * scale, height: room.height * scale)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(theme.dim.opacity(0.3), lineWidth: 1))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2)
                    .onChanged { g in
                        let start = from ?? look.pictureSpot
                        from = start
                        // The picture is drawn smaller than the phone: the photo stays under the finger.
                        put(start.moved(by: CGSize(width: g.translation.width / scale, height: g.translation.height / scale), picture: image.size, room: room), zoom: look.pictureSpot.zoom)
                    }
                    .onEnded { _ in from = nil })
                .simultaneousGesture(MagnifyGesture()
                    .onChanged { g in
                        let start = pinchedFrom ?? look.pictureSpot.zoom
                        pinchedFrom = start
                        put(look.pictureSpot, zoom: start * g.magnification)
                    }
                    .onEnded { _ in pinchedFrom = nil })
                .accessibilityElement()
                .accessibilityLabel("Now Playing with your photo").accessibilityHint("Drag to move the photo")
                .accessibilityIdentifier("photoStage")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .layoutPriority(1)
    }

    private func put(_ spot: PictureSpot, zoom: Double) {
        let kept = PictureSpot(x: spot.x, y: spot.y, zoom: zoom)
        spec.pictureX = kept.x; spec.pictureY = kept.y; spec.pictureZoom = kept.zoom
    }

    private var moods: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) { ForEach(PhotoMood.all) { chip($0).id($0.id) } }.padding(.horizontal, 16)
            }
            // The one picked, and the next, stay in sight.
            .onChange(of: coming) { _, new in if let new { withAnimation { reader.scrollTo(new, anchor: .center) } } }
        }
        .frame(height: 102)
    }

    private func painted(_ mood: PhotoMood) -> ThemeSpec {
        var own = spec
        mood.paint(&own, photo: colours?.dark, day: colours?.bright)
        if let ownCover { own.noCover = ownCover; own.smallCover = !ownCover }
        return own
    }

    private func chip(_ mood: PhotoMood) -> some View {
        let own = painted(mood)
        var same = own
        // Darker by the slider is still the same mood.
        same.pictureFade = spec.pictureFade
        let chosen = coming.map { $0 == mood.id } ?? (same == spec)
        return Button {
            let after = own.theme()
            coming = mood.id
            Task {
                // Printed first, off the main thread, so the picture changes at once.
                _ = await Task.detached(priority: .userInitiated) { after?.ownPicture }.value
                guard coming == mood.id else { return }
                coming = nil
                spec = painted(mood)
            }
        } label: {
            VStack(spacing: 5) {
                MoodPicture(look: own.theme() ?? look).frame(width: 60, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(chosen ? theme.text : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1))
                Text(mood.name).font(.caption2.weight(.semibold)).lineLimit(1).foregroundStyle(theme.text)
            }
        }
        .accessibilityLabel(mood.name).accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("photoMood-\(mood.id)")
    }
}
