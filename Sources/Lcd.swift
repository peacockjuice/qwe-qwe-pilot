import Foundation

/// A 1-bit screen of 110 by 154 dots: the buffer, three faces, the pictures
/// and the loading snake. It knows nothing about the server or the settings.
struct Lcd {
    static let width = 110, height = 154, middle = 55
    /// A line of text and where it went. Tests look here for what does not fit.
    struct Line { let text: String; let face: Face; let x, y, width: Int }

    /// Paper, ink, or bare: a dot that a picture leaves to what is behind it.
    private static let paper: UInt8 = 0, ink: UInt8 = 1, bare: UInt8 = 2
    private var cells = [UInt8](repeating:Lcd.paper,count:Lcd.width*Lcd.height)
    private(set) var lines = [Line]()
    var dots: [Bool] { cells.map { $0 == Self.ink } }
    subscript(x: Int, y: Int) -> Bool { cells[y*Self.width+x] == Self.ink }

    // MARK: Dots

    mutating func dot(_ x: Int, _ y: Int, _ on: Bool = true) {
        if x >= 0 && y >= 0 && x < Self.width && y < Self.height { cells[y*Self.width+x] = on ? Self.ink : Self.paper }
    }
    mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ on: Bool = true) {
        for j in 0..<h { for i in 0..<w { dot(x+i,y+j,on) } }
    }
    mutating func box(_ x: Int, _ y: Int, _ w: Int, _ h: Int) {
        fill(x,y,w,1); fill(x,y+h-1,w,1); fill(x,y,1,h); fill(x+w-1,y,1,h)
    }
    /// Halves go up, also below zero, so a picture is the same wherever it stands.
    static func nearest(_ v: Double) -> Int { Int((v+0.5).rounded(.down)) }

    // MARK: Text

    enum Align { case left, center, right }
    mutating func text(_ s: String, _ x: Int, _ y: Int, _ face: Face = .small, align: Align = .left, on: Bool = true) {
        let w = face.width(s)
        var at = align == .left ? x : align == .right ? x-w : Self.nearest(Double(x)-Double(w)/2)
        lines.append(Line(text:s,face:face,x:at,y:y,width:w))
        for c in s {
            let glyph = face[c]
            for (i,j) in glyph.dots { dot(at+i,y+j,on) }
            at += glyph.width+1
        }
    }
    mutating func paragraph(_ s: String, _ y: Int, limit: Int = 102) {
        for (i,line) in Face.small.wrap(s,limit).enumerated() { text(line,Self.middle,y+i*11,align:.center) }
    }
    mutating func header(_ s: String) {
        let half = Double(Face.small.width(s))/2
        let a = Self.nearest(Double(Self.middle)-half)-4, b = Self.nearest(Double(Self.middle)+half)+3
        fill(3,6,a-3,1); fill(b,6,Self.width-3-b,1)
        text(s,Self.middle,2,align:.center)
    }

    // MARK: Shapes

    typealias Fill = (Int,Int) -> Bool
    // One line each: declared together, both closures came out as the first one.
    static let solid: Fill = { _,_ in true }
    static let empty: Fill = { _,_ in false }
    /// The only shade: every second dot.
    static let half: Fill = { ($0+$1)%2 != 0 }

    /// Paints a shape: an outline of `line` dots, then the fill. A halo keeps
    /// it clear of what lies behind.
    mutating func paint(_ shape: Outline, _ fill: Fill, line: Int = 1, halo: Int = 0) {
        let xs = max(0,Int(shape.left)-2)..<min(Self.width,Int(shape.right)+4)
        let ys = max(0,Int(shape.top)-2)..<min(Self.height,Int(shape.bottom)+4)
        var mask = [Bool](repeating:false,count:cells.count)
        for y in ys { for x in xs {
            var n = 0
            for (a,b) in [(0.25,0.25),(0.75,0.25),(0.25,0.75),(0.75,0.75)] where shape.holds(Double(x)+a,Double(y)+b) { n += 1 }
            mask[y*Self.width+x] = n > 1
        } }
        func near(_ x: Int, _ y: Int, _ r: Int, _ want: Bool) -> Bool {
            for j in -r...r { for i in -r...r where abs(i)+abs(j) <= r+(r > 1 ? 1 : 0) {
                let a = x+i, b = y+j
                if (xs.contains(a) && ys.contains(b) && mask[b*Self.width+a]) == want { return true }
            } }
            return false
        }
        for y in ys { for x in xs {
            if mask[y*Self.width+x] { dot(x,y,line > 0 && near(x,y,line,false) || fill(x,y)) }
            else if halo > 0 && near(x,y,halo,true) { dot(x,y,false) }
        } }
    }

    /// A picture takes a while to work out, so it is worked out once.
    private enum Picture: Hashable { case icon(Icon,Int,Int), goose(Pose,honk: Bool, asleep: Bool) }
    private static var kept = [Picture:[(Int,UInt8)]]()
    private mutating func stamp(_ picture: Picture, _ draw: (inout Lcd) -> Void) {
        if Self.kept[picture] == nil {
            var blank = Lcd()
            blank.cells = blank.cells.map { _ in Self.bare }
            draw(&blank)
            Self.kept[picture] = blank.cells.enumerated().filter { $0.element != Self.bare }.map { ($0.offset,$0.element) }
        }
        for (i,cell) in Self.kept[picture]! { cells[i] = cell }
    }
}

