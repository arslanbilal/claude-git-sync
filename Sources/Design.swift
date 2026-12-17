import AppKit
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    static func pair(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light) }
    }
}

extension Color {
    init(_ light: UInt32, _ dark: UInt32) {
        self.init(nsColor: .pair(light, dark))
    }
}

enum Palette {
    static let page = Color(0xEFEFF1, 0x1C1C1E)
    static let bar = Color(0xF4F4F5, 0x2B2B2E)
    static let panel = Color(0xFAFAFB, 0x2A2A2D)
    static let card = Color(0xFFFFFF, 0x252528)
    static let key = Color(0xFFFFFF, 0x3D3D42)
    static let knob = Color(0xFFFFFF, 0x66666C)
    static let field = Color(0xFFFFFF, 0x1D1D20)
    static let ink = Color(0x1D1D1F, 0xF2F2F4)
    static let soft = Color(0x48484D, 0xD2D2D7)
    static let muted = Color(0x66666B, 0xA6A6AD)
    static let faint = Color(0xA9ADB5, 0x7A7A82)
    static let line = Color(0xECECEF, 0x363639)
    static let edge = Color(0xD9D9DD, 0x3E3E42)
    static let frame = Color(0xE0E0E4, 0x3C3C40)
    static let rule = Color(0xE5E5E8, 0x3A3A3E)
    static let control = Color(0xCDCDD2, 0x54545A)
    static let rim = Color(0xCBCBD1, 0x505056)
    static let fill = Color(0xF0F0F2, 0x333337)
    static let fillDeep = Color(0xE4E4E8, 0x3A3A3F)
    static let chosen = Color(0xDEDEE3, 0x4A4A50)
    static let track = Color(0xC7C7CC, 0x5A5A60)
    static let stripe = Color(0xF5F6F8, 0x2B2B2F)
    static let accent = Color(0x0A6CF0, 0x1F72EA)
    static let accentInk = Color(0x0A6CF0, 0x6CA8FF)
    static let accentSoft = Color(0xE5F0FE, 0x1C3556)
    static let green = Color(0x2DA44E, 0x2EA350)
    static let greenSoft = Color(0xDDF4E4, 0x1B3D27)
    static let greenInk = Color(0x1A7F37, 0x74DA90)
    static let amber = Color(0x8F5600, 0xF0BA66)
    static let amberSoft = Color(0xFFF0D6, 0x463418)
    static let yellow = Color(0xDB9200, 0xE3AB35)
    static let red = Color(0xC8322B, 0xFF8078)
    static let redFill = Color(0xC8322B, 0xCC3A33)
    static let redSoft = Color(0xFDE7E4, 0x4C2320)
    static let adding = Color(0xD9F2E3, 0x21502F)
    static let removing = Color(0xFFE9C2, 0x5E4316)
}

extension Font {
    static let barTitle = Font.system(size: 14, weight: .bold)
    static let headline = Font.system(size: 16, weight: .medium)
    static let strong = Font.system(size: 13, weight: .semibold)
    static let row = Font.system(size: 13)
    static let rowStrong = Font.system(size: 13, weight: .medium)
    static let note = Font.system(size: 12)
    static let small = Font.system(size: 11.5)
    static let smallStrong = Font.system(size: 11.5, weight: .medium)
    static let mono = Font.system(size: 11, design: .monospaced)
}

struct Hairline: View {
    var tint = Palette.line

    var body: some View {
        Rectangle().fill(tint).frame(height: 1)
    }
}

struct CardPlate: View {
    var radius: CGFloat = 10

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Palette.card)
            .strokeBorder(Palette.frame, lineWidth: 1)
    }
}

struct PanelPlate: View {
    var radius: CGFloat = 11
    var lift = 0.26

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Palette.panel)
            .strokeBorder(Palette.rim, lineWidth: 1)
            .shadow(color: .black.opacity(lift), radius: 22, x: 0, y: 12)
    }
}

struct Pointer: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

