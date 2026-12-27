import AppKit
// Makes the app's keycap typeface from the picture of the keyboard, in which every legend was redrawn from photographs.
//   swift Scripts/keycap_font.swift <S99ProRanni_HD_实拍配色.png> <out.ttf>
// Capitals, digits and punctuation as printed on the caps. Small letters show the capitals, since the caps have no others.

let arguments = CommandLine.arguments
let picture = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: arguments[1])))!.cgImage!
let width = picture.width, height = picture.height, scale = Double(width) / 1981
var pixels = [UInt8](repeating: 0, count: width * height * 4)
CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    .draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))

/// The tops of the caps, left, top, right and bottom, as in S99ArtworkGeometry.
let faces: [Int: [Double]] = [
    16: [63.9, 194.2, 128.5, 269.8], 17: [161.4, 194.2, 226, 269.8], 18: [258.8, 194.2, 323.4, 269.8], 19: [356.3, 194.2, 420.9, 269.8],
    20: [453.7, 194.2, 518.3, 269.8], 21: [551.2, 194.2, 615.8, 269.8], 22: [648.7, 194.2, 713.3, 269.8], 23: [746.1, 194.2, 810.7, 269.8],
    24: [843.6, 194.2, 908.2, 269.8], 25: [941, 194.2, 1005.6, 269.8], 26: [1038.5, 194.2, 1103.1, 269.8], 27: [1136, 194.2, 1200.6, 269.8],
    28: [1233.4, 194.2, 1298, 269.8], 33: [209.8, 291.2, 274.4, 367.2], 34: [307.3, 291.2, 371.9, 367.2], 35: [404.7, 291.2, 469.3, 367.2],
    36: [502.2, 291.2, 566.8, 367.2], 37: [599.6, 291.2, 664.2, 367.2], 38: [697.1, 291.2, 761.7, 367.2], 39: [794.6, 291.2, 859.2, 367.2],
    40: [892, 291.2, 956.6, 367.2], 41: [989.5, 291.2, 1054.1, 367.2], 42: [1086.9, 291.2, 1151.5, 367.2], 43: [1184.4, 291.2, 1249, 367.2],
    44: [1281.9, 291.2, 1346.5, 367.2], 49: [234.4, 389, 299, 464.1], 50: [331.9, 389, 396.5, 464.1], 51: [429.3, 389, 493.9, 464.1],
    52: [526.8, 389, 591.4, 464.1], 53: [624.2, 389, 688.8, 464.1], 54: [721.7, 389, 786.3, 464.1], 55: [819.2, 389, 883.8, 464.1],
    56: [916.6, 389, 981.2, 464.1], 57: [1014.1, 389, 1078.7, 464.1], 58: [1111.5, 389, 1176.1, 464.1], 59: [1209, 389, 1273.6, 464.1],
    66: [282.9, 486.3, 347.5, 561], 67: [380.4, 486.3, 445, 561], 68: [477.8, 486.3, 542.4, 561], 69: [575.3, 486.3, 639.9, 561],
    70: [672.7, 486.3, 737.3, 561], 71: [770.2, 486.3, 834.8, 561], 72: [867.7, 486.3, 932.3, 561], 73: [965.1, 486.3, 1029.7, 561],
    74: [1062.6, 486.3, 1127.2, 561], 75: [1160, 486.3, 1224.6, 561], 79: [1560.9, 486.3, 1625.5, 561], 98: [1756.6, 194.2, 1821.2, 269.8],
    100: [1560.9, 291.2, 1625.5, 367.2], 101: [1658.4, 291.2, 1723, 367.2], 102: [1756.6, 291.2, 1821.2, 367.2], 103: [1560.9, 389, 1625.5, 464.1],
    104: [1658.4, 389, 1723, 464.1], 105: [1756.6, 389, 1821.2, 464.1], 107: [1658.4, 486.3, 1723, 561], 108: [1756.6, 486.3, 1821.2, 561],
    109: [1658.4, 585.4, 1723, 658.2]
]

struct Point { var x: Double, y: Double }
typealias Outline = [Point]

/// Where a legend is: the key, and the part of its top to look at in shares of its width and height.
struct Place { let key: Int; var x = 0.03...0.97, y = 0.03...0.97; var isSingle = false }

// MARK: - From the picture to outlines

