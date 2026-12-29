import AppKit

/// Pictures of the real window in `build`, to look at after a change.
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
        func shoot(_ name: String, _ situation: String, _ keys: [Screens.Button], dark: Bool, scale: Int = 2, stuck: Bool = false) {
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
}