struct Block<Content: View, Extra: View>: View {
    var title = ""
    var note = ""
    var rowHeight: CGFloat = 42
    @ViewBuilder var extra: Extra
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !title.isEmpty {
                HStack(spacing: 8) {
                    Text(title).font(.strong)
                    Spacer(minLength: 8)
                    extra
                }
                .padding(.leading, 12)
                .padding(.trailing, 2)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(Array(rows.enumerated()), id: \.element.id) { position, row in
                        if position > 0 { Hairline() }
                        row.frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 14)
            .background { CardPlate() }
            if !note.isEmpty {
                Text(note).font(.note).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Block where Extra == EmptyView {
    init(title: String = "", note: String = "", rowHeight: CGFloat = 42, @ViewBuilder content: () -> Content) {
        self.init(title: title, note: note, rowHeight: rowHeight, extra: { EmptyView() }, content: content)
    }
}

struct Tag: View {
    let text: String
    var symbol: String?
    var tint = Palette.greenInk
    var fill = Palette.greenSoft

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 9, weight: .semibold))
            }
            Text(text).font(.note.weight(.medium))
        }
        .foregroundStyle(tint)
        .lineLimit(1)
        .padding(.horizontal, 9)
        .frame(height: 21)
        .background(fill, in: .capsule)
        .fixedSize()
    }
}

struct Meter: View {
    var value: Double?
    var height: CGFloat = 6
    var tint = Palette.accent

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.fillDeep)
                if let value {
                    Capsule().fill(tint)
                        .frame(width: value > 0 ? max(height, proxy.size.width * min(1, value)) : 0)
                        .animation(.smooth, value: value)
                } else {
                    TimelineView(.animation) { moment in
                        let turn = moment.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.3) / 1.3
                        Capsule().fill(tint)
                            .frame(width: proxy.size.width * 0.3)
                            .offset(x: proxy.size.width * (1.3 * turn - 0.3))
                    }
                }
            }
        }
        .frame(height: height)
        .clipShape(.capsule)
    }
}

struct PushButtonStyle: ButtonStyle {
    enum Kind {
        case plain
        case primary
        case danger
    }

    var kind = Kind.plain
    var height: CGFloat = 26
    var square = false

    func makeBody(configuration: Configuration) -> some View {
        PushBody(configuration: configuration, kind: kind, height: height, square: square)
    }
}

private struct PushBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: PushButtonStyle.Kind
    let height: CGFloat
    let square: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    private var shade: Double {
        !isEnabled ? 0 : configuration.isPressed ? 0.12 : hovering ? 0.05 : 0
    }

    private var base: Color {
        switch kind {
        case .plain: return Palette.key
        case .primary: return Palette.accent
        case .danger: return Palette.redFill
        }
    }

    var body: some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.system(size: height < 24 ? 12 : 13, weight: .medium))
            .foregroundStyle(kind == .plain ? Palette.ink : Color.white)
            .lineLimit(1)
            .padding(.horizontal, square ? 0 : height < 24 ? 10 : 12)
            .frame(width: square ? height + 2 : nil, height: height)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(base)
                    .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(shade)) }
                    .overlay {
                        if kind == .plain { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.control, lineWidth: 1) }
                    }
                    .shadow(color: .black.opacity(0.06), radius: 0.5, x: 0, y: 1)
            }
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(.rect)
            .onHover { hovering = $0 }
            .fixedSize()
    }
}

extension ButtonStyle where Self == PushButtonStyle {
    static func push(_ kind: PushButtonStyle.Kind = .plain, height: CGFloat = 26, square: Bool = false) -> PushButtonStyle {
        PushButtonStyle(kind: kind, height: height, square: square)
    }
}

struct QuietButtonStyle: ButtonStyle {
    var tint = Palette.muted

    func makeBody(configuration: Configuration) -> some View {
        QuietBody(configuration: configuration, tint: tint)
    }
}

private struct QuietBody: View {
    let configuration: ButtonStyleConfiguration
    let tint: Color
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(.note)
            .foregroundStyle(hovering && isEnabled ? Palette.accentInk : tint)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
            .lineLimit(1)
            .contentShape(.rect)
            .onHover { hovering = $0 }
    }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { QuietButtonStyle() }
    static func quiet(_ tint: Color) -> QuietButtonStyle { QuietButtonStyle(tint: tint) }
}

struct CheckBox: View {
    let isOn: Bool
    var size: CGFloat = 16
    var inverted = false

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(isOn ? (inverted ? Color.white : Palette.accent) : inverted ? Color.clear : Palette.field)
            .overlay {
                if !isOn {
                    RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(inverted ? Color.white : Palette.faint, lineWidth: 1.5)
                }
            }
            .overlay {
                if isOn {
                    Image(systemName: "checkmark").font(.system(size: size * 0.58, weight: .heavy)).foregroundStyle(inverted ? Color(0x0A6CF0, 0x0A6CF0) : Color.white)
                }
            }
            .frame(width: size, height: size)
    }
}