/// Lines along half coverage, in pixels of the picture, with the ink always on the same side.
func outlines(_ place: Place) -> [Outline] {
    let f = faces[place.key]!, w = f[2] - f[0], h = f[3] - f[1]
    let x0 = Int((f[0] + w * place.x.lowerBound) * scale), x1 = Int((f[0] + w * place.x.upperBound) * scale)
    let y0 = Int((f[1] + h * place.y.lowerBound) * scale), y1 = Int((f[1] + h * place.y.upperBound) * scale)
    let cols = x1 - x0, rows = y1 - y0
    // Red tells white from blue best.
    var v = (0..<rows * cols).map { Double(pixels[((y0 + $0 / cols) * width + x0 + $0 % cols) * 4]) }
    let ground = v.sorted()[v.count / 2], ink = 240.0
    v = v.map { min(1, max(0, ($0 - ground) / (ink - ground))) }
    // Parts too small to be lettering are grain or little stars.
    var part = [Int](repeating: 0, count: v.count), sizes = [0]
    for s in v.indices where part[s] == 0 && v[s] > 0.5 {
        var open = [s], n = 0
        part[s] = sizes.count
        while let q = open.popLast() {
            n += 1
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let x = q % cols + dx, y = q / cols + dy
                guard x >= 0, y >= 0, x < cols, y < rows, part[y * cols + x] == 0, v[y * cols + x] > 0.5 else { continue }
                part[y * cols + x] = sizes.count
                open.append(y * cols + x)
            }
        }
        sizes.append(n)
    }
    let most = sizes.max()!, kept = Set(sizes.indices.filter { $0 > 0 && (place.isSingle ? sizes[$0] == most : sizes[$0] > 40) })
    // Ink of dropped parts goes, soft edges of kept ones stay.
    for q in v.indices where v[q] > 0.12 {
        var near = false
        for dy in -2...2 { for dx in -2...2 {
            let x = q % cols + dx, y = q / cols + dy
            if x >= 0, y >= 0, x < cols, y < rows, kept.contains(part[y * cols + x]) { near = true }
        } }
        if !near { v[q] = 0 }
    }
    func at(_ x: Int, _ y: Int) -> Double { x < 0 || y < 0 || x >= cols || y >= rows ? 0 : v[y * cols + x] }

    // Marching squares.
    struct Edge: Hashable { let x: Int, y: Int, down: Bool }
    var next: [Edge: Edge] = [:]
    for y in -1..<rows { for x in -1..<cols {
        let a = at(x, y) > 0.5, b = at(x + 1, y) > 0.5, c = at(x + 1, y + 1) > 0.5, d = at(x, y + 1) > 0.5
        let top = Edge(x: x, y: y, down: false), bottom = Edge(x: x, y: y + 1, down: false), left = Edge(x: x, y: y, down: true), right = Edge(x: x + 1, y: y, down: true)
        switch (a, b, c, d) {
        case (true, false, false, false): next[left] = top
        case (false, true, false, false): next[top] = right
        case (false, false, true, false): next[right] = bottom
        case (false, false, false, true): next[bottom] = left
        case (true, true, false, false): next[left] = right
        case (false, true, true, false): next[top] = bottom
        case (false, false, true, true): next[right] = left
        case (true, false, false, true): next[bottom] = top
        case (false, true, true, true): next[top] = left
        case (true, false, true, true): next[right] = top
        case (true, true, false, true): next[bottom] = right
        case (true, true, true, false): next[left] = bottom
        case (true, false, true, false): next[left] = top; next[right] = bottom
        case (false, true, false, true): next[top] = right; next[bottom] = left
        default: break
        }
    } }
    func point(_ e: Edge) -> Point {
        let a = at(e.x, e.y), b = e.down ? at(e.x, e.y + 1) : at(e.x + 1, e.y), t = abs(b - a) < 1e-9 ? 0.5 : (0.5 - a) / (b - a)
        return Point(x: Double(x0 + e.x) + (e.down ? 0 : t), y: Double(y0 + e.y) + (e.down ? t : 0))
    }
    var found: [Outline] = []
    while let start = next.keys.first {
        var line: Outline = [], e = start
        while let to = next.removeValue(forKey: e) { line.append(point(e)); e = to }
        if line.count > 8 { found.append(line) }
    }
    return found
}

