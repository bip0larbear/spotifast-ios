import SwiftUI

/// What you do most to the part of the player you touched, a step at a time,
/// always in the same place: right under the picture. The trays below hold
/// the rest.
struct QuickTool: Identifiable {
    let id, name, symbol: String
    /// Steps that belong together stand behind one word; nil is a button with its own.
    var group: String?
    var on = false
    let act: (inout ThemeSpec) -> Void

    static func all(for tool: EditorTool, look: Theme, layer: Int?) -> [QuickTool] {
        switch tool {
        case .cover:
            let hide = QuickTool(id: "hide", name: look.noCover ? "Show" : "Hide", symbol: look.noCover ? "eye" : "eye.slash", on: look.noCover) { $0.noCover = !look.noCover }
            guard look.layout == .classic, !look.noCover else { return [hide] }
            let place = look.coverPlace ?? CoverPlace(scale: 1, x: 0.5, y: 0.5)
            return steps("Size", "minus", "Smaller", "plus", "Bigger") { way, spec in
                let to = min(max(place.scale + way * 0.1, CoverPlace.scales.lowerBound), CoverPlace.scales.upperBound)
                // Full width is the big cover again, as with the slider.
                if abs(to - 1) < 0.03 { spec.coverScale = nil } else { spec.coverScale = to; spec.coverX = place.x; spec.coverY = place.y }
                spec.smallCover = false
            } + tilts { spec, way in spec.coverTurn = tilted(spec.coverTurn, way) } + [hide]
        case .title:
            guard !look.display, !look.noTitle else { return [] }
            return steps("Size", "minus", "Smaller", "plus", "Bigger") { way, spec in
                let sizes = TitleSize.allCases, now = sizes.firstIndex(of: look.titleSize) ?? 0
                let to = sizes[min(max(now + Int(way), 0), sizes.count - 1)]
                spec.titleSize = to.rawValue
                if to != .regular, spec.titleTicker != true, spec.titleLaps != true { spec.titleWraps = true }
            } + tilts { spec, way in spec.titleTurn = tilted(spec.titleTurn, way) }
        case .seek:
            let hide = QuickTool(id: "hide", name: look.noSeek ? "Show" : "Hide", symbol: look.noSeek ? "eye" : "eye.slash", on: look.noSeek) { $0.noSeek = !look.noSeek }
            guard !look.tapsArt, !look.display, !look.noSeek else { return [hide] }
            return places { spec, by in spec.seekPlace = Theme.place(spec.seekPlace, moved: by) } + [hide]
        case .buttons:
            return steps("Size", "minus", "Smaller", "plus", "Bigger") { way, spec in
                spec.buttonSize = min(max((spec.buttonSize ?? Theme.usualButtons) + way * 0.15, 0), 1)
            } + (look.tapsArt ? [] : places { spec, by in spec.buttonsPlace = Theme.place(spec.buttonsPlace, moved: by) })
        case .layers:
            guard let layer, look.layers.indices.contains(layer) else { return [] }
            let sizes = ThemeLayer.sizes, frame = look.layers[layer].kind == .frame
            let size = steps("Size", "minus", "Smaller", "plus", "Bigger") { way, spec in
                spec.layer(layer) { $0.size = min(max($0.size * (way > 0 ? 1.15 : 1 / 1.15), sizes.lowerBound), sizes.upperBound) }
            }
            let turn = tilts { spec, way in
                spec.layer(layer) {
                    // Round and round, and straight again on the way.
                    let to = (($0.turn + way * 15) / 15).rounded() * 15
                    $0.turn = to > 180 ? to - 360 : to < -180 ? to + 360 : to
                }
            }
            let gone = QuickTool(id: "remove", name: "Remove", symbol: "trash") { spec in
                guard spec.layers?.indices.contains(layer) == true else { return }
                spec.layers?.remove(at: layer)
                if spec.layers?.isEmpty == true { spec.layers = nil }
            }
            return size + (frame ? [] : turn) + [gone]
        default: return []
        }
    }

    private static func steps(_ group: String, _ less: String, _ lessName: String, _ more: String, _ moreName: String,
                              _ act: @escaping (Double, inout ThemeSpec) -> Void) -> [QuickTool] {
        [QuickTool(id: "\(group)-less", name: lessName, symbol: less, group: group) { act(-1, &$0) },
         QuickTool(id: "\(group)-more", name: moreName, symbol: more, group: group) { act(1, &$0) }]
    }

    private static func tilts(_ act: @escaping (inout ThemeSpec, Double) -> Void) -> [QuickTool] {
        steps("Tilt", "arrow.counterclockwise", "Tilt left", "arrow.clockwise", "Tilt right") { way, spec in act(&spec, way) }
    }

    private static func places(_ act: @escaping (inout ThemeSpec, CGFloat) -> Void) -> [QuickTool] {
        steps("Move", "arrow.up", "Up", "arrow.down", "Down") { way, spec in act(&spec, CGFloat(way) * 0.04) }
    }

    /// 0 to 1, straight at 0.5; an eighth is a step, and straight is always one of them.
    private static func tilted(_ now: Double?, _ way: Double) -> Double? {
        let to = min(max((((now ?? 0.5) + way * 0.125) * 8).rounded() / 8, 0), 1)
        return to == 0.5 ? nil : to
    }
}

/// The row itself: words in front of a pair of steps, so nothing has to be guessed.
struct QuickRow: View {
    @Environment(\.theme) private var theme
    let tools: [QuickTool]
    /// Whether there's a step left to take.
    let works: (QuickTool) -> Bool
    let act: (QuickTool) -> Void

    private var groups: [(name: String?, tools: [QuickTool])] {
        tools.reduce(into: []) { all, tool in
            if let name = tool.group, all.last?.name == name { all[all.count - 1].tools.append(tool) } else { all.append((tool.group, [tool])) }
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                HStack(spacing: 5) {
                    if let name = group.name { Text(name).font(.caption.weight(.semibold)).foregroundStyle(theme.dim).fixedSize() }
                    HStack(spacing: 3) {
                        ForEach(group.tools) { tool in
                            Button { Haptics.tick(); act(tool) } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: tool.symbol).font(.system(size: 14, weight: .bold))
                                    if tool.group == nil { Text(tool.name).font(.caption.weight(.semibold)).fixedSize() }
                                }
                                .foregroundStyle(tool.on ? theme.background : theme.text)
                                .padding(.horizontal, tool.group == nil ? 10 : 0)
                                .frame(minWidth: 38).frame(height: 32)
                                .background(tool.on ? theme.text : theme.tile, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .opacity(works(tool) ? 1 : 0.35)
                                .frame(height: 44).contentShape(Rectangle())
                            }
                            .disabled(!works(tool))
                            .accessibilityLabel(tool.name)
                            .accessibilityAddTraits(tool.on ? .isSelected : [])
                            .accessibilityIdentifier("quick-\(tool.id)")
                        }
                    }
                }
            }
        }
    }
}
