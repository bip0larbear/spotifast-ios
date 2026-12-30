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
    @State private var ownGlow: Bool?
    /// The last few mixes, the newest first, and the mood they were made of.
    @State private var mixes: [PhotoMood] = []
    @State private var made = 0
    @State private var feel: PhotoMood?
    /// The moon or whatever else is under the finger, and where it was.
    @State private var carried: (which: Int, from: ThemeLayer)?
    let image: UIImage
    let colours: (dark: Palette, bright: Palette)?
    let dress: (Theme) -> Theme
    /// The simple maker's: its next step comes after.
    let goesOn: Bool
    /// The theme as it is here, and whether that's all.
    let done: (ThemeSpec, Bool) -> Void

    init(spec: ThemeSpec, image: UIImage, colours: (dark: Palette, bright: Palette)?, goesOn: Bool = false, dress: @escaping (Theme) -> Theme,
         done: @escaping (ThemeSpec, Bool) -> Void) {
        _spec = State(initialValue: spec)
        self.image = image; self.colours = colours; self.goesOn = goesOn; self.dress = dress; self.done = done
    }

    private var look: Theme { dress(spec.theme() ?? theme) }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                BarButton("Cancel") { dismiss() }.accessibilityIdentifier("photoCancel")
                Spacer()
                if goesOn { Color.clear.frame(width: 60, height: 1) } else {
                    BarButton("Change more") { done(spec, false); dismiss() }.accessibilityIdentifier("photoMore")
                }
            }
            .overlay {
                VStack(spacing: 1) {
                    Text("Your photo").font(.headline).foregroundStyle(theme.text)
                    Text("Drag or pinch anything").font(.caption2).foregroundStyle(theme.dim)
                }
            }
            .padding(.horizontal, 12).frame(height: 44)
            stage
            touches
            moods
            HStack(spacing: 10) {
                Text("Clear").font(.caption).foregroundStyle(theme.dim)
                Slider(value: Binding(get: { spec.pictureFade ?? OwnPicture.usualFade }, set: { spec.pictureFade = $0 }), in: OwnPicture.fades)
                    .tint(look.switchOn)
                    .accessibilityLabel(look.scheme == .dark ? "Darker" : "Paler").accessibilityIdentifier("photoDarker")
                Text(look.scheme == .dark ? "Darker" : "Paler").font(.caption).foregroundStyle(theme.dim)
            }
            .padding(.horizontal, 20)
            if let lamp = spec.layers?.firstIndex(where: { mine in PhotoExtra.glow.layers.contains { $0.like(mine) } }) {
                HStack(spacing: 10) {
                    Text("Lamp dim").font(.caption).foregroundStyle(theme.dim)
                    Slider(value: Binding(get: { let all = spec.layers ?? []; return all.indices.contains(lamp) ? all[lamp].strength : 0.9 }, set: { v in spec.layer(lamp) { $0.strength = v } }), in: ThemeLayer.strengths)
                        .tint(look.switchOn).accessibilityLabel("Lamp").accessibilityIdentifier("photoLamp")
                    Text("Bright").font(.caption).foregroundStyle(theme.dim)
                }
                .padding(.horizontal, 20)
            }
            Button { done(spec, true); dismiss() } label: {
                Text(goesOn ? "Next" : "Use this").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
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
                        if from == nil, carried == nil, let which = loose(at: CGPoint(x: g.startLocation.x / scale, y: g.startLocation.y / scale), in: room) {
                            carried = (which, spec.layers?[which] ?? ThemeLayer(shape: "moon"))
                        }
                        if let carried {
                            spec.layer(carried.which) {
                                $0.x = carried.from.x + Double(g.translation.width / scale / room.width)
                                $0.y = carried.from.y + Double(g.translation.height / scale / room.height)
                            }
                            return
                        }
                        let start = from ?? look.pictureSpot
                        from = start
                        // The picture is drawn smaller than the phone: the photo stays under the finger.
                        put(start.moved(by: CGSize(width: g.translation.width / scale, height: g.translation.height / scale), picture: image.size, room: room), zoom: look.pictureSpot.zoom)
                    }
                    .onEnded { _ in from = nil; carried = nil })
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

    /// What a finger there takes with it: the moon, one of its stars, a lamp by
    /// its bright middle, or anything of your own. Not a mood's stripes and light.
    private func loose(at point: CGPoint, in room: CGSize) -> Int? {
        let all = spec.layers ?? []
        for i in all.indices.reversed() {
            let extra = PhotoExtra.allCases.first { $0.layers.contains { $0.like(all[i]) } }
            guard extra != nil || all[i].kind == .title || !PhotoMood.dressing.contains(where: { $0.like(all[i]) }) else { continue }
            var there = all[i]
            if there.kind == .glow { there.size = 0.24 } else { there.size = max(there.size, 0.14) }
            guard ThemeLayer.at(point, in: [there], screen: room) != nil else { continue }
            return i
        }
        return nil
    }

    private func put(_ spot: PictureSpot, zoom: Double) {
        let kept = PictureSpot(x: spot.x, y: spot.y, zoom: zoom)
        spec.pictureX = kept.x; spec.pictureY = kept.y; spec.pictureZoom = kept.zoom
    }

    private var moods: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) { ForEach(mixes + PhotoMood.all) { chip($0).id($0.id) } }.padding(.horizontal, 16)
            }
            // The one picked, and the next, stay in sight.
            .onChange(of: coming) { _, new in if let new { withAnimation { reader.scrollTo(new, anchor: .center) } } }
        }
        .frame(height: 102)
    }

    /// What you switched on or off yourself, whatever the mood.
    private func withOwn(_ new: ThemeSpec) -> ThemeSpec {
        var own = new
        if let ownCover { own.noCover = ownCover; own.smallCover = !ownCover }
        if let ownGlow, ownGlow != PhotoExtra.glow.isOn(own) { PhotoExtra.glow.put(ownGlow, &own) }
        return own
    }

    /// Small things, each one tap on or off, and a new mix of everything.
    private var touches: some View {
            HStack(spacing: 2) {
                touch("Surprise me", "dice.fill", on: false, id: "photoMix") {
                    made += 1
                    let mix = PhotoMood.mix(made, like: feel)
                    mixes = Array(([mix] + mixes).prefix(4))
                    put(mix, as: mix.id)
                }
                touch("Song cover", "photo", on: spec.noCover != true, id: "photoHidesCover") {
                    let hide = spec.noCover != true
                    ownCover = hide
                    withAnimation(.easeInOut(duration: 0.2)) { spec.noCover = hide; spec.smallCover = !hide }
                }
                ForEach(PhotoExtra.allCases) { extra in
                    let on = extra.isOn(spec)
                    touch(extra.name, extra.symbol, on: on, id: "photoExtra-\(extra.rawValue)") {
                        if extra == .glow { ownGlow = !on }
                        withAnimation(.easeInOut(duration: 0.2)) { extra.put(!on, &spec) }
                    }
                    .disabled(!on && !extra.fits(spec)).opacity(!on && !extra.fits(spec) ? 0.4 : 1)
                }
            }
            .padding(.horizontal, 10)
    }

    private func touch(_ name: String, _ symbol: String, on: Bool, id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(on ? theme.background : theme.text)
                    .frame(width: 44, height: 32).background(on ? theme.text : theme.tile, in: Capsule())
                Text(name).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(theme.text)
            }
            .frame(maxWidth: .infinity, minHeight: 50).contentShape(Rectangle())
        }
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    /// Printed first, off the main thread, so the picture changes at once.
    private func put(_ mood: PhotoMood, as id: String) {
        let after = painted(mood).theme()
        coming = id
        Task {
            _ = await Task.detached(priority: .userInitiated) {
                if after?.pictureForm == .cut, let id = after?.picture { _ = OwnPicture.who(id) }
                return after?.ownPicture
            }.value
            guard coming == id else { return }
            coming = nil
            withAnimation(.easeInOut(duration: 0.2)) { spec = painted(mood) }
        }
    }

    private func painted(_ mood: PhotoMood) -> ThemeSpec {
        var own = spec
        mood.paint(&own, photo: colours?.dark, day: colours?.bright)
        return withOwn(own)
    }

    private func chip(_ mood: PhotoMood) -> some View {
        let own = painted(mood)
        var same = own
        // Darker by the slider is still the same mood.
        same.pictureFade = spec.pictureFade
        // And so it is with a moon on it.
        same.layers = spec.layers
        // What you see is what's picked: a new one is lit once it's there.
        let chosen = same == spec
        return Button {
            // As it is has no feeling to keep.
            if !mixes.contains(where: { $0.id == mood.id }) { feel = mood.id == "plain" ? nil : mood }
            put(mood, as: mood.id)
        } label: {
            VStack(spacing: 5) {
                MoodPicture(look: own.theme() ?? look).frame(width: 60, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(chosen ? theme.text : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1))
                    .overlay { if coming == mood.id { ProgressView().tint(.white).padding(8).background(.black.opacity(0.55), in: Circle()) } }
                Text(mood.name).font(.caption2.weight(.semibold)).lineLimit(1).foregroundStyle(theme.text)
            }
        }
        .accessibilityLabel(mood.name).accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("photoMood-\(mood.id)")
    }
}