/// Takes the grain out of an edge without rounding its corners, then leaves only the points that matter.
func cleaned(_ line: Outline) -> [(Point, isCorner: Bool)] {
    let n = line.count
    func turn(_ i: Int, _ reach: Int) -> Double {
        let a = line[(i - reach + n) % n], b = line[i], c = line[(i + reach) % n]
        var t = atan2(c.y - b.y, c.x - b.x) - atan2(b.y - a.y, b.x - a.x)
        while t > .pi { t -= 2 * .pi }
        while t < -.pi { t += 2 * .pi }
        return abs(t)
    }
    let reach = min(5, max(1, n / 8)), turns = (0..<n).map { turn($0, reach) }
    let corner = (0..<n).map { i in turns[i] > 0.85 && (-reach...reach).allSatisfy { turns[(i + $0 + n) % n] <= turns[i] } }
    var smooth = line
    for i in 0..<n where !corner[i] {
        var x = 0.0, y = 0.0, sum = 0.0
        // Up to the next corner, not across it.
        for side in [-1, 1] {
            for k in (side < 0 ? 0 : 1)...4 {
                let j = ((i + side * k) % n + n) % n, weight = exp(-Double(k * k) / 6)
                x += line[j].x * weight; y += line[j].y * weight; sum += weight
                if corner[j] { break }
            }
        }
        smooth[i] = Point(x: x / sum, y: y / sum)
    }
    // Douglas-Peucker between corners.
    var keep = corner
    if !keep.contains(true) { keep[0] = true; keep[n / 2] = true }
    let fixed = keep.indices.filter { keep[$0] }
    func split(_ a: Int, _ b: Int) {
        guard b - a > 1 else { return }
        let p = smooth[a % n], q = smooth[b % n], length = max(1e-9, hypot(q.x - p.x, q.y - p.y))
        var worst = (0.0, a)
        for i in a + 1..<b {
            let r = smooth[i % n], away = length < 0.01 ? hypot(r.x - p.x, r.y - p.y) : abs((q.x - p.x) * (p.y - r.y) - (p.x - r.x) * (q.y - p.y)) / length
            if away > worst.0 { worst = (away, i) }
        }
        if worst.0 > 0.32 { keep[worst.1 % n] = true; split(a, worst.1); split(worst.1, b) }
    }
    for (i, a) in fixed.enumerated() { split(a, i + 1 < fixed.count ? fixed[i + 1] : fixed[0] + n) }
    return keep.indices.filter { keep[$0] }.map { (smooth[$0], corner[$0]) }
}

// MARK: - Sizes and places on the line

let capHeight = 700.0, unitsPerEm = 1000.0
struct Glyph { var contours: [[(x: Int, y: Int, on: Bool)]] = []; var advance = 0, left = 0, box = [0, 0, 0, 0] }
var glyphs: [(Character, Glyph)] = []

func bounds(_ lines: [Outline]) -> (x0: Double, y0: Double, x1: Double, y1: Double) {
    let all = lines.joined()
    return (all.map(\.x).min()!, all.map(\.y).min()!, all.map(\.x).max()!, all.map(\.y).max()!)
}

/// - Parameters:
///   - size: units for one pixel
///   - foot: where the lowest point comes to lie
func add(_ character: Character, _ lines: [Outline], size: Double, foot: Double, isMirrored: Bool = false) {
    let b = bounds(lines)
    // How much air each side has at an average height; open sides move closer to their neighbours.
    var air = [0.0, 0.0], heights = 0.0
    for step in 0..<40 {
        let y = b.y0 + (b.y1 - b.y0) * (Double(step) + 0.5) / 40
        var from = Double.infinity, to = -Double.infinity
        for line in lines { for (i, p) in line.enumerated() {
            let q = line[(i + 1) % line.count]
            if (p.y - y) * (q.y - y) <= 0 { from = min(from, p.x, q.x); to = max(to, p.x, q.x) }
        } }
        if from.isFinite { air[0] += min(180, (from - b.x0) * size); air[1] += min(180, (b.x1 - to) * size); heights += 1 }
    }
    let sides = air.map { max(20, 78 - 0.66 * $0 / max(1, heights)) }, left = isMirrored ? sides[1] : sides[0], right = isMirrored ? sides[0] : sides[1]
    var glyph = Glyph()
    for line in lines {
        var points = cleaned(line).map { p, isCorner -> (x: Int, y: Int, on: Bool) in
            let x = isMirrored ? b.x1 - p.x : p.x - b.x0
            return (Int((left + x * size).rounded()), Int((foot + (b.y1 - p.y) * size).rounded()), isCorner)
        }
        if isMirrored { points.reverse() }
        if points.count > 2 { glyph.contours.append(points) }
    }
    glyph.left = Int(left.rounded())
    glyph.advance = Int((left + (b.x1 - b.x0) * size + right).rounded())
    let all = glyph.contours.joined()
    glyph.box = [all.map(\.x).min()!, all.map(\.y).min()!, all.map(\.x).max()!, all.map(\.y).max()!]
    glyphs.append((character, glyph))
}

