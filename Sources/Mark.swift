import SwiftUI
import AppKit

/// The pilot is a goose. It keeps its beak shut on the original weights and
/// honks on the uncensored ones. Drawn in a 100-point square.
struct Goose: View {
    var honk = false
    /// Head and scarf only, cropped to them: for the header and the menu bar.
    var bust = false
    /// One color with real holes, as a menu bar template needs.
    var mono = false

    static let bustFrame = CGRect(x:4,y:9.5,width:98,height:74)

    var body: some View {
        Canvas { context, size in
            let frame = bust ? Self.bustFrame : CGRect(x:0,y:0,width:100,height:100)
            let k = min(size.width/frame.width,size.height/frame.height)
            context.scaleBy(x:k,y:k)
            context.translateBy(x:-frame.minX,y:-frame.minY)
            context.drawLayer { draw(&$0) }
        }.accessibilityHidden(true)
    }

    private func draw(_ g: inout GraphicsContext) {
        func pt(_ x: CGFloat,_ y: CGFloat) -> CGPoint { CGPoint(x:x,y:y) }
        func shape(_ make: (inout Path) -> Void) -> Path { var p = Path(); make(&p); p.closeSubpath(); return p }
        func ink(_ h: UInt32) -> GraphicsContext.Shading { .color(mono ? .black : Paint.hex(h)) }
        var hole = g
        hole.blendMode = mono ? .destinationOut : .normal
        let dark = GraphicsContext.Shading.color(Paint.deep)

        g.fill(shape { p in
            p.move(to:pt(42,68)); p.addCurve(to:pt(5,60),control1:pt(30,59),control2:pt(18,72)); p.addLine(to:pt(9,73))
            p.addCurve(to:pt(42,79),control1:pt(22,83),control2:pt(31,72))
        },with:ink(0xD9694A))

        let body = shape { p in
            p.move(to:pt(12,108)); p.addCurve(to:pt(39,73),control1:pt(20,91),control2:pt(39,89))
            p.addCurve(to:pt(33,34),control1:pt(39,60),control2:pt(33,47)); p.addCurve(to:pt(54,12),control1:pt(33,20),control2:pt(42,12))
            p.addCurve(to:pt(74,31),control1:pt(67,12),control2:pt(74,21)); p.addCurve(to:pt(61,52),control1:pt(74,43),control2:pt(63,43))
            p.addCurve(to:pt(61,75),control1:pt(59,59),control2:pt(59.5,68)); p.addCurve(to:pt(86,108),control1:pt(64,88),control2:pt(82,90))
        }
        var skin = g
        if bust { skin.clip(to:Path(CGRect(x:0,y:0,width:100,height:72))) }
        skin.fill(body,with:ink(0xF1EFE7))

        let upper = shape { p in
            p.move(to:pt(69,24)); p.addCurve(to:pt(95,35.5),control1:pt(80,23.5),control2:pt(93,29)); p.addCurve(to:pt(69,38),control1:pt(93,38),control2:pt(80,38))
        }
        let lower = shape { p in
            p.move(to:pt(63,36)); p.addLine(to:pt(74,37.6)); p.addCurve(to:pt(91,39),control1:pt(80,39),control2:pt(86,39.6))
            p.addCurve(to:pt(63,39.5),control1:pt(87,44),control2:pt(73,48))
        }
        func turned(_ p: Path,_ degrees: CGFloat) -> Path {
            honk ? p.applying(CGAffineTransform(translationX:70,y:37).rotated(by:degrees * .pi/180).translatedBy(x:-70,y:-37)) : p
        }
        if honk {
            if !mono {
                g.fill(shape { p in p.move(to:pt(67,34)); p.addLine(to:pt(84,31)); p.addLine(to:pt(80.5,43)); p.addLine(to:pt(67,41)) },with:ink(0x7A2E22))
                g.fill(shape { p in
                    p.move(to:pt(70,39)); p.addQuadCurve(to:pt(81.5,43),control:pt(78.5,35.5)); p.addQuadCurve(to:pt(70,40),control:pt(76,43))
                },with:ink(0xE9907A))
            }
            for (a,b) in [(pt(91,20),pt(96,15.5)),(pt(95.5,39),pt(100,39)),(pt(91,57),pt(95.5,61.5))] {
                g.stroke(Path { $0.move(to:a); $0.addLine(to:b) },with:ink(0xC9A766),style:StrokeStyle(lineWidth:mono ? 4 : 3,lineCap:.round))
            }
        }
        g.fill(turned(lower,24),with:ink(0xA98545))
        g.fill(turned(upper,-15),with:ink(0xC9A766))

        var strap = hole
        strap.clip(to:body)
        strap.stroke(Path { $0.move(to:pt(56,28)); $0.addQuadCurve(to:pt(32,31),control:pt(44,26)) },
                     with:mono ? dark : ink(0x5B4327),lineWidth:mono ? 3.5 : 6)
        let lens = Path(ellipseIn:CGRect(x:46.5,y:17,width:23.5,height:23.5))
        hole.fill(lens,with:dark)
        g.stroke(lens,with:ink(0xC9A766),lineWidth:4)
        if !mono {
            g.stroke(Path { $0.addArc(center:pt(58.2,28.8),radius:6.8,startAngle:.degrees(185),endAngle:.degrees(255),clockwise:false) },
                     with:.color(.white.opacity(0.75)),style:StrokeStyle(lineWidth:2.4,lineCap:.round))
        }

        let scarf = shape { p in
            p.move(to:pt(35,64)); p.addQuadCurve(to:pt(64,64),control:pt(49,72)); p.addQuadCurve(to:pt(65,76.5),control:pt(67.5,70))
            p.addQuadCurve(to:pt(36,78.5),control:pt(50,86)); p.addQuadCurve(to:pt(35,64),control:pt(32,71))
        }
        if mono { hole.stroke(scarf,with:dark,lineWidth:5) }
        g.fill(scarf,with:ink(0xE27A59))
    }

    /// A template image: macOS colors it to match the menu bar.
    @MainActor static func menuBar(honk: Bool) -> NSImage {
        let size = CGSize(width:23,height:23*bustFrame.height/bustFrame.width)
        let renderer = ImageRenderer(content:Goose(honk:honk,bust:true,mono:true).frame(width:size.width,height:size.height))
        renderer.scale = 3
        let image = renderer.cgImage.map { NSImage(cgImage:$0,size:size) } ?? NSImage()
        image.isTemplate = true
        return image
    }
}

/// The app icon.
struct PilotIcon: View {
    let size: CGFloat
    var honk = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius:size*0.225,style:.continuous)
        ZStack {
            LinearGradient(colors:[Paint.hex(0x1A5742),Paint.hex(0x0C3024)],startPoint:.top,endPoint:.bottom)
            Goose(honk:honk).frame(width:size*0.88,height:size*0.88).offset(x:-size*0.02,y:size*0.062)
        }
        .frame(width:size,height:size).clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.12),lineWidth:max(0.5,size*0.006)))
        .compositingGroup().accessibilityHidden(true)
    }
}
