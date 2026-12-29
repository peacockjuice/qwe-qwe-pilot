import AppKit

/// The goose outside the window, from the same dots as inside it.
enum Mark {
    private static func picture(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> CGImage {
        let g = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,
                          bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        // Rows go down, as on the screen.
        g.translateBy(x:0,y:CGFloat(height))
        g.scaleBy(x:1,y:-1)
        draw(g)
        return g.makeImage()!
    }
    private static func dots(_ pose: Lcd.Pose, honk: Bool = false) -> [(x: CGFloat, y: CGFloat)] {
        var lcd = Lcd()
        lcd.goose(pose,honk:honk)
        return lcd.dots.enumerated().filter(\.element).map { (CGFloat($0.offset%Lcd.width),CGFloat($0.offset/Lcd.width)) }
    }

    /// The app icon: the silver case around a light screen. Its dots are thick
    /// enough for the Dock.
    static func icon(_ side: Int) -> CGImage {
        picture(side,side) { g in
            // The case takes 80% of the icon, and its shadow the rest.
            let size = CGFloat(side), k = size*0.8/384
            g.translateBy(x:size*0.1,y:size*0.1)
            g.scaleBy(x:k,y:k)
            func square(_ inset: CGFloat, _ corner: CGFloat) -> CGPath {
                CGPath(roundedRect:CGRect(x:0,y:0,width:384,height:384).insetBy(dx:inset,dy:inset),cornerWidth:corner,cornerHeight:corner,transform:nil)
            }
            g.saveGState()
            g.setShadow(offset:CGSize(width:0,height:-size*0.025),blur:size*0.048,color:paint(0,0.28))
            g.setFillColor(Theme.silver[1])
            g.addPath(square(0,86)); g.fillPath()
            g.restoreGState()
            g.saveGState()
            g.addPath(square(0,86)); g.clip()
            g.drawLinearGradient(gradient([Theme.silver[0],Theme.silver[2]],[0,1]),start:.zero,end:CGPoint(x:0,y:384),options:[])
            g.restoreGState()
            g.setFillColor(paint(0x2B3136))
            g.addPath(square(30,62)); g.fillPath()
            g.addPath(square(40,53)); g.clip()
            g.setFillColor(paint(0xD0D1C7))
            g.fill(CGRect(x:0,y:0,width:384,height:384))
            g.setFillColor(paint(0x1D1B33))
            g.fill(dots(.appIcon).map { CGRect(x:47+$0.x*6.6,y:72+$0.y*6.6,width:6.2,height:6.2) })
        }
    }

    /// The menu bar: a dot is a Retina pixel. macOS colors the template to
    /// match the bar.
    static func menuBar(honk: Bool) -> NSImage {
        let art = picture(46,34) { g in g.fill(dots(.menuBar,honk:honk).map { CGRect(x:$0.x,y:$0.y,width:1,height:1) }) }
        let image = NSImage(cgImage:art,size:NSSize(width:23,height:17))
        image.isTemplate = true
        return image
    }
}