let letters: [(String, Int)] = [("QWERTYUIOP", 33), ("ASDFGHJKL", 49), ("ZXCVBNM", 66)]
var letterScale = 0.0
for (row, first) in letters { for (i, c) in row.enumerated() {
    // The bars under F and J are no part of the letter.
    let lines = outlines(Place(key: first + i, y: 0.03...0.8, isSingle: true)), b = bounds(lines), tall = b.y1 - b.y0
    // The caps were straightened one by one, so that their letters differ a little in size. Round ones reach a little further.
    switch c {
    case "O", "C", "G", "S": add(c, lines, size: (capHeight + 24) / tall, foot: -12)
    case "U", "J": add(c, lines, size: (capHeight + 12) / tall, foot: -12)
    // Its bowl is as large as the O; the tail hangs below.
    case "Q":
        let bowl = bounds(outlines(Place(key: 41, y: 0.03...0.8, isSingle: true))), size = (capHeight + 24) / (bowl.y1 - bowl.y0)
        add(c, lines, size: size, foot: capHeight + 12 - tall * size)
    default: add(c, lines, size: capHeight / tall, foot: 0)
    }
    if "EHITLF".contains(c) { letterScale += capHeight / tall / 6 }
} }
// Digits from the number pad, where they are largest.
for (c, key) in [("0", 109), ("1", 79), ("2", 107), ("3", 108), ("4", 103), ("5", 104), ("6", 105), ("7", 100), ("8", 101), ("9", 102)] as [(Character, Int)] {
    let lines = outlines(Place(key: key, y: 0.03...0.82, isSingle: true)), b = bounds(lines), size = (capHeight + ("0368".contains(c) ? 16 : 0)) / (c == "5" ? 118 / 7924 * Double(width) : b.y1 - b.y0)
    add(c, lines, size: size, foot: "035689".contains(c) ? -8 : 0)
}
// Punctuation in proportion to the letters, at the height it has on the caps: around the middle.
let upper = 0.03...0.5, lower = 0.5...0.97
let marks: [(Character, Place)] = [
    ("[", Place(key: 43, x: 0.03...0.26, y: 0.03...0.7)), ("{", Place(key: 43, x: 0.26...0.7, y: 0.03...0.7)), ("]", Place(key: 44, x: 0.03...0.25, y: 0.03...0.7)), ("}", Place(key: 44, x: 0.25...0.7, y: 0.03...0.7)),
    (";", Place(key: 58, x: 0.03...0.3, y: 0.03...0.7)), (":", Place(key: 58, x: 0.3...0.7, y: 0.03...0.7)), ("'", Place(key: 59, x: 0.03...0.3, y: 0.03...0.7)), ("\"", Place(key: 59, x: 0.3...0.7, y: 0.03...0.7)),
    (",", Place(key: 73, x: 0.03...0.22, y: 0.03...0.7)), ("<", Place(key: 73, x: 0.22...0.7, y: 0.03...0.7)), (".", Place(key: 74, x: 0.03...0.2, y: 0.03...0.7)), (">", Place(key: 74, x: 0.2...0.7, y: 0.03...0.7)),
    ("/", Place(key: 75, x: 0.03...0.3, y: 0.03...0.7)), ("?", Place(key: 75, x: 0.3...0.7, y: 0.03...0.7)),
    ("~", Place(key: 16, y: upper)), ("`", Place(key: 16, y: lower)), ("!", Place(key: 17, y: upper)), ("@", Place(key: 18, y: upper)), ("#", Place(key: 19, y: upper)), ("$", Place(key: 20, y: upper)), ("%", Place(key: 21, y: upper)),
    ("^", Place(key: 22, y: upper)), ("&", Place(key: 23, y: upper)), ("*", Place(key: 98)), ("(", Place(key: 25, y: upper)), (")", Place(key: 26, y: upper)),
    ("_", Place(key: 27, y: upper)), ("-", Place(key: 27, y: lower)), ("+", Place(key: 28, y: upper)), ("=", Place(key: 28, y: lower))
]
for (c, place) in marks {
    let lines = outlines(place), b = bounds(lines), tall = (b.y1 - b.y0) * letterScale
    let foot: Double
    switch c {
    case "'", "\"", "`": foot = capHeight - tall
    case "_": foot = -90
    default: foot = capHeight / 2 - tall / 2
    }
    add(c, lines, size: letterScale, foot: foot)
    // Not on any cap of this set: there Ranni's hat takes its place.
    if c == "/" { add("\\", lines, size: letterScale, foot: foot, isMirrored: true) }
}
glyphs.append((" ", Glyph(advance: 250)))
glyphs.sort { $0.0.unicodeScalars.first!.value < $1.0.unicodeScalars.first!.value }

