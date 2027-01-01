import SwiftUI

/// How your photo lies on Now Playing: over all of it, or as a thing on the page.
enum PhotoForm: String, CaseIterable, Identifiable {
    case full, taped, cut, half, circle
    var id: String { rawValue }
    var name: String { switch self { case .full: "Whole screen"; case .taped: "Taped print"; case .cut: "Cut out"; case .half: "Top half"; case .circle: "Circle" } }

    /// Where it shows: under the top row, over the song's name.
    func window(in screen: CGSize) -> CGRect {
        let middle = CGPoint(x: screen.width / 2, y: self == .taped || self == .circle ? screen.height * 0.262 : screen.height * 0.275)
        func box(_ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: middle.x - w / 2, y: middle.y - h / 2, width: w, height: h) }
        switch self {
        case .full, .cut: return CGRect(origin: .zero, size: screen)
        case .half: return CGRect(x: 0, y: 0, width: screen.width, height: screen.height * 0.43)
        case .taped: return box(min(screen.width * 0.62, screen.height * 0.36), min(screen.width * 0.6, screen.height * 0.258))
        case .circle: let d = min(screen.width * 0.72, screen.height * 0.262); return box(d, d)
        }
    }

    /// The whole picture's place on the screen, so that what's in the upper middle of a full screen is in the middle of a print.
    func frame(of picture: CGSize, spot: PictureSpot, in screen: CGSize, like phone: CGSize? = nil) -> CGRect {
        let whole = spot.frame(of: picture, in: screen, like: phone)
        guard self == .taped || self == .circle, whole.width > 0, whole.height > 0 else { return whole }
        let box = window(in: screen)
        let scale = max(box.width / picture.width, box.height / picture.height, whole.width / picture.width * 0.74)
        let size = CGSize(width: picture.width * scale, height: picture.height * scale)
        let x = box.midX - (screen.width * 0.5 - whole.minX) / whole.width * size.width
        let y = box.midY - (screen.height * 0.26 - whole.minY) / whole.height * size.height
        return CGRect(x: min(box.minX, max(box.maxX - size.width, x)), y: min(box.minY, max(box.maxY - size.height, y)), width: size.width, height: size.height)
    }
}

/// One more photo of a theme, and where it lies.
struct DayPhoto: Codable, Equatable {
    var id: String
    var x, y, zoom: Double?
}

extension ThemeSpec {
    /// One for every day of the week.
    static let mostPhotos = 7

    private var mainPhoto: DayPhoto? {
        get { picture.map { DayPhoto(id: $0, x: pictureX, y: pictureY, zoom: pictureZoom) } }
        set { picture = newValue?.id; pictureX = newValue?.x; pictureY = newValue?.y; pictureZoom = newValue?.zoom }
    }

    /// The theme with the photo whose turn it is.
    func today(_ now: Date = Date()) -> ThemeSpec {
        guard let main = mainPhoto, let others = otherPhotos, !others.isEmpty else { return self }
        let all = [main] + others, day = Calendar.current.ordinality(of: .day, in: .era, for: now) ?? 0
        var spec = self
        spec.mainPhoto = all[day % all.count]
        return spec
    }

    /// Another of its photos first: the first is the one that's shown and moved while editing.
    mutating func lead(with at: Int) {
        guard let main = mainPhoto, var others = otherPhotos, others.indices.contains(at) else { return }
        mainPhoto = others[at]
        others[at] = main
        otherPhotos = others
    }

    /// Without the first one; the next takes its place, if there is one.
    mutating func dropPhoto() {
        var others = otherPhotos ?? []
        if others.isEmpty { mainPhoto = nil; pictureFade = nil; pictureLook = nil; pictureForm = nil } else { mainPhoto = others.removeFirst() }
        otherPhotos = others.isEmpty ? nil : others
    }
}

/// Your photo behind the player, in its form.
struct PhotoBehind: View {
    let look: Theme
    let image: UIImage
    let base: Color
    /// The phone's screen, where this isn't all of it.
    var phone: CGSize?
    @State private var who: UIImage?
    @State private var asked = false