/// A shape as a test of a point, with the rectangle it fits in.
struct Outline {
    typealias Point = (x: Double, y: Double)
    let left, top, right, bottom: Double
    let holds: (Double,Double) -> Bool

    init(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double, _ holds: @escaping (Double,Double) -> Bool) {
        (self.left,self.top,self.right,self.bottom,self.holds) = (left,top,right,bottom,holds)
    }
    init(around p: [Point], by r: Double = 0, _ holds: @escaping (Double,Double) -> Bool) {
        self.init(p.map(\.x).min()!-r,p.map(\.y).min()!-r,p.map(\.x).max()!+r,p.map(\.y).max()!+r,holds)
    }
    static func area(_ p: [Point]) -> Outline {
        Outline(around:p) { x,y in
            var inside = false, b = p[p.count-1]
            for a in p {
                if (a.y > y) != (b.y > y) && x < (b.x-a.x)*(y-a.y)/(b.y-a.y)+a.x { inside.toggle() }
                b = a
            }
            return inside
        }
    }
    static func ball(_ cx: Double, _ cy: Double, _ r: Double) -> Outline {
        Outline(cx-r,cy-r,cx+r,cy+r) { hypot($0-cx,$1-cy) <= r }
    }
    static func slab(_ x0: Double, _ y0: Double, _ w: Double, _ h: Double, corner q: Double = 0) -> Outline {
        Outline(x0,y0,x0+w,y0+h) { x,y in
            guard x >= x0 && x <= x0+w && y >= y0 && y <= y0+h else { return false }
            return hypot(max(x0+q-x,x-(x0+w-q),0),max(y0+q-y,y-(y0+h-q),0)) <= q+0.01
        }
    }
    /// A line of the given radius with round ends.
    static func cord(_ p: [Point], _ r: Double) -> Outline {
        Outline(around:p,by:r) { x,y in
            zip(p,p.dropFirst()).contains { a,b in
                let dx = b.x-a.x, dy = b.y-a.y, long = dx*dx+dy*dy
                let t = max(0,min(1,((x-a.x)*dx+(y-a.y)*dy)/(long == 0 ? 1 : long)))
                return hypot(x-a.x-t*dx,y-a.y-t*dy) <= r
            }
        }
    }
    static func + (a: Outline, b: Outline) -> Outline {
        Outline(min(a.left,b.left),min(a.top,b.top),max(a.right,b.right),max(a.bottom,b.bottom)) { a.holds($0,$1) || b.holds($0,$1) }
    }
    func without(_ cut: @escaping (Double,Double) -> Bool) -> Outline {
        Outline(left,top,right,bottom) { holds($0,$1) && !cut($0,$1) }
    }
    /// A path from its first point through lines (2 numbers), quadratic (4) and
    /// cubic (6) curves. Each control point comes before the end point.
    static func path(_ steps: [Double]...) -> [Point] {
        var out: [Point] = [(steps[0][0],steps[0][1])]
        for s in steps.dropFirst() {
            let p = out[out.count-1]
            func at(_ t: Double, _ from: Double, _ i: Int) -> Double {
                let u = 1-t
                if s.count == 4 { return u*u*from + 2*u*t*s[i] + t*t*s[i+2] }
                return u*u*u*from + 3*u*u*t*s[i] + 3*u*t*t*s[i+2] + t*t*t*s[i+4]
            }
            if s.count == 2 { out.append((s[0],s[1])); continue }
            for i in 1...20 { let t = Double(i)/20; out.append((at(t,p.x,0),at(t,p.y,1))) }
        }
        return out
    }
}

