import AppKit

func paint(_ rgb: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed:CGFloat(rgb>>16&255)/255,green:CGFloat(rgb>>8&255)/255,blue:CGFloat(rgb&255)/255,alpha:alpha)
}
func gradient(_ colors: [CGColor], _ stops: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:colors as CFArray,locations:stops)!
}

/// Two looks, chosen by macOS. The dark one swaps paper and ink and shades the
/// case. Neither has a backlight.
struct Theme {
    /// The paper is a little darker at the bottom.
    let paper: [CGColor], ink: CGColor
    /// The side of a lit dot in points. Then how much ink there is in an unlit
    /// dot and in the soft shadow of a lit one.
    let dot, unlit, shadow: CGFloat
    /// The rim around the display, the shade over the case and its bright edge.
    let bezel: [CGColor], shade: CGColor, shine, edge: CGFloat
    /// The shadow the rim throws on the inside, and the light on its lower side.
    let depth, lip: CGFloat

    static let silver = [paint(0xE4E6E6),paint(0xCFD2D3),paint(0xB9BDBF)]
    static let day = Theme(paper:[paint(0xD3D4CA),paint(0xC1C3B8)],ink:paint(0x1D1B33),dot:3.8,unlit:0.035,shadow:0.11,
        bezel:[paint(0x4B5257),paint(0x6F777C),paint(0x8B9397)],shade:paint(0,0),shine:0.53,edge:0.12,depth:0.6,lip:0.47)
    static let night = Theme(paper:[paint(0x1F1D36),paint(0x1A182F)],ink:paint(0xD3D4CA),dot:3.9,unlit:0.03,shadow:0,
        bezel:[paint(0x15191B),paint(0x1C2124),paint(0x23292C)],shade:paint(0x05080C,0.69),shine:0.13,edge:0.4,depth:1,lip:0)
    static func of(_ look: NSAppearance) -> Theme { look.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? night : day }
}