// MARK: - The file

struct Bytes {
    var data = Data()
    mutating func u8(_ v: Int) { data.append(UInt8(truncatingIfNeeded: v)) }
    mutating func u16(_ v: Int) { u8(v >> 8); u8(v) }
    mutating func u32(_ v: Int) { u16(v >> 16); u16(v) }
    mutating func pad() { while data.count % 4 != 0 { u8(0) } }
}
let name = "S99 Keycaps", postScriptName = "S99Keycaps-Regular"
var glyf = Bytes(), loca = Bytes(), hmtx = Bytes(), mostPoints = 0, mostContours = 0
// The first glyph stands for all that are missing: an empty frame.
var missing = Glyph(advance: 560, left: 60)
missing.contours = [[(60, 0, true), (60, 700, true), (500, 700, true), (500, 0, true)], [(110, 50, true), (450, 50, true), (450, 650, true), (110, 650, true)]]
missing.box = [60, 0, 500, 700]
let all = [missing] + glyphs.map(\.1)
for g in all {
    loca.u32(glyf.data.count)
    hmtx.u16(g.advance); hmtx.u16(g.contours.isEmpty ? 0 : g.box[0])
    guard !g.contours.isEmpty else { continue }
    let points = Array(g.contours.joined())
    mostPoints = max(mostPoints, points.count); mostContours = max(mostContours, g.contours.count)
    glyf.u16(g.contours.count); g.box.forEach { glyf.u16($0) }
    var end = -1
    for c in g.contours { end += c.count; glyf.u16(end) }
    glyf.u16(0)
    points.forEach { glyf.u8($0.on ? 1 : 0) }
    var last = 0
    for p in points { glyf.u16(p.x - last); last = p.x }
    last = 0
    for p in points { glyf.u16(p.y - last); last = p.y }
    glyf.pad()
}
loca.u32(glyf.data.count)

var map: [Int: Int] = [:]
for (i, g) in glyphs.enumerated() {
    let code = Int(g.0.unicodeScalars.first!.value)
    map[code] = i + 1
    if g.0.isLetter { map[code + 32] = i + 1 }
}
map[0xA0] = map[32]
// Runs of codes with a common difference to their glyph numbers.
var runs: [(from: Int, to: Int, delta: Int)] = []
for code in map.keys.sorted() {
    let delta = map[code]! - code
    if let last = runs.last, last.to == code - 1, last.delta == delta { runs[runs.count - 1].to = code } else { runs.append((code, code, delta)) }
}
runs.append((0xFFFF, 0xFFFF, 1))
var cmap = Bytes()
cmap.u16(0); cmap.u16(1); cmap.u16(3); cmap.u16(1); cmap.u32(12)
let n = runs.count, power = Int(log2(Double(n)))
cmap.u16(4); cmap.u16(16 + 8 * n); cmap.u16(0); cmap.u16(2 * n); cmap.u16(2 << power); cmap.u16(power); cmap.u16(2 * n - (2 << power))
runs.forEach { cmap.u16($0.to) }; cmap.u16(0); runs.forEach { cmap.u16($0.from) }; runs.forEach { cmap.u16($0.delta) }; runs.forEach { _ in cmap.u16(0) }

