import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Pictures of the real window in `build`, to look at after a change, and the
/// animations of the README.
@MainActor enum Showcase {
    private static let menu: [Screens.Button] = [.up,.left,.enter]
    private static let scenes: [(name: String, situation: String, keys: [Screens.Button])] = [
        ("ready","ready",[]), ("uncensored","uncensored",[]), ("reading","reading",[]), ("generating","generating",[]),
        ("low","low",[]), ("offline","offline",[]), ("checking","checking",[]), ("error","unreadable",[]),
        ("edited","edit",[]), ("damaged","damaged",[]), ("list","ready",[.down,.down,.down,.enter]),
        ("profile","ready",[.down,.down,.enter]), ("advanced","ready",[.up,.up,.enter]), ("menu","ready",menu),
        ("stop","ready",[.up,.right,.enter]), ("done","edit",[.main]),
    ]
    static func run() {
        var count = 0
        func shoot(_ name: String, _ situation: String, _ keys: [Screens.Button], dark: Bool, scale: Double = 2, stuck: Bool = false) {
            let booth = Booth(.named(situation))
            booth.desk.stuck = stuck
            booth.rig.press(keys)
            if !stuck { booth.rig.wait() }
            booth.pilot.glass.beat()
            save(booth.picture(dark:dark,scale:scale).cgImage!,"build/\(dark ? "dark" : "light")-\(name).png")
            count += 1
        }
        for dark in [false,true] {
            for scene in scenes { shoot(scene.name,scene.situation,scene.keys,dark:dark) }
            shoot("loading","edit",[.main],dark:dark,stuck:true)
            shoot("ready-1x","ready",[],dark:dark,scale:1)
        }
        print("Wrote \(count) pictures to build")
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

    // MARK: README

    /// Three short films of the real app, in both themes. The clock belongs to
    /// the test, so two runs give the same files. Speed and memory are medians
    /// measured on an M4 Pro with 48 GB.
    static func readme() {
        film("switch",.named("ready"),whole:true) { booth, roll in
            roll(1.2)
            booth.key(.right)
            roll(1.8)
            booth.key(.up)
            roll(0.6)
            // The change waits until the loop of the app turns.
            booth.key(.enter)
            roll(3)
            (booth.desk.report.speed,booth.desk.report.memory) = (nil,Desk.gib(21.9))
            booth.rig.wait()
            booth.glass.beat()
            roll(1.6)
            // oMLX has no average before its first answer.
            booth.key(.enter)
            roll(0.8)
            booth.desk.report.speed = 77.8
            booth.report(booth.desk.report)
            roll(3)
        }
        film("work",Situation(name:"",report:{ read(&$0,2700) })) { booth, roll in
            roll(2.5)
            read(&booth.desk.report,6750)
            booth.report(booth.desk.report)
            roll(2.5)
            // 264 new tokens every 2.5 seconds are 105.7 a second.
            for count in stride(from:211,through:739,by:264) {
                (booth.desk.report.phase,booth.desk.report.processed,booth.desk.report.generated) = ("generating",9000,count)
                booth.report(booth.desk.report,at:Double(count)/105.7)
                roll(2.5)
            }
        }
        // Splash has no average before its first answer. The goose is the news here.
        film("weights",Situation(name:"",report:{ $0.speed = nil })) { booth, roll in
            roll(2.5)
            (booth.desk.report.version,booth.desk.report.runningVersion) = ("uncensored","uncensored")
            booth.report(booth.desk.report)
            roll(2.5)
        }
    }
    private static func read(_ s: inout Snapshot, _ processed: Int) {
        (s.phase,s.busy,s.prompt,s.processed,s.generated) = ("reading",true,9000,processed,0)
    }

    /// Three points for a dot: whole pixels on every display. `whole` shows the
    /// window on the page color of GitHub, otherwise it is the goose and the
    /// lines around it on plain paper.
    private static func film(_ name: String, _ situation: Situation, whole: Bool = false, _ play: (Booth,(TimeInterval) -> Void) -> Void) {
        let pause = 0.07, scale = 1.5, booth = Booth(situation,calm:false)
        let size = whole ? Panel.size : NSSize(width:456,height:232)
        var frames = [(light: [UInt32],dark: [UInt32],time: Double)](), last = [Double]()
        func shoot(dark: Bool) -> [UInt32] {
            let window = booth.picture(dark:dark,scale:scale), theme = dark ? Theme.night : .day
            let g = CGContext(data:nil,width:Int(size.width*scale),height:Int(size.height*scale),bitsPerComponent:8,bytesPerRow:Int(size.width*scale)*4,
                              space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
            g.scaleBy(x:scale,y:scale)
            g.setFillColor(whole ? paint(dark ? 0x0D1117 : 0xFFFFFF) : theme.paper[0])
            g.fill(CGRect(origin:.zero,size:size))
            if whole { g.draw(window.cgImage!,in:CGRect(origin:.zero,size:size)) }
            else {
                // The first 54 rows, down to the caption, and two dots of margin.
                g.clip(to:CGRect(x:8,y:8,width:440,height:216))
                g.draw(Booth.picture(of:booth.glass,scale).cgImage!,in:CGRect(x:8,y:224-616,width:440,height:616))
            }
            let p = g.data!.assumingMemoryBound(to:UInt8.self)
            return (0..<g.width*g.height).map { UInt32(p[$0*4])<<16|UInt32(p[$0*4+1])<<8|UInt32(p[$0*4+2]) }
        }
        // Until the scales have arrived and the first wink is over.
        booth.play(4)
        play(booth) { seconds in
            for _ in 0..<Int((seconds/pause).rounded()) {
                if booth.glass.level == last { frames[frames.count-1].time += pause }
                else { frames.append((shoot(dark:false),shoot(dark:true),pause)) }
                last = booth.glass.level
                // A little more, so that a fade ends between two frames.
                booth.play(pause+0.0001)
            }
        }
        save(frames.map { ($0.light,$0.time) },Int(size.width*scale),"docs/images/\(name).gif")
        save(frames.map { ($0.dark,$0.time) },Int(size.width*scale),"docs/images/\(name)-dark.gif")
    }

    /// A color that is two levels from another is the same one. This removes the
    /// dithering of CoreGraphics, and the rest fits in the 255 colors of a GIF.
    private static func save(_ frames: [(pixels: [UInt32],time: Double)], _ width: Int, _ path: String) {
        func far(_ a: UInt32, _ b: UInt32) -> Int { [16,8,0].map { abs(Int(a>>$0&255)-Int(b>>$0&255)) }.max()! }
        var count = [UInt32:Int](), colors = [UInt32](), index = [UInt32:UInt8]()
        for frame in frames { for pixel in frame.pixels { count[pixel,default:0] += 1 } }
        let common = count.sorted { ($0.value,$0.key) > ($1.value,$1.key) }.map(\.key)
        for color in common where colors.count < 255 && !colors.contains(where:{ far($0,color) <= 2 }) { colors.append(color) }
        for color in common { index[color] = UInt8(colors.indices.min { far(colors[$0],color) < far(colors[$1],color) }!) }
        let space = CGColorSpace(indexedBaseSpace:CGColorSpace(name:CGColorSpace.sRGB)!,last:colors.count-1,
                                 colorTable:colors.flatMap { [UInt8($0>>16),UInt8($0>>8&255),UInt8($0&255)] })!
        let url = URL(fileURLWithPath:path), key = kCGImagePropertyGIFDictionary
        let file = CGImageDestinationCreateWithURL(url as CFURL,UTType.gif.identifier as CFString,frames.count,nil)!
        CGImageDestinationSetProperties(file,[key:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
        for frame in frames {
            let image = CGImage(width:width,height:frame.pixels.count/width,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:width,space:space,
                                bitmapInfo:[],provider:CGDataProvider(data:Data(frame.pixels.map { index[$0]! }) as CFData)!,
                                decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
            CGImageDestinationAddImage(file,image,[key:[kCGImagePropertyGIFDelayTime:frame.time]] as CFDictionary)
        }
        precondition(CGImageDestinationFinalize(file))
        print("Wrote \(path), \(frames.count) frames, \(try! Data(contentsOf:url).count/1024) KB")
    }
}