    /// Nobody to cut out: a circle does as well.
    private var form: PhotoForm { look.pictureForm == .cut && asked && who == nil ? .circle : look.pictureForm }

    var body: some View {
        if look.pictureForm == .full {
            PictureFill(image: image, spot: look.pictureSpot, phone: phone).overlay(PictureVeil(look: look, base: base))
        } else {
            GeometryReader { geo in page(geo.size) }
                .background(base).clipped().accessibilityHidden(true)
                .task(id: "\(look.picture ?? "") \(look.pictureForm.rawValue)") {
                    guard look.pictureForm == .cut, let id = look.picture else { return }
                    who = OwnPicture.whoReady(id); asked = false
                    if who == nil {
                        who = await Task.detached(priority: .userInitiated) { OwnPicture.who(id) }.value
                    }
                    asked = true
                }
        }
    }

    /// Darker still does something where nothing lies over the photo.
    private var shade: Color { base.opacity(max(0, look.pictureFade - OwnPicture.fades.lowerBound) * 0.4) }

    @ViewBuilder private func page(_ screen: CGSize) -> some View {
        let box = form.window(in: screen), place = form.frame(of: image.size, spot: look.pictureSpot, in: screen, like: phone)
        ZStack(alignment: .topLeading) {
            switch form {
            case .full: EmptyView()
            case .cut:
                let d = min(screen.width * 0.82, screen.height * 0.36)
                Circle().fill(look.switchOn).frame(width: d, height: d).position(x: screen.width / 2, y: screen.height * 0.27)
                if let who = who ?? look.picture.flatMap(OwnPicture.whoReady) {
                    Image(uiImage: who).resizable().grayscale([.mono, .twoColours].contains(look.pictureLook) ? 1 : 0)
                        .frame(width: place.width, height: place.height).position(x: place.midX, y: place.midY)
                }
                LinearGradient(stops: [.init(color: base.opacity(0), location: 0.34), .init(color: base, location: 0.46)], startPoint: .top, endPoint: .bottom)
            case .half: photo(place, in: box).clipShape(Rectangle()).position(x: box.midX, y: box.midY)
            case .circle: photo(place, in: box).clipShape(Circle()).position(x: box.midX, y: box.midY)
            case .taped:
                let edge = box.width * 0.045
                photo(place, in: box).clipShape(Rectangle()).padding(edge).background(Color(white: 0.97))
                    .shadow(color: .black.opacity(0.35), radius: edge * 0.7, y: edge * 0.4)
                    .overlay(alignment: .top) {
                        Rectangle().fill(Color(red: 0.95, green: 0.86, blue: 0.6).opacity(0.88)).frame(width: box.width * 0.36, height: box.width * 0.1)
                            .rotationEffect(.degrees(2)).offset(y: -box.width * 0.05)
                    }
                    .rotationEffect(.degrees(-3)).position(x: box.midX, y: box.midY)
            }
        }
        .frame(width: screen.width, height: screen.height)
    }

    private func photo(_ place: CGRect, in box: CGRect) -> some View {
        Color.clear.frame(width: box.width, height: box.height)
            .overlay(alignment: .topLeading) {
                Image(uiImage: image).resizable().frame(width: place.width, height: place.height).offset(x: place.minX - box.minX, y: place.minY - box.minY)
            }
            .overlay(shade)
    }
}

/// The same on a small tile, which is shorter than a phone: its upper part.
struct PhotoPeek: View {
    let look: Theme
    let image: UIImage
    let base: Color
    var body: some View {
        if look.pictureForm == .full {
            PicturePeek(image: image, spot: look.pictureSpot).overlay(PictureVeil(look: look, base: base, lit: 0.42))
        } else {
            Color.clear.overlay(alignment: .top) {
                GeometryReader { geo in
                    let phone = PhoneShape.size
                    PhotoBehind(look: look, image: image, base: base).frame(width: geo.size.width, height: max(geo.size.height, geo.size.width * phone.height / phone.width))
                }
            }
            .background(base).clipped().accessibilityHidden(true)
        }
    }
}