// MARK: Pictures

/// One rule for all: a closed outline, solid masses and a single half-tone.
extension Lcd {
    enum Icon { case restart, stop, restore, chats, logs, warning }

    mutating func icon(_ icon: Icon, _ cx: Int, _ cy: Int) {
        stamp(.icon(icon,cx,cy)) { lcd in
            let x = Double(cx), y = Double(cy)
            switch icon {
            case .restart:
                for (d,fill) in [(1.0,Self.empty),(-1.0,Self.solid)] {
                    let r = 16.0, w = 3.6
                    let arc = Outline(x-r-w,y-r-w,x+r+w,y+r+w) { p,q in
                        let a = (p-x)*d, b = (q-y)*d, far = hypot(a,b)
                        return far > r-w && far < r+w && b <= 0 && atan2(b,a) > -2.62
                    }
                    lcd.paint(arc + .area([(x+d*(r-10),y-d),(x+d*(r+10),y-d),(x+d*r,y+d*11)]),fill,line:2,halo:1)
                }
            case .stop:
                lcd.paint(.cord(Outline.path([x-9,y],[x-22,y,x-28,y+2,x-26,y+10],[x-24,y+19,x-36,y+22,x-42,y+14]),1.6),Self.solid,line:0)
                lcd.paint(.slab(x-3,y-8,9,4) + .slab(x-3,y+4,9,4),Self.solid,line:0)
                lcd.paint(.slab(x-17,y-12,14,24,corner:4),{ a,_ in a < cx-10 },line:2)
                lcd.paint(.slab(x+13,y-17,26,34,corner:5),Self.empty,line:2)
                lcd.paint(.slab(x+19,y-9,10,5) + .slab(x+19,y+4,10,5),Self.solid,line:0)
                lcd.paint(.slab(x+33,y-15,4,30),Self.half,line:0)
            case .restore:
                lcd.paint(.area([(x-12,y-21),(x+20,y-21),(x+27,y-14),(x+27,y+21),(x-12,y+21)]),Self.solid,line:2)
                lcd.paint(.slab(x-5,y-21,20,13),Self.empty,line:0)
                lcd.paint(.slab(x+6,y-19,5,9),Self.solid,line:0)
                lcd.paint(.slab(x-6,y+1,27,18),Self.empty,line:0)
                for (down,w) in [(5,19),(9,19),(13,12)] { lcd.fill(cx-2,cy+down,w,1) }
                lcd.paint(.area([(x-33,y-2),(x-17,y-17),(x-17,y-8),(x+3,y-8),(x+3,y+4),(x-17,y+4),(x-17,y+13)]),Self.empty,line:2,halo:2)
            case .chats:
                lcd.paint(.slab(x-32,y-22,42,29,corner:6) + .area([(x-24,y+4),(x-12,y+4),(x-25,y+16)]),Self.empty,line:2)
                lcd.text("bb",cx-11,cy-15,.big,align:.center)
                lcd.paint(.slab(x-6,y-5,38,25,corner:6) + .area([(x+13,y+18),(x+25,y+18),(x+27,y+28)]),Self.solid,line:0,halo:2)
                for a in [2,12,22] { lcd.fill(cx+a,cy+6,4,4,false) }
            case .logs:
                lcd.paint(.area([(x-14,y-18),(x+22,y-18),(x+22,y+25),(x-14,y+25)]),Self.solid,line:0)
                lcd.paint(.area([(x-20,y-23),(x+7,y-23),(x+18,y-12),(x+18,y+21),(x-20,y+21)]),Self.empty,line:2,halo:1)
                lcd.paint(.area([(x+6,y-22),(x+17,y-11),(x+6,y-11)]),Self.solid,line:0)
                for (down,w) in [(0,9),(7,21),(14,16),(21,21),(28,7)] { lcd.fill(cx-15,cy-13+down,2,2); lcd.fill(cx-11,cy-13+down,w,2) }
            case .warning:
                lcd.paint(.area([(x,y-19),(x+23,y+17),(x-23,y+17)]) + .cord([(x,y-18),(x+22,y+16),(x-22,y+16),(x,y-18)],3),
                          Self.solid,line:0)
                lcd.paint(.area([(x-3.6,y-9),(x+3.6,y-9),(x+2,y+6),(x-2,y+6)]),Self.empty,line:0)
                lcd.fill(cx-2,cy+9,4,4,false)
            }
        }
    }

