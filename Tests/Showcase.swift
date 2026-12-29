import SwiftUI
import AppKit

/// Images for the README, composed from the real panel so they never drift
/// from the interface. Run `build/Render --readme` after a visible change.
@MainActor enum Showcase {
    private static let folder = "docs/images/"

    /// Speed and memory are the medians measured on an M4 Pro with 48 GB.
    static func controller(uncensored: Bool, engine choice: String? = nil) -> Controller {
        let c = Controller()
        let engine = choice ?? (uncensored ? "omlx" : "splash")
        let version = uncensored ? "uncensored" : "original"
        let profile = Profile.balance.applying(uncensored ? .quality : .balance)
        c.state = Snapshot(engine:engine, preferred:engine, profile:profile, previous:profile,
            phase:"ready", busy:false, drift:false, actual:profile.context,
            speed:engine == "splash" ? 105.7 : uncensored ? 78.7 : 77.8, memory:(engine == "splash" ? 25.2 : 21.9) * 1_073_741_824, pressure:"normal",
            version:version, runningVersion:version, previousVersion:version, available:["original","uncensored"])
        c.bb = Chats(available:true, levels:["a":"low","b":"high"], busy:false)
        (c.draft, c.chosen, c.version) = (profile, engine, version)
        return c
    }

    /// The real view in a real window, with its title bar.
    static func capture(_ content: some View, dark: Bool, titled: Bool = true, scale: Int = 2) -> CGImage {
        let look = NSAppearance(named:dark ? .darkAqua : .aqua)
        NSApp.appearance = look
        let view = NSHostingView(rootView:content.environment(\.colorScheme,dark ? .dark : .light))
        let window = NSWindow(contentRect:CGRect(origin:.zero,size:view.fittingSize),
                              styleMask:titled ? [.titled,.closable,.miniaturizable,.fullSizeContentView] : [.borderless],
                              backing:.buffered,defer:false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = look
        window.contentView = view
        window.setContentSize(view.fittingSize)
        view.layoutSubtreeIfNeeded()
        window.display()
        RunLoop.current.run(until:Date().addingTimeInterval(0.25))
        let shot = titled ? view.superview! : view
        // The same pixels on any display, or without one.
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(shot.bounds.width)*scale,pixelsHigh:Int(shot.bounds.height)*scale,
                                   bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                                   colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        rep.size = shot.bounds.size
        shot.cacheDisplay(in:shot.bounds,to:rep)
        return rep.cgImage!
    }

    /// Plain 8-bit sRGB: a wide-gamut display would otherwise give 16-bit
    /// files four times the size.
    static func save(_ image: CGImage, _ path: String) {
        let canvas = CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:0,
                               space:CGColorSpace(name:CGColorSpace.sRGB)!,
                               bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        canvas.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
        let data = NSBitmapImageRep(cgImage:canvas.makeImage()!).representation(using:.png,properties:[:])!
        try! data.write(to:URL(fileURLWithPath:path))
    }

    private static func write(_ view: some View, _ name: String, scale: CGFloat = 2) {
        let renderer = ImageRenderer(content:view)
        renderer.scale = scale
        save(renderer.cgImage!,folder+name+".png")
    }

    /// Where the settings begin: below the title bar and the green header.
    private static let settings: CGFloat = 193

    /// A piece of the panel, in panel points.
    private static func cut(_ panel: CGImage, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, radius: CGFloat) -> some View {
        Image(decorative:panel.cropping(to:CGRect(x:x*3,y:y*3,width:width*3,height:height*3))!,scale:3)
            .clipShape(RoundedRectangle(cornerRadius:radius,style:.continuous))
    }

    private static func window(_ panel: CGImage) -> some View {
        let shape = RoundedRectangle(cornerRadius:16,style:.continuous)
        return Image(decorative:panel,scale:3)
            .overlay(alignment:.topLeading) {
                // An offscreen window is never the active one, so its controls are gray.
                HStack(spacing:9) {
                    ForEach([0xFF5F57,0xFEBC2E,0x28C840] as [UInt32],id:\.self) { Circle().fill(Paint.hex($0)).frame(width:14,height:14) }
                }.padding(9)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.black.opacity(0.16),lineWidth:0.5))
            .compositingGroup()
            .shadow(color:Paint.deep.opacity(0.32),radius:30,y:20)
    }

    private static func tile(_ content: some View) -> some View {
        content.frame(width:520,height:230).background(Paint.racing)
            .clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
    }

    static func run() {
        try! FileManager.default.createDirectory(atPath:folder,withIntermediateDirectories:true)
        func panel(_ c: Controller, dark: Bool = false) -> CGImage { capture(Panel(c:c,preview:true),dark:dark,scale:3) }
        let day = panel(controller(uncensored:false)), night = panel(controller(uncensored:true),dark:true)
        let light = panel(controller(uncensored:false,engine:"omlx")), hot = panel(controller(uncensored:true))

        let hero = HStack(spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                PilotIcon(size:128).shadow(color:Paint.deep.opacity(0.3),radius:14,y:9)
                Text("qwe-qwe pilot").font(.system(size:66,weight:.semibold)).tracking(-1.8).padding(.top,32)
                Text("Your own Qwen4.\nYou have the controls.").font(.system(size:28))
                    .lineSpacing(5).opacity(0.72).padding(.top,10)
            }
            .foregroundStyle(Paint.racing).padding(.leading,72)
            Spacer(minLength:0)
        }
        .frame(width:1280,height:740)
        .background {
            ZStack {
                Paint.hex(0xE8E4D8)
                window(night).offset(x:372,y:-18)
                window(day).offset(x:142,y:18)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius:26,style:.continuous))
        write(hero,"hero",scale:1.5)

        write(tile(HStack(spacing:44) {
            ForEach([day,light],id:\.self) { panel in
                VStack(alignment:.leading,spacing:20) {
                    cut(panel,28,settings-74,120,34,radius:0).scaleEffect(1.5,anchor:.topLeading).frame(width:190,height:50,alignment:.topLeading)
                    cut(panel,242,settings+15,190,30,radius:8)
                }
            }
        }),"engines")
        write(tile(HStack(spacing:64) {
            ForEach([false,true],id:\.self) { honk in
                VStack(spacing:18) {
                    Goose(honk:honk,bust:true).frame(width:150,height:113)
                    HStack(spacing:12) {
                        cut(honk ? hot : day,394,settings+69,38,22,radius:11)
                        Text(honk ? "Uncensored" : "Original").font(.system(size:15,weight:.medium))
                            .foregroundStyle(honk ? Paint.brass : Paint.ivory)
                    }
                }
            }
        }),"versions")
        write(tile(cut(day,0,settings+108,460,134,radius:0).padding(.vertical,7).background(Theme.light.body)
            .clipShape(RoundedRectangle(cornerRadius:14,style:.continuous))),"profiles")
        print("Wrote",folder)
    }
}