struct CheckStyle: ToggleStyle {
    var size: CGFloat = 15
    var inverted = false
    var area: CGSize?

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            if let area {
                CheckBox(isOn: configuration.isOn, size: size, inverted: inverted)
                    .frame(width: area.width, height: area.height)
                    .contentShape(.rect)
            } else {
                HStack(spacing: 7) {
                    CheckBox(isOn: configuration.isOn, size: size, inverted: inverted)
                    configuration.label
                }
                .contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.checkbox)
        }
    }
}

struct SwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        SwitchBody(configuration: configuration)
    }
}

private struct SwitchBody: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Capsule().fill(configuration.isOn ? Palette.accent : Palette.track)
                .frame(width: 38, height: 22)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(Color.white)
                        .shadow(color: .black.opacity(0.22), radius: 1, x: 0, y: 0.5)
                        .padding(2)
                }
                .animation(.snappy(duration: 0.16), value: configuration.isOn)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

struct FieldPlate: ViewModifier {
    var height: CGFloat = 28

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.row)
            .padding(.horizontal, 10)
            .frame(height: height)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.field).strokeBorder(Palette.control, lineWidth: 1)
            }
    }
}

struct Segments<Value: Hashable>: View {
    struct Item: Identifiable {
        var value: Value
        var title: String
        var symbol: String?
        var help = ""

        var id: Value { value }
    }

    var items: [Item]
    var selection: Value
    var height: CGFloat = 27
    var inset: CGFloat = 15
    var iconsOnly = false
    var choose: (Value) -> Void

    private func label(_ item: Item, _ on: Bool) -> some View {
        let size: CGFloat = height > 24 ? 13 : 12
        return HStack(spacing: 7) {
            if let symbol = item.symbol {
                Image(systemName: symbol).font(.system(size: size - 0.5, weight: .medium))
            }
            if !iconsOnly || item.symbol == nil || on {
                Text(item.title).font(.system(size: size, weight: .semibold)).hidden()
                    .overlay { Text(item.title).font(.system(size: size, weight: on ? .semibold : .medium)).fixedSize() }
            }
        }
        .lineLimit(1)
        .foregroundStyle(on ? Palette.ink : Palette.soft)
        .padding(.horizontal, inset)
        .frame(height: height)
        .background {
            if on {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.knob)
                    .shadow(color: .black.opacity(0.18), radius: 1, x: 0, y: 1)
            }
        }
        .contentShape(.rect)
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                let on = item.value == selection
                Button {
                    choose(item.value)
                } label: {
                    label(item, on)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(on ? .isSelected : [])
                .help(item.help)
            }
        }
        .padding(2)
        .background(Palette.fillDeep, in: .rect(cornerRadius: 8, style: .continuous))
        .fixedSize()
    }
}

struct PopUpField: View {
    let text: String
    var isOpen = false
    var isSet = false

    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(isSet ? .rowStrong : .row).foregroundStyle(isSet ? Palette.accentInk : Palette.ink).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.soft)
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: 24)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isOpen ? Palette.fill : Palette.key)
                .strokeBorder(Palette.control, lineWidth: 1)
                .shadow(color: .black.opacity(0.05), radius: 0.5, x: 0, y: 1)
        }
        .contentShape(.rect)
    }
}

struct MenuRow: View {
    let title: String
    var symbol: String?
    var detail = ""
    var tint = Palette.ink
    var checked: Bool?
    var enabled = true
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let lit = hovering && enabled
        Button(action: action) {
            HStack(spacing: 8) {
                if let checked {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).opacity(checked ? 1 : 0).frame(width: 12)
                }
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 16)
                }
                Text(title).font(.row).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if !detail.isEmpty {
                    Text(detail).font(.note).monospacedDigit().foregroundStyle(lit ? Color.white.opacity(0.85) : Palette.muted)
                }
            }
            .foregroundStyle(lit ? Color.white : enabled ? tint : Palette.faint)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(lit ? Palette.accent : Color.clear, in: .rect(cornerRadius: 5, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityAddTraits(checked == true ? .isSelected : [])
        .onHover { hovering = $0 }
    }
}

extension View {
    func backed(_ color: Color) -> some View {
        background { color }
    }
}

struct Hovering<Content: View>: View {
    @State private var inside = false
    @ViewBuilder var content: (Bool) -> Content

    var body: some View {
        content(inside).onHover { inside = $0 }
    }
}