    /// Where the goose stands and how it is cut. `scale` is dots per unit of a
    /// 100-unit square, `floor` is where the chest ends.
    struct Pose: Hashable {
        let x, y, scale: Double
        var floor = 95.0, bold = false, rays = true
        static let home = Pose(x:35,y:9,scale:0.35,rays:false)
        static let done = Pose(x:17,y:6,scale:0.72,bold:true)
        static let appIcon = Pose(x:1,y:0,scale:0.42,floor:99,bold:true)
        static let menuBar = Pose(x:1,y:-1,scale:0.36)
    }

    /// The pilot is a goose. It keeps its beak shut on the original weights and
    /// honks on the uncensored ones.
    mutating func goose(_ pose: Pose, honk: Bool = false, asleep: Bool = false) {
        stamp(.goose(pose,honk:honk,asleep:asleep)) { $0.draw(pose,honk,asleep) }
    }
    private mutating func draw(_ pose: Pose, _ honk: Bool, _ asleep: Bool) {
        let ox = pose.x, oy = pose.y, s = pose.scale, t = pose.bold ? 2 : 1
        func at(_ p: [Outline.Point]) -> [Outline.Point] { p.map { (ox+$0.x*s,oy+$0.y*s) } }
        func turn(_ p: [Outline.Point], _ degrees: Double) -> [Outline.Point] {
            let a = degrees * .pi/180
            return p.map { let x = $0.x-68, y = $0.y-37; return (68+x*cos(a)-y*sin(a),37+x*sin(a)+y*cos(a)) }
        }
        func ball(_ r: Double) -> Outline { .ball(ox+58*s,oy+29*s,r*s) }
        // Two scarf ends fly behind the neck, a flying jacket is below it. At a
        // small size the ends are shorter.
        let short = s > 0.38 ? 0.0 : 11
        paint(.cord(at(Outline.path([40,71],[30,62,22,76,4+short,63])),5.2*s),Self.half,line:t)
        paint(.cord(at(Outline.path([40,76],[30,74,26,90,11+short,84])),4.4*s),Self.half,line:t)
        paint(Outline.area(at(Outline.path([10,112],[10,86,30,84,37,76],[62,76],[70,84,88,86,88,112]))).without { $1 > oy+pose.floor*s },
              Self.solid,line:0,halo:1)
        paint(Outline.area(at(Outline.path([37,78],[38,60,31,48,31,33],[31,18,41,9,54,9],[68,9,76,20,76,31],[76,43,65,46,63,54],[61,61,60,68,62,78])))
            .without { $1 > oy+78*s },Self.empty,line:t)
        let upper = Outline.path([66,21],[82,21,97,29,99,36],[97,39,82,39,66,39])
        let lower = Outline.path([62,37],[74,39],[82,40,88,41,93,41],[88,49,74,53,62,43])
        if honk { paint(.area(at([(64,33),(86,27),(84,47),(64,44)])),Self.solid,line:0) }
        paint(.area(at(honk ? turn(lower,26) : lower)),Self.half,line:t)
        paint(.area(at(honk ? turn(upper,-19) : upper)),Self.empty,line:t)
        paint(Outline.cord(at(Outline.path([56,28],[44,25,31,31])),3.6*s).without { x,_ in x < ox+31.5*s },Self.solid,line:0)
        paint(ball(15.2),Self.solid,line:0)
        if asleep {
            paint(ball(10.8),Self.empty,line:0)
            paint(.cord(at(Outline.path([50,29],[58,36,66,29])),max(0.6,1.6*s)),Self.solid,line:0)
        } else {
            paint(ball(11.4).without(ball(8.4).holds),Self.empty,line:0)
            let shine = max(2,Self.nearest(s*5))
            fill(Self.nearest(ox+52.5*s),Self.nearest(oy+23.5*s),shine,shine,false)
        }
        // The scarf hugs the neck.
        paint(.area(at(Outline.path([35,65],[49,72,63,65],[67,70,65,78],[50,85,36,79],[33,72,35,65]))),Self.half,line:t)
        if honk && pose.rays {
            for ray in [Outline.path([99,14],[106,7]),Outline.path([107,33],[116,32]),Outline.path([101,56],[109,61])] {
                paint(.cord(at(ray),pose.bold ? 1.5 : 0.8),Self.solid,line:0)
            }
        }
    }
}

