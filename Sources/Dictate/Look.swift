import SwiftUI

/// The app's look: black and soft, rounded letters, one blue for what is on or chosen.
enum Look {
    static let back = Color(white: 0.04)
    static let panel = Color(white: 0.08)
    static let card = Color(white: 0.125)
    static let field = Color.white.opacity(0.08)
    static let line = Color.white.opacity(0.06)
    static let soft = Color.white.opacity(0.6)
    static let faint = Color.white.opacity(0.42)
    /// The gradient's two ends, top left to bottom right, and the single colour used for thin things.
    /// DICTATE_COLORS="RRGGBB RRGGBB RRGGBB" tries others with --pictures.
    private static let colors: [Color] = {
        let asked = (ProcessInfo.processInfo.environment["DICTATE_COLORS"] ?? "").split(separator: " ").compactMap { UInt32($0, radix: 16) }
        return (asked.count == 3 ? asked : [0x5AD7FF, 0x3D6BFF, 0x4FA3FF]).map {
            Color(red: Double($0 >> 16 & 255) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255)
        }
    }()
    static let accent = colors[2]
    /// Only for something that needs the user.
    static let alert = Color(red: 1, green: 0.62, blue: 0.38)
    static let glow = LinearGradient(colors: [colors[0], colors[1]], startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct PillButton: ButtonStyle {
    var strong = true
    func makeBody(configuration c: Configuration) -> some View { Face(c: c, strong: strong) }

    private struct Face: View {
        let c: Configuration, strong: Bool
        @State private var over = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            c.label.font(.system(size: 14, weight: .semibold)).lineLimit(1).fixedSize()
                .foregroundStyle(strong ? Color.black : .white)
                .padding(.horizontal, 18).frame(height: 36)
                .background(Capsule().fill(Color.white.opacity(strong ? (over ? 1 : 0.93) : (over ? 0.16 : 0.1))))
                .scaleEffect(c.isPressed ? 0.96 : 1)
                .opacity(enabled ? 1 : 0.4)
                .animation(.easeOut(duration: 0.12), value: c.isPressed)
                .contentShape(Capsule())
                .onHover { over = $0 }
        }
    }
}

/// A small round button with only an icon.
struct IconButton: View {
    let icon: String, help: String
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 32, height: 32)
                .background(Circle().fill(Color.white.opacity(over ? 0.16 : 0.07)))
                .foregroundStyle(over ? Color.white : Look.soft)
                .contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.help(help).accessibilityLabel(help)
    }
}

struct BlueSwitch: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: {
            Capsule().fill(c.isOn ? AnyShapeStyle(Look.glow) : AnyShapeStyle(Color.white.opacity(0.16))).frame(width: 48, height: 28)
                .overlay(alignment: c.isOn ? .trailing : .leading) {
                    Circle().fill(.white).padding(3).shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                }
                .animation(.spring(duration: 0.25), value: c.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label } }
    }
}

/// Something to pick from a list: a soft pill with the current choice, opening our own list.
struct Choice<ID: Hashable>: View {
    let name: String
    let options: [(ID, String)]
    @Binding var chosen: ID
    /// Shown when the saved choice isn't there any more, such as an unplugged microphone.
    var missing = ""
    @State private var open = false
    @State private var over = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 8) {
                Text(options.first { $0.0 == chosen }?.1 ?? missing).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Look.soft)
            }
            .padding(.horizontal, 16).frame(height: 36).frame(maxWidth: 260)
            .background(Capsule().fill(Color.white.opacity(over || open ? 0.14 : 0.08)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).onHover { over = $0 }.fixedSize()
        .accessibilityLabel(name).accessibilityValue(options.first { $0.0 == chosen }?.1 ?? missing)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            ChoiceList(options: options, chosen: chosen) { chosen = $0; open = false }
        }
    }
}

struct ChoiceList<ID: Hashable>: View {
    let options: [(ID, String)]
    let chosen: ID
    let pick: (ID) -> Void
    @State private var over: ID?

    var body: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(options, id: \.0) { o in
                    Button { pick(o.0) } label: {
                        HStack {
                            Text(o.1).font(.system(size: 14, weight: o.0 == chosen ? .semibold : .regular))
                            Spacer(minLength: 16)
                            if o.0 == chosen { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Look.accent) }
                        }
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(over == o.0 ? 0.1 : 0)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).onHover { over = $0 ? o.0 : (over == o.0 ? nil : over) }
                }
            }
            .padding(8)
        }
        .frame(width: 260, height: min(CGFloat(options.count) * 38 + 14, 340))
        .foregroundStyle(.white).fontDesign(.rounded)
    }
}

/// Keyboard keys, side by side.
struct KeyCaps: View {
    let shortcut: Shortcut
    var big = false
    var body: some View {
        HStack(spacing: big ? 8 : 6) {
            ForEach(shortcut.caps, id: \.self) { c in
                HStack(spacing: big ? 7 : 5) {
                    if let s = c.symbol { Image(systemName: s).font(.system(size: big ? 15 : 11, weight: .semibold)) }
                    Text(c.text).lineLimit(1)
                }
                .font(.system(size: big ? 18 : 13, weight: .semibold))
                .padding(.horizontal, big ? 14 : 10).frame(height: big ? 40 : 30)
                .background(RoundedRectangle(cornerRadius: big ? 11 : 8).fill(Color.white.opacity(0.16)))
                .background(RoundedRectangle(cornerRadius: big ? 11 : 8).fill(.black.opacity(0.5)).offset(y: big ? 3 : 2))
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore).accessibilityLabel(shortcut.label)
    }
}

/// One of a few big things to choose between, side by side.
struct Tile<Inside: View>: View {
    let chosen: Bool
    let action: () -> Void
    @ViewBuilder let inside: Inside
    @State private var over = false
    var body: some View {
        Button(action: action) {
            inside.frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 16).fill(chosen ? Look.accent.opacity(0.14) : Color.white.opacity(over ? 0.09 : 0.05)))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(chosen ? Look.accent : .clear, lineWidth: 2))
                .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain).onHover { over = $0 }
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

extension View {
    func card() -> some View {
        background(RoundedRectangle(cornerRadius: 20).fill(Look.card)).clipShape(RoundedRectangle(cornerRadius: 20))
    }

    /// A page of the window: kept to a readable width, in the middle.
    func page() -> some View {
        frame(maxWidth: 720, alignment: .topLeading).padding(.horizontal, 36).padding(.vertical, 34)
            .frame(maxWidth: .infinity, alignment: .top)
    }
}