let boxes = all.filter { !$0.contours.isEmpty }.map(\.box)
let box = [boxes.map { $0[0] }.min()!, boxes.map { $0[1] }.min()!, boxes.map { $0[2] }.max()!, boxes.map { $0[3] }.max()!]
// Above and below the capitals the same room, so that a label lies in the middle of its button.
let ascent = 950, descent = -250
var head = Bytes(); head.u32(0x10000); head.u32(0x10000); head.u32(0); head.u32(0x5F0F3CF5); head.u16(0x000B); head.u16(Int(unitsPerEm)); for _ in 0..<2 { head.u32(0); head.u32(0xE0000000) }
box.forEach { head.u16($0) }; head.u16(0); head.u16(8); head.u16(2); head.u16(1); head.u16(0)
var hhea = Bytes(); hhea.u32(0x10000); hhea.u16(ascent); hhea.u16(descent); hhea.u16(0); hhea.u16(all.map(\.advance).max()!); hhea.u16(box[0]); hhea.u16(0); hhea.u16(box[2]); hhea.u16(1); for _ in 0..<6 { hhea.u16(0) }; hhea.u16(0); hhea.u16(all.count)
var maxp = Bytes(); maxp.u32(0x10000); maxp.u16(all.count); maxp.u16(mostPoints); maxp.u16(mostContours); maxp.u16(0); maxp.u16(0); maxp.u16(2); for _ in 0..<8 { maxp.u16(0) }
var os2 = Bytes(); os2.u16(4); os2.u16(all.map(\.advance).reduce(0, +) / all.count); os2.u16(400); os2.u16(5); os2.u16(0); [650, 600, 0, 75, 650, 600, 0, 350, 50, 300].forEach { os2.u16($0) }; os2.u16(0); for _ in 0..<10 { os2.u8(0) }
os2.u32(1); os2.u32(0); os2.u32(0); os2.u32(0); os2.data.append(Data("S99K".utf8)); os2.u16(0x40); os2.u16(32); os2.u16(126); os2.u16(ascent); os2.u16(descent); os2.u16(0); os2.u16(ascent); os2.u16(-descent); os2.u32(1); os2.u32(0); os2.u16(Int(capHeight)); os2.u16(Int(capHeight)); os2.u16(0); os2.u16(32); os2.u16(2)
var post = Bytes(); post.u32(0x30000); post.u32(0); post.u16(-90); post.u16(50); post.u32(0); for _ in 0..<4 { post.u32(0) }
var names = Bytes(), strings = Bytes()
let texts = [(1, name), (2, "Regular"), (3, postScriptName + " 1.0"), (4, name), (5, "Version 1.0"), (6, postScriptName)]
names.u16(0); names.u16(texts.count); names.u16(6 + 12 * texts.count)
for (id, text) in texts { let d = text.data(using: .utf16BigEndian)!; [3, 1, 0x409, id, d.count, strings.data.count].forEach { names.u16($0) }; strings.data.append(d) }
names.data.append(strings.data)

let tables: [(String, Bytes)] = [("OS/2", os2), ("cmap", cmap), ("glyf", glyf), ("head", head), ("hhea", hhea), ("hmtx", hmtx), ("loca", loca), ("maxp", maxp), ("name", names), ("post", post)]
func sum(_ d: Data) -> Int {
    var padded = Bytes(data: d); padded.pad()
    var total: UInt32 = 0
    for i in stride(from: 0, to: padded.data.count, by: 4) { total &+= padded.data[i..<i + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) } }
    return Int(total)
}
var file = Bytes(), body = Bytes()
let step = Int(log2(Double(tables.count)))
file.u32(0x10000); file.u16(tables.count); file.u16(16 << step); file.u16(step); file.u16(16 * tables.count - (16 << step))
var headAt = 0
for (tag, table) in tables {
    let at = 12 + 16 * tables.count + body.data.count
    if tag == "head" { headAt = at }
    file.data.append(Data(tag.utf8)); file.u32(sum(table.data)); file.u32(at); file.u32(table.data.count)
    body.data.append(table.data); body.pad()
}
file.data.append(body.data)
var whole = Bytes(); whole.u32(0xB1B0AFBA - sum(file.data))
file.data.replaceSubrange(headAt + 8..<headAt + 12, with: whole.data)
try! file.data.write(to: URL(fileURLWithPath: arguments[2]))
print("\(glyphs.count) characters, \(file.data.count) bytes, at most \(mostPoints) points")