// MARK: Snake

/// While the weights load, the neck of the goose is a snake. It shows
/// activity, not percent.
struct Snake {
    private static let side = 17
    private static let head = [".#####...","#######..","##...###.","##.#.####","##...###.","#######.."]
    private struct Cell: Hashable { var x, y: Int }
    private var body = (2...6).reversed().map { Cell(x:$0,y:8) }
    private var way = Cell(x:1,y:0), food = Cell(x:11,y:4)
    private var facesRight = true
    private var seed = 7

    private func free(_ c: Cell) -> Bool {
        // The tail leaves its cell on this very step.
        (0..<Self.side).contains(c.x) && (0..<Self.side).contains(c.y) && !body.dropLast().contains(c)
    }
    private func around(_ c: Cell) -> [Cell] {
        [(1,0),(-1,0),(0,1),(0,-1)].map { Cell(x:c.x+$0,y:c.y+$1) }.filter(free)
    }
    /// How many cells it could still reach, counted only as far as it matters.
    private func room(_ from: Cell) -> Int {
        var seen: Set = [from], next = [from]
        while seen.count < 60, let c = next.popLast() {
            for n in around(c) where seen.insert(n).inserted { next.append(n) }
        }
        return seen.count
    }
    mutating func step() {
        let head = body[0]
        func cost(_ c: Cell) -> Double {
            let ahead = c.x-head.x == way.x && c.y-head.y == way.y
            return Double(abs(c.x-food.x)+abs(c.y-food.y)) - (ahead ? 0.1 : 0) + (room(c) < body.count+4 ? 50 : 0)
        }
        let choices = around(head).map { (cell:$0,cost:cost($0)) }
        guard let next = choices.min(by:{ $0.cost < $1.cost })?.cell else { self = Snake(); return }
        way = Cell(x:next.x-head.x,y:next.y-head.y)
        if way.x != 0 { facesRight = way.x > 0 }
        body.insert(next,at:0)
        guard next == food else { body.removeLast(); return }
        repeat {
            seed = (seed*73+41)%997
            food = Cell(x:1+seed%(Self.side-2),y:1+(seed>>3)%(Self.side-2))
        } while body.contains(food)
        if body.count > 26 { body.removeLast(body.count-26) }
    }
    func draw(on lcd: inout Lcd) {
        func x(_ c: Cell) -> Int { 5+c.x*6 }
        func y(_ c: Cell) -> Int { 16+c.y*6 }
        for (a,b) in zip(body,body.dropFirst()+[body[body.count-1]]) {
            lcd.fill(min(x(a),x(b)),min(y(a),y(b)),a.x == b.x ? 4 : 10,a.y == b.y ? 4 : 10)
        }
        let tail = body[body.count-1]
        lcd.box(x(tail)-1,y(tail)-1,6,6)
        for j in 0..<4 { for i in 0..<4 { lcd.dot(x(tail)+i,y(tail)+j,Lcd.half(x(tail)+i,y(tail)+j)) } }
        lcd.fill(x(food),y(food),4,4); lcd.fill(x(food)+1,y(food)+1,2,2,false)
        let left = x(body[0])-(facesRight ? 1 : 4), top = y(body[0])-1
        for (j,row) in Self.head.enumerated() { for (i,c) in row.enumerated() {
            let at = left+(facesRight ? i : 8-i)
            if c == "#" { lcd.dot(at,top+j) }
            else if (2...4).contains(i) && (2...4).contains(j) { lcd.dot(at,top+j,false) }
        } }
    }
}

// MARK: Faces

extension Lcd {
    /// Letters drawn for this screen. `small` has every character a message can
    /// hold: printable ASCII and – — ’ …
    struct Face {
        struct Glyph { let width: Int; let dots: [(Int,Int)] }
        let height: Int
        private let glyphs: [Character:Glyph]
        /// A hollow box stands for a character nobody has drawn.
        private let unknown: Glyph

