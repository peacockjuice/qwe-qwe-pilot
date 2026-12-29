import SwiftUI

/// Racing green, ivory and brass. Brass means Uncensored and coral means
/// trouble: neither is used as decoration in the panel.
enum Paint {
    static func hex(_ h: UInt32) -> Color {
        Color(.sRGB,red:Double(h>>16&255)/255,green:Double(h>>8&255)/255,blue:Double(h&255)/255)
    }
    static let racing = hex(0x0F3B2C), deep = hex(0x0A2A1F)
    static let ivory = hex(0xF1EFE7), brass = hex(0xC9A766), coral = hex(0xF4A88E)
}

/// Colors below the header, which stays green in both appearances.
struct Theme {
    let body, text, quiet, hair, track, pick, off, trouble: Color
    static let light = Theme(body:Paint.hex(0xFAFBFA),text:Paint.hex(0x17211C),quiet:Paint.hex(0x5F6B65),
        hair:.black.opacity(0.09),track:Paint.hex(0xE9ECEA),pick:Paint.hex(0x14503B),off:Paint.hex(0xC3C8C5),trouble:Paint.hex(0xA83E1E))
    static let dark = Theme(body:Paint.hex(0x141816),text:Paint.hex(0xE9ECEA),quiet:Paint.hex(0x97A19C),
        hair:.white.opacity(0.09),track:Paint.hex(0x222825),pick:Paint.hex(0x1F6349),off:Paint.hex(0x434B47),trouble:Paint.coral)
    static func of(_ scheme: ColorScheme) -> Theme { scheme == .dark ? dark : light }
}

struct Hairline: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View { Rectangle().fill(Theme.of(scheme).hair).frame(height:1) }
}

/// A label on the left, its control on the right.
struct Row<Control: View>: View {
    let title: String
    var note: String? = nil
    var height: CGFloat = 44
    @ViewBuilder let control: Control
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:1) {
                Text(title).font(.system(size:13.5)).foregroundStyle(Theme.of(scheme).text)
                if let note { Text(note).font(.system(size:11.5)).foregroundStyle(Theme.of(scheme).quiet) }
            }.lineLimit(1)
            Spacer(minLength:0)
            control
        }.frame(height:height)
    }
}

struct Segments: View {
    struct Item { let title, hint: String; let selected: Bool; let action: () -> Void }
    let items: [Item]
    var body: some View {
        HStack(spacing:0) { ForEach(items.indices,id:\.self) { Segment(item:items[$0]) } }
            .padding(2).background(Theme.of(scheme).track,in:RoundedRectangle(cornerRadius:8,style:.continuous))
    }
    @Environment(\.colorScheme) private var scheme

    private struct Segment: View {
        let item: Item
        @State private var hover = false
        @Environment(\.colorScheme) private var scheme
        var body: some View {
            let t = Theme.of(scheme)
            Button(action:item.action) {
                Text(item.title).font(.system(size:13,weight:item.selected ? .semibold : .regular))
                    .foregroundStyle(item.selected ? .white : t.text.opacity(hover ? 1 : 0.78))
                    .frame(maxWidth:.infinity).frame(height:26)
                    .background(item.selected ? t.pick : .clear,in:RoundedRectangle(cornerRadius:6,style:.continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(item.hint).onHover { hover=$0 }
            .accessibilityAddTraits(item.selected ? .isSelected : [])
        }
    }
}

/// Drawn rather than taken from AppKit: an offscreen render of NSSwitch drops
/// its tint, and this control has to read as on or off in the preview images.
struct Switch: View {
    let title: String
    let isOn: Bool
    var enabled = true
    var tint: Color? = nil
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let t = Theme.of(scheme)
        Button(action:action) {
            Capsule().fill(isOn ? tint ?? t.pick : t.off).frame(width:38,height:22)
                .overlay(alignment:isOn ? .trailing : .leading) { Circle().fill(.white).padding(2) }
        }
        .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.45)
        .animation(.easeInOut(duration:0.15),value:isOn)
        .accessibilityLabel(title).accessibilityValue(isOn ? "On" : "Off")
    }
}

/// `main` is the one filled button of a view, `link` has no background.
struct PilotButton: ButtonStyle {
    enum Kind { case main, quiet, link }
    var kind = Kind.quiet
    func makeBody(configuration: Configuration) -> some View { Face(kind:kind,configuration:configuration) }

    private struct Face: View {
        let kind: Kind
        let configuration: Configuration
        @State private var hover = false
        @Environment(\.colorScheme) private var scheme
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let t = Theme.of(scheme), link = kind == .link, main = kind == .main
            configuration.label
                .font(.system(size:link ? 12 : 13,weight:main ? .semibold : .regular))
                .foregroundStyle(main ? .white : t.text.opacity(link && !hover ? 0.85 : 1))
                .underline(link && hover && enabled)
                .lineLimit(1).fixedSize()
                .padding(.horizontal,link ? 0 : main ? 18 : 14).frame(height:link ? 18 : 30)
                .background(link ? .clear : main ? t.pick : t.track,in:RoundedRectangle(cornerRadius:7,style:.continuous))
                .brightness(configuration.isPressed ? -0.06 : hover && enabled && !link ? (scheme == .dark ? 0.05 : -0.025) : 0)
                .opacity(enabled ? 1 : 0.4)
                .contentShape(Rectangle()).onHover { hover=$0 }
        }
    }
}