        static let small = Face(height:7,bold:false,smallRows)
        static let big = Face(height:10,bold:true,bigRows)
        static let key = Face(height:8,bold:true,keyRows)

        /// `bold` doubles every dot to the right.
        private init(height: Int, bold: Bool, _ source: [Character:String]) {
            func bake(_ rows: [String]) -> Glyph {
                var dots = [(Int,Int)]()
                for (y,row) in rows.enumerated() { for (x,c) in row.enumerated() where c == "#" {
                    dots.append((x,y))
                    if bold { dots.append((x+1,y)) }
                } }
                return Glyph(width:rows.map(\.count).max()!+(bold ? 1 : 0),dots:dots)
            }
            self.height = height
            var baked = source.mapValues { bake(Self.rows($0)) }
            baked[" "] = Glyph(width:bold ? 3 : 2,dots:[])
            glyphs = baked
            unknown = bake(["####"]+Array(repeating:"#..#",count:height-2)+["####"])
        }
        /// Rows from the top of a capital letter down. `_` is an empty row and
        /// `#..#*3` is the same row three times.
        private static func rows(_ source: String) -> [String] {
            source.split(separator:" ").flatMap { part in
                let bits = part.split(separator:"*")
                return Array(repeating:bits[0] == "_" ? "" : String(bits[0]),count:bits.count == 2 ? Int(bits[1])! : 1)
            }
        }
        subscript(c: Character) -> Glyph { glyphs[c] ?? unknown }
        func draws(_ c: Character) -> Bool { glyphs[c] != nil }
        func width(_ s: String) -> Int { s.reduce(-1) { $0+self[$1].width+1 } }
        func wrap(_ s: String, _ limit: Int) -> [String] {
            var out = [String]()
            for part in s.split(separator:"\n") {
                var line = ""
                for word in part.split(separator:" ") {
                    let longer = line.isEmpty ? String(word) : line+" "+word
                    if width(longer) <= limit { line = longer; continue }
                    if !line.isEmpty { out.append(line) }
                    line = ""
                    // An address can be wider than the screen, and nothing may be cut off.
                    for c in word {
                        if width(line+String(c)) > limit { out.append(line); line = "" }
                        line.append(c)
                    }
                }
                out.append(line)
            }
            return out
        }

        /// Capital 7 dots, small letter 5.
        private static let smallRows: [Character:String] = [
            "!":"#*5 . #", "\"":"#.# #.#", "#":"_ .#.#. ##### .#.#. ##### .#.#.",
            "$":"..#.. .#### #.#.. .###. ..#.# ####. ..#..", "%":"##..# ##.#. ...#. ..#.. .#... .#.## #..##",
            "&":".#... #.#.. #.#.. .#... #.#.# #..#. .##.#", "'":"# #", "(":".# #.*5 .#", ")":"#. .#*5 #.",
            "*":"_ #.# .#. #.#", "+":"_ ..#.. ..#.. ##### ..#.. ..#..", ",":"..*6 .# .# #.", "-":"_*3 ###", ".":".*6 #",
            "/":"...# ...# ..#. ..#. .#.. .#.. #...", "0":".##. #..#*5 .##.", "1":"..#. .##. ..#.*5",
            "2":".##. #..# ...# ..#. .#.. #... ####", "3":".##. #..# ...# .##. ...# #..# .##.",
            "4":"...# ..## .#.# #..# #### ...# ...#", "5":"#### #... ###. ...# ...# #..# .##.",
            "6":".##. #... #... ###. #..# #..# .##.", "7":"#### ...# ...# ..#. ..#. .#.. .#..",
            "8":".##. #..# #..# .##. #..# #..# .##.", "9":".##. #..# #..# .### ...# ...# .##.", ":":". . # .*3 #",
            ";":".. .. .# ..*3 .# .# #.", "<":"_ ..# .#. #.. .#. ..#", "=":"_ _ #### _ ####", ">":"_ #.. .#. ..# .#. #..",
            "?":".##. #..# ...# ..#. .#.. .... .#..", "@":".###. #...# #.### #.#.# #.### #.... .###.",
            "A":".###. #...# #...# ##### #...#*3", "B":"####. #...# #...# ####. #...# #...# ####.",
            "C":".###. #...# #....*3 #...# .###.", "D":"####. #...#*5 ####.", "E":"#### #... #... ###. #... #... ####",
            "F":"#### #... #... ###. #...*3", "G":".###. #...# #.... #.### #...# #...# .###.",
            "H":"#...#*3 ##### #...#*3", "I":"#*7", "J":"...#*5 #..# .##.", "K":"#..# #..# #.#. ##.. #.#. #..# #..#",
            "L":"#...*6 ####", "M":"#...# ##.## #.#.# #.#.# #...#*3", "N":"#...# ##..# ##..# #.#.# #..## #..## #...#",
            "O":".###. #...#*5 .###.", "P":"####. #...# #...# ####. #....*3", "Q":".###. #...#*3 #.#.# #..#. .##.#",
            "R":"####. #...# #...# ####. #.#.. #..#. #...#", "S":".#### #.... #.... .###. ....# ....# ####.",
            "T":"##### ..#..*6", "U":"#...#*6 .###.", "V":"#...#*4 .#.#. .#.#. ..#..", "W":"#...#*3 #.#.#*3 .#.#.",
            "X":"#...# #...# .#.#. ..#.. .#.#. #...# #...#", "Y":"#...# #...# .#.#. ..#..*4",
            "Z":"##### ....# ...#. ..#.. .#... #.... #####", "[":"## #.*5 ##", "\\":"#... #... .#.. .#.. ..#. ..#. ...#",
            "]":"## .#*5 ##", "^":".#. #.#", "_":"_*7 ####", "`":"#. .#", "a":"_ _ .##. ...# .### #..# .###",
            "b":"#... #... ###. #..#*3 ###.", "c":"_ _ .## #..*3 .##", "d":"...# ...# .### #..#*3 .###",
            "e":"_ _ .##. #..# #### #... .###", "f":"..# .#. ### .#.*4", "g":"_ _ .### #..#*3 .### ...# .##.",
            "h":"#... #... ###. #..#*4", "i":"# . #*5", "j":".# .. .#*6 #.", "k":"#... #... #..# #.#. ##.. #.#. #..#",
            "l":"#*7", "m":"_ _ ##.#. #.#.#*4", "n":"_ _ ###. #..#*4", "o":"_ _ .##. #..#*3 .##.",
            "p":"_ _ ###. #..#*3 ###. #... #...", "q":"_ _ .### #..#*3 .### ...# ...#", "r":"_ _ #.# ##. #..*3",
            "s":"_ _ .### #... .##. ...# ###.", "t":".#. .#. ### .#.*3 ..#", "u":"_ _ #..#*4 .###", "v":"_ _ #.#*4 .#.",
            "w":"_ _ #...# #.#.#*3 .#.#.", "x":"_ _ #.# #.# .#. #.# #.#", "y":"_ _ #..#*4 .### ...# .##.",
            "z":"_ _ #### ...# .##. #... ####", "{":"..# .#. .#. #.. .#. .#. ..#", "|":"#*9",
            "}":"#.. .#. .#. ..# .#. .#. #..", "~":"_ _ .#.# #.#.", "–":"_*3 ####", "—":"_*3 ######", "’":".# .# #.",
            "…":"_*6 #.#.#",
        ]
        /// Capital 10 dots, small letter 7: numbers and menu titles.
        private static let bigRows: [Character:String] = [
            "!":"#*7 . # #", ".":".*9 #", "0":".###. #...#*8 .###.", "1":"..# .## #.# ..#*7",
            "2":".###. #...# ....# ....# ...#. ..#.. .#... #.... #.... #####",
            "3":".###. #...# ....# ....# ..##. ....#*3 #...# .###.",
            "4":"...#. ..##. ..##. .#.#. .#.#. #..#. ##### ...#.*3",
            "5":"##### #.... #.... ####. #...# ....#*3 #...# .###.", "6":".###. #...# #.... #.... ####. #...#*4 .###.",
            "7":"##### ....# ....# ...#. ...#. ..#.. ..#.. .#...*3", "8":".###. #...#*3 .###. #...#*4 .###.",
            "9":".###. #...#*4 .#### ....# ....# #...# .###.",
            "?":".###. #...# ....# ....# ...#. ..#.. ..#.. ..... ..#.. ..#..",
            "A":"..#.. .#.#. .#.#. #...#*3 ##### #...#*3", "B":"####. #...#*3 ####. #...#*4 ####.",
            "C":".###. #...# #....*6 #...# .###.", "D":"####. #...#*8 ####.", "E":"#### #...*3 ###. #...*4 ####",
            "F":"#### #...*3 ###. #...*5", "G":".###. #...# #....*3 #.### #...#*3 .###.", "H":"#...#*4 ##### #...#*5",
            "I":"#*10", "L":"#...*9 ####", "M":"#.....# ##...## ##...## #.#.#.# #.#.#.# #..#..# #..#..# #.....#*3",
            "N":"#....# ##...# ##...# #.#..# #.#..# #..#.# #..#.# #...## #...## #....#", "O":".###. #...#*8 .###.",
            "P":"####. #...#*4 ####. #....*4", "Q":".###. #...#*6 #.#.# #..#. .##.#",
            "R":"####. #...#*3 ####. #.#.. #..#. #..#. #...# #...#",
            "S":".###. #...# #.... #.... .##.. ...#. ....# ....# #...# .###.", "T":"##### ..#..*9", "U":"#...#*9 .###.",
            "Z":"##### ....# ....# ...#. ...#. ..#.. .#... .#... #.... #####",
            "a":"_*3 .###. ....# ....# .#### #...# #...# .####", "b":"#....*3 ####. #...#*5 ####.",
            "c":"_*3 .###. #...# #....*3 #...# .###.", "d":"....#*3 .#### #...#*5 .####",
            "e":"_*3 .###. #...# #...# ##### #.... #...# .###.", "f":"..## .#.. .#.. #### .#..*6",
            "g":"_*3 .#### #...#*5 .#### ....# #...# .###.", "h":"#....*3 ####. #...#*6", "i":"# # . #*7",
            "k":"#....*3 #...# #..#. #.#.. ##... #.#.. #..#. #...#", "l":"#*10", "m":"_*3 ###.##. #..#..#*6",
            "n":"_*3 ####. #...#*6", "o":"_*3 .###. #...#*5 .###.", "p":"_*3 ####. #...#*5 ####. #....*3",
            "r":"_*3 #.## ##.. #...*5", "s":"_*3 .###. #...# #.... .###. ....# #...# .###.",
            "t":"_ .#.. .#.. #### .#..*5 ..##", "u":"_*3 #...#*6 .####", "v":"_*3 #...#*3 .#.#.*3 ..#..",
            "x":"_*3 #...# #...# .#.#. ..#.. .#.#. #...# #...#", "y":"_*3 #...#*6 .#### ....# #...# .###.",
            "–":"_*5 ####",
        ]
        /// Capital 8 dots, small letter 6: the names of the keys.
        private static let keyRows: [Character:String] = [
            "A":"..#.. .#.#. .#.#. #...# #...# ##### #...# #...#", "B":"####. #...# #...# ####. #...#*3 ####.",
            "C":".###. #...# #....*4 #...# .###.", "D":"####. #...#*6 ####.",
            "K":"#...# #..#. #.#.. ##... #.#.. #..#. #...# #...#", "L":"#...*7 ####",
            "M":"#.....# ##...## ##...## #..#..# #..#..# #.....#*3", "O":".###. #...#*6 .###.",
            "Q":".###. #...#*4 #..## #..#. .##.#", "R":"####. #...#*3 ####. #..#. #...# #...#",
            "S":".###. #...# #.... .###. ....# ....# #...# .###.", "a":"_ _ .###. ....# .#### #...# #...# .####",
            "b":"#.... #.... ####. #...#*4 ####.", "c":"_ _ .###. #...# #.... #.... #...# .###.",
            "d":"....# ....# .#### #...#*4 .####", "e":"_ _ .###. #...# ##### #.... #...# .###.",
            "h":"#.... #.... ####. #...#*5", "i":"# . #*6", "k":"#.... #.... #..#. #.#.. ##... #.#.. #..#. #...#",
            "l":"#*8", "n":"_ _ ####. #...#*5", "o":"_ _ .###. #...#*4 .###.", "p":"_ _ ####. #...#*4 ####. #.... #....",
            "r":"_ _ #.## ##.. #...*4", "s":"_ _ .#### #.... .###. ....# ....# ####.", "t":".#.. .#.. #### .#..*4 ..##",
            "u":"_ _ #...#*5 .####", "w":"_ _ #.....# #..#..#*4 .##.##.", "y":"_ _ #...#*5 .#### ....# .###.",
        ]
    }
}
