import CoreGraphics
import simd

/// Where every bulb sits — on a string running around the edge of the
/// screen, or, for icicle lights, on strands hanging from a cord along the
/// top — plus the static artwork for the cord and sockets. All coordinates are drawable pixels with the origin top-left
/// (y down), matching Metal's fragment coordinates.
struct ChristmasLightsLayout {

    struct Bulb {
        /// Where the cord enters the socket.
        var socketBase: SIMD2<Float>
        /// Unit vector from the socket toward the bulb's tip.
        var axis: SIMD2<Float>
        var colorIndex: Int

        /// Where the glass starts (the socket's open end).
        func glassStart(socketLength: Float) -> SIMD2<Float> { socketBase + axis * socketLength }
    }

    /// Bulb colors, in the order they repeat along the string. C9s have the
    /// classic yellow, red, blue, green; tomatoes are only ever red; minis
    /// and icicles are red, magenta, blue, amber, green. Soft white is one
    /// warm white.
    static func colors(for style: ChristmasLightsSettings.BulbStyle,
                       color: ChristmasLightsSettings.BulbColor) -> [SIMD3<Float>] {
        if style.hasColorChoice {
            switch color {
            case .rainbow:
                break
            case .softWhite:
                return [SIMD3(1.00, 0.86, 0.62)]
            case .red:
                return [SIMD3(1.00, 0.08, 0.08), SIMD3(0.90, 0.04, 0.07), SIMD3(1.00, 0.16, 0.10), SIMD3(0.82, 0.03, 0.05)]
            case .blue:
                return [SIMD3(0.12, 0.34, 1.00), SIMD3(0.05, 0.20, 0.95), SIMD3(0.22, 0.48, 1.00), SIMD3(0.08, 0.26, 0.86)]
            case .green:
                return [SIMD3(0.12, 0.90, 0.28), SIMD3(0.05, 0.72, 0.20), SIMD3(0.30, 0.95, 0.35), SIMD3(0.06, 0.62, 0.24)]
            }
        }
        switch style {
        case .c9:
            return [SIMD3(1.00, 0.78, 0.12),  // yellow
                    SIMD3(1.00, 0.12, 0.22),  // red
                    SIMD3(0.18, 0.62, 1.00),  // blue
                    SIMD3(0.20, 0.92, 0.30)]  // green
        case .tomato:
            return [SIMD3(1.00, 0.14, 0.06),  // ripe red
                    SIMD3(0.92, 0.05, 0.10),  // deep cherry red
                    SIMD3(1.00, 0.22, 0.08),  // bright red
                    SIMD3(0.86, 0.04, 0.06)]  // dark red
        case .mini, .icicle:
            return [SIMD3(1.00, 0.08, 0.10),  // red
                    SIMD3(1.00, 0.12, 0.62),  // magenta
                    SIMD3(0.10, 0.30, 1.00),  // blue
                    SIMD3(1.00, 0.60, 0.06),  // amber
                    SIMD3(0.10, 0.85, 0.25)]  // green
        case .globe:
            return [SIMD3(0.10, 0.85, 0.45),  // green
                    SIMD3(1.00, 0.08, 0.10),  // red
                    SIMD3(0.10, 0.32, 1.00),  // blue
                    SIMD3(1.00, 0.74, 0.08),  // gold
                    SIMD3(0.62, 0.25, 1.00),  // purple
                    SIMD3(1.00, 0.52, 0.06)]  // amber
        }
    }
    let colors: [SIMD3<Float>]
    let style: ChristmasLightsSettings.BulbStyle
    /// White cord and bases (icicles, and soft-white minis), rather than green.
    let whiteCord: Bool

    let size: SIMD2<Float>
    /// Socket + glass, in pixels.
    let bulbLength: Float
    /// Minis sit in a tall plastic base, about as long as their glass.
    var socketLength: Float { bulbLength * (style == .icicle ? 0.38 : style == .globe ? 0.46 : style.isMini ? 0.44 : 0.36) }
    var glassLength: Float { bulbLength - socketLength }
    /// Where each bulb's light comes from: a little way into the glass.
    func lightCenter(of bulb: Bulb) -> SIMD2<Float> {
        bulb.glassStart(socketLength: socketLength) + bulb.axis * glassLength * (style.isMini ? 0.5 : 0.42)
    }

    private(set) var bulbs: [Bulb] = []
    /// Random sag of the cord between each bulb and the next.
    private var sags: [Float] = []
    /// Icicles: the cord along the top, and each strand's hanging point and bulbs (indices into `bulbs`).
    private var topCord: CGPath?
    private var strands: [(top: SIMD2<Float>, bulbs: Range<Int>)] = []

    /// `notch`, if the screen has one, is the camera housing at the top,
    /// in pixels (y down from the top edge); the string dips around it.
    /// `preview`: a few big bulbs on a short string across the top of a small
    /// view (the Options window), rather than all the way around a screen.
    init(size: SIMD2<Float>, bulbSize: Float, style: ChristmasLightsSettings.BulbStyle = .c9,
         color: ChristmasLightsSettings.BulbColor = .rainbow, notch: CGRect? = nil, preview: Bool = false) {
        let softWhite = style.hasColorChoice && color == .softWhite
        self.size = size
        colors = Self.colors(for: style, color: color)
        self.style = style
        whiteCord = style == .icicle || (style == .mini && softWhite)
        // Icicle strands are made of smaller bulbs, so there's room for lots of them.
        let scale: Float = preview ? size.y * 0.34 : min(size.x, size.y) * 0.085
        bulbLength = scale * bulbSize * (style == .icicle ? 0.62 : style == .globe ? 0.8 : 1)

        if style == .icicle {
            layOutIcicles(notch: preview ? nil : notch)
            return
        }

        let L = bulbLength
        let inset = 0.3 * L
        var x0 = inset, y0 = inset, x1 = size.x - inset, y1 = size.y - inset
        if preview {
            // Only the top run shows: the rest of the loop is well out of view.
            x0 = -2 * L
            x1 = size.x + 2 * L
            y0 = 0.25 * L
            y1 = size.y * 4
        }
        let stringNotch = preview ? nil : notch

        // The outline the cord follows, clockwise on screen (y down).
        var corners: [SIMD2<Float>] = [SIMD2(x0, y0)]
        if let notch = stringNotch, notch.width > 0, notch.height > 0 {
            // Down one side of the notch, along under it, and back up the other side.
            let clearance = 0.45 * L
            let left = Float(notch.minX) - clearance, right = Float(notch.maxX) + clearance
            let bottom = Float(notch.maxY) + clearance
            if left > x0 + L, right < x1 - L {
                corners += [SIMD2(left, y0), SIMD2(left, bottom), SIMD2(right, bottom), SIMD2(right, y0)]
            }
        }
        corners += [SIMD2(x1, y0), SIMD2(x1, y1), SIMD2(x0, y1)]
        let perimeter = Perimeter(corners: corners, cornerRadius: 1.0 * L)

        // A multiple of the color count, so the colors stay in order where the string meets itself.
        let colorCount = colors.count
        let count = max(2, Int((perimeter.length / (1.5 * L * Float(colorCount))).rounded())) * colorCount
        let spacing = perimeter.length / Float(count)
        for i in 0..<count {
            let s = (Float(i) + 0.5) * spacing + Float.random(in: -0.08...0.08) * spacing
            let (point, inward) = perimeter.point(at: s)
            func rotated(_ tilt: Float) -> SIMD2<Float> {
                SIMD2(inward.x * cos(tilt) - inward.y * sin(tilt), inward.x * sin(tilt) + inward.y * cos(tilt))
            }
            // Bulbs point roughly inward, alternately tilted one way and the other…
            let tilt = (i % 2 == 0 ? 1 : -1) * Float.random(in: 0.2...0.6)
            var bulb = Bulb(socketBase: point, axis: rotated(tilt), colorIndex: i % colors.count)
            // …unless that would knock into a neighbour (at the corners): then the other way.
            let neighbours = [bulbs.last, i == count - 1 ? bulbs.first : nil].compactMap { $0 }
            if neighbours.contains(where: { simd_distance(lightCenter(of: $0), lightCenter(of: bulb)) < 1.0 * L }) {
                bulb.axis = rotated(-tilt * 0.5)
            }
            bulbs.append(bulb)
            sags.append(Float.random(in: -0.15...0.2))
        }
    }

    /// Icicle lights: a cord tacked along the top of the screen (dipping
    /// under the notch), with strands of different lengths hanging straight
    /// down from it, each a few bulbs long, pointing down.
    private mutating func layOutIcicles(notch: CGRect?) {
        let L = bulbLength
        let topY = 0.22 * L
        let spacing = 0.95 * L
        let step = 1.32 * L

        // The notch detour, if there's room for one.
        var detour: (left: Float, right: Float, bottom: Float)?
        if let notch, notch.width > 0, notch.height > 0 {
            let left = Float(notch.minX) - 0.4 * L, right = Float(notch.maxX) + 0.4 * L
            if left > 2 * L, right < size.x - 2 * L {
                detour = (left, right, Float(notch.maxY) + 0.3 * L)
            }
        }

        // Anchors the top cord runs through, left to right: corners of the detour, and strand tops.
        var anchors: [(point: SIMD2<Float>, isCorner: Bool)] = []
        var lengths: [Int] = []
        var x = 0.45 * L + Float.random(in: 0...0.3) * L
        var cornersAdded = false
        while x < size.x - 0.45 * L {
            if let d = detour, !cornersAdded, x > d.left - 0.55 * L {
                anchors.append((SIMD2(d.left, topY), true))
                anchors.append((SIMD2(d.left, d.bottom), true))
                x = d.left + 0.5 * L
                while x < d.right - 0.5 * L {
                    anchors.append((SIMD2(x, d.bottom), false))
                    x += spacing * Float.random(in: 0.9...1.1)
                }
                anchors.append((SIMD2(d.right, d.bottom), true))
                anchors.append((SIMD2(d.right, topY), true))
                cornersAdded = true
                x = d.right + 0.55 * L
                continue
            }
            anchors.append((SIMD2(x, topY), false))
            x += spacing * Float.random(in: 0.9...1.1)
        }

        // Strand lengths: mostly 1 to 5 bulbs, never the same twice in a row,
        // long ones less often — and now and then one that dips much lower
        // (6 to 9 bulbs), never two of those side by side.
        var previous = 0
        for anchor in anchors where !anchor.isCorner {
            var n = previous
            if previous < 6 && Float.random(in: 0..<1) < 0.16 {
                n = Int.random(in: 6...9)
            } else {
                while n == previous { n = [1, 2, 2, 3, 3, 4, 4, 5].randomElement()! }
            }
            lengths.append(n)
            previous = n
        }

        var strandIndex = 0
        for anchor in anchors where !anchor.isCorner {
            let first = bulbs.count
            let drift = Float.random(in: -0.08...0.08)
            for k in 0..<lengths[strandIndex] {
                let y = anchor.point.y + 0.3 * L + Float(k) * step
                let sway = drift * Float(k) * L + Float.random(in: -0.05...0.05) * L
                let tilt = Float.random(in: -0.14...0.14)
                bulbs.append(Bulb(socketBase: SIMD2(anchor.point.x + sway, y),
                                  axis: SIMD2(sin(tilt), cos(tilt)),
                                  colorIndex: Int.random(in: 0..<colors.count)))
            }
            strands.append((anchor.point, first..<bulbs.count))
            strandIndex += 1
        }

        // The top cord: scalloped slightly between strands, square around the notch.
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -0.2 * CGFloat(L), y: CGFloat(topY)))
        var last = SIMD2<Float>(-0.2 * L, topY)
        for anchor in anchors {
            let p = anchor.point
            if anchor.isCorner || abs(p.y - last.y) > 1 {
                path.addLine(to: cgPoint(p))
            } else {
                let mid = (last + p) / 2 + SIMD2(0, 0.12 * L)
                path.addQuadCurve(to: cgPoint(p), control: cgPoint(mid))
            }
            last = p
        }
        path.addQuadCurve(to: CGPoint(x: CGFloat(size.x + L), y: CGFloat(topY)),
                          control: cgPoint((last + SIMD2(size.x + L, topY)) / 2 + SIMD2(0, 0.12 * L)))
        topCord = path
    }

    // MARK: Cord and sockets

    /// Draws the cord and the sockets (everything that never lights up)
    /// into a premultiplied RGBA context the size of the screen.
    func drawString(in context: CGContext) {
        let L = CGFloat(bulbLength)
        context.saveGState()
        // Work in y-down pixel coordinates like everything else here.
        context.translateBy(x: 0, y: CGFloat(size.y))
        context.scaleBy(x: 1, y: -1)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let shadowColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.6)
        // Shadow offsets are in the unflipped space: negative y is down on screen.
        let shadowOffset = CGSize(width: 0.03 * L, height: -0.06 * L)

        // The cord: from each socket's base, loop outward and over to the next.
        let cord = CGMutablePath()
        if let topCord {
            // Icicles: the top cord, and each strand winding down past its bulbs.
            cord.addPath(topCord)
            for strand in strands {
                var from = strand.top
                cord.move(to: cgPoint(from))
                for (k, i) in strand.bulbs.enumerated() {
                    let to = bulbs[i].socketBase
                    let side: Float = (k % 2 == 0 ? 1 : -1) * 0.2 * bulbLength
                    let c1 = from + SIMD2(side, (to.y - from.y) * 0.35)
                    let c2 = to + SIMD2(side, -(to.y - from.y) * 0.35)
                    cord.addCurve(to: cgPoint(to), control1: cgPoint(c1), control2: cgPoint(c2))
                    // Carry on from beside this bulb's base.
                    from = to
                }
            }
        }
        for i in bulbs.indices where topCord == nil {
            let a = bulbs[i], b = bulbs[(i + 1) % bulbs.count]
            let span = b.socketBase - a.socketBase
            let along = simd_normalize(span)
            let reach = simd_length(span) * 0.3
            let outward = SIMD2(-along.y, along.x) * sags[i] * bulbLength
            let c1 = a.socketBase - a.axis * 0.35 * bulbLength + along * reach + outward
            let c2 = b.socketBase - b.axis * 0.35 * bulbLength - along * reach + outward
            if i == 0 { cord.move(to: cgPoint(a.socketBase)) }
            cord.addCurve(to: cgPoint(b.socketBase), control1: cgPoint(c1), control2: cgPoint(c2))
        }
        context.saveGState()
        context.setShadow(offset: shadowOffset, blur: 0.12 * L, color: shadowColor)
        context.addPath(cord)
        let white = whiteCord
        context.setStrokeColor(white ? CGColor(srgbRed: 0.80, green: 0.80, blue: 0.78, alpha: 1)
                                     : CGColor(srgbRed: 0.16, green: 0.30, blue: 0.26, alpha: 1))
        context.setLineWidth((topCord == nil ? 0.065 : 0.05) * L)
        context.strokePath()
        context.restoreGState()
        context.addPath(cord)
        context.setStrokeColor(white ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.7)
                                     : CGColor(srgbRed: 0.45, green: 0.62, blue: 0.56, alpha: 0.55))
        context.setLineWidth((topCord == nil ? 0.02 : 0.016) * L)
        context.strokePath()

        for bulb in bulbs {
            if style.isMini {
                drawMiniBase(bulb, in: context, shadowOffset: shadowOffset, shadowColor: shadowColor)
            } else {
                drawSocket(bulb, in: context, shadowOffset: shadowOffset, shadowColor: shadowColor)
            }
        }
        context.restoreGState()
    }

    /// A ribbed green plastic socket, from the cord to the glass, with a collar at the top.
    private func drawSocket(_ bulb: Bulb, in context: CGContext, shadowOffset: CGSize, shadowColor: CGColor) {
        let L = CGFloat(bulbLength)
        let length = CGFloat(socketLength)
        context.saveGState()
        context.translateBy(x: CGFloat(bulb.socketBase.x), y: CGFloat(bulb.socketBase.y))
        context.rotate(by: CGFloat(atan2(bulb.axis.y, bulb.axis.x)))

        // Local space: x runs from the cord (0) to the glass (length), y across.
        let body = CGMutablePath()
        body.move(to: CGPoint(x: -0.02 * L, y: -0.14 * L))
        body.addLine(to: CGPoint(x: length - 0.06 * L, y: -0.17 * L))
        body.addLine(to: CGPoint(x: length - 0.06 * L, y: 0.17 * L))
        body.addLine(to: CGPoint(x: -0.02 * L, y: 0.14 * L))
        body.closeSubpath()
        let collar = CGPath(roundedRect: CGRect(x: length - 0.08 * L, y: -0.2 * L, width: 0.1 * L, height: 0.4 * L),
                            cornerWidth: 0.025 * L, cornerHeight: 0.025 * L, transform: nil)

        // Shadow first, under both parts.
        context.saveGState()
        context.setShadow(offset: shadowOffset, blur: 0.14 * L, color: shadowColor)
        context.setFillColor(CGColor(srgbRed: 0.12, green: 0.25, blue: 0.21, alpha: 1))
        context.addPath(body)
        context.addPath(collar)
        context.fillPath()
        context.restoreGState()

        // Cylinder shading across the width; the highlight leans toward the top-left of the screen.
        // Local +y points along (-axis.y, axis.x) on screen; up-left is (-0.6, -0.8).
        let lightSide: CGFloat = (0.6 * bulb.axis.y - 0.8 * bulb.axis.x) > 0 ? 1 : -1
        let colors = [CGColor(srgbRed: 0.08, green: 0.18, blue: 0.15, alpha: 1),
                      CGColor(srgbRed: 0.22, green: 0.42, blue: 0.36, alpha: 1),
                      CGColor(srgbRed: 0.48, green: 0.68, blue: 0.60, alpha: 1),
                      CGColor(srgbRed: 0.20, green: 0.38, blue: 0.32, alpha: 1),
                      CGColor(srgbRed: 0.07, green: 0.15, blue: 0.13, alpha: 1)] as CFArray
        let locations: [CGFloat] = lightSide > 0 ? [0, 0.3, 0.62, 0.8, 1] : [0, 0.2, 0.38, 0.7, 1]
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) else {
            context.restoreGState()
            return
        }
        for part in [body, collar] {
            context.saveGState()
            context.addPath(part)
            context.clip()
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: -0.21 * L), end: CGPoint(x: 0, y: 0.21 * L), options: [])
            context.restoreGState()
        }

        // Ribs.
        context.setStrokeColor(CGColor(srgbRed: 0.05, green: 0.12, blue: 0.10, alpha: 0.7))
        context.setLineWidth(0.018 * L)
        for x in [0.07, 0.13, 0.19, 0.25] as [CGFloat] {
            let halfWidth = 0.14 * L + (0.03 * L) * x / 0.3
            context.move(to: CGPoint(x: x * L, y: -halfWidth))
            context.addLine(to: CGPoint(x: x * L, y: halfWidth))
        }
        context.strokePath()
        context.restoreGState()
    }

    /// A mini light's base: a squared-off block of matte plastic (green, or white for white minis),
    /// a narrower collar at the top holding the glass, and the cord going
    /// in at the bottom.
    private func drawMiniBase(_ bulb: Bulb, in context: CGContext, shadowOffset: CGSize, shadowColor: CGColor) {
        let L = CGFloat(bulbLength)
        let length = CGFloat(socketLength)
        context.saveGState()
        context.translateBy(x: CGFloat(bulb.socketBase.x), y: CGFloat(bulb.socketBase.y))
        context.rotate(by: CGFloat(atan2(bulb.axis.y, bulb.axis.x)))

        // Local space: x runs from the cord (0) to the glass (length), y across.
        let bodyEnd = length - 0.1 * L
        let body = CGPath(roundedRect: CGRect(x: -0.03 * L, y: -0.15 * L, width: bodyEnd + 0.03 * L, height: 0.3 * L),
                          cornerWidth: 0.035 * L, cornerHeight: 0.035 * L, transform: nil)
        let shoulder = CGMutablePath()
        shoulder.move(to: CGPoint(x: bodyEnd - 0.01 * L, y: -0.15 * L))
        shoulder.addQuadCurve(to: CGPoint(x: bodyEnd + 0.06 * L, y: -0.105 * L), control: CGPoint(x: bodyEnd + 0.04 * L, y: -0.15 * L))
        shoulder.addLine(to: CGPoint(x: length + 0.015 * L, y: -0.1 * L))
        shoulder.addQuadCurve(to: CGPoint(x: length + 0.015 * L, y: 0.1 * L), control: CGPoint(x: length + 0.04 * L, y: 0))
        shoulder.addLine(to: CGPoint(x: bodyEnd + 0.06 * L, y: 0.105 * L))
        shoulder.addQuadCurve(to: CGPoint(x: bodyEnd - 0.01 * L, y: 0.15 * L), control: CGPoint(x: bodyEnd + 0.04 * L, y: 0.15 * L))
        shoulder.closeSubpath()

        context.saveGState()
        context.setShadow(offset: shadowOffset, blur: 0.14 * L, color: shadowColor)
        let white = whiteCord
        context.setFillColor(white ? CGColor(gray: 0.7, alpha: 1) : CGColor(srgbRed: 0.12, green: 0.25, blue: 0.21, alpha: 1))
        context.addPath(body)
        context.addPath(shoulder)
        context.fillPath()
        context.restoreGState()

        // Matte plastic: soft shading across the width, flat faces with rounded edges.
        let lightSide: CGFloat = (0.6 * bulb.axis.y - 0.8 * bulb.axis.x) > 0 ? 1 : -1
        let colors = (white
            ? [CGColor(srgbRed: 0.55, green: 0.55, blue: 0.54, alpha: 1),
               CGColor(srgbRed: 0.84, green: 0.84, blue: 0.82, alpha: 1),
               CGColor(srgbRed: 0.97, green: 0.97, blue: 0.95, alpha: 1),
               CGColor(srgbRed: 0.88, green: 0.88, blue: 0.86, alpha: 1),
               CGColor(srgbRed: 0.56, green: 0.56, blue: 0.55, alpha: 1)]
            : [CGColor(srgbRed: 0.09, green: 0.19, blue: 0.16, alpha: 1),
               CGColor(srgbRed: 0.22, green: 0.40, blue: 0.34, alpha: 1),
               CGColor(srgbRed: 0.30, green: 0.50, blue: 0.43, alpha: 1),
               CGColor(srgbRed: 0.24, green: 0.43, blue: 0.36, alpha: 1),
               CGColor(srgbRed: 0.09, green: 0.18, blue: 0.15, alpha: 1)]) as CFArray
        let locations: [CGFloat] = lightSide > 0 ? [0, 0.16, 0.6, 0.86, 1] : [0, 0.14, 0.4, 0.84, 1]
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) else {
            context.restoreGState()
            return
        }
        for part in [body, shoulder as CGPath] {
            context.saveGState()
            context.addPath(part)
            context.clip()
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: -0.15 * L), end: CGPoint(x: 0, y: 0.15 * L), options: [])
            context.restoreGState()
        }

        // The step where the collar meets the block, and a faint mould seam.
        context.setStrokeColor(white ? CGColor(gray: 0.45, alpha: 0.5) : CGColor(srgbRed: 0.05, green: 0.12, blue: 0.10, alpha: 0.55))
        context.setLineWidth(0.012 * L)
        context.move(to: CGPoint(x: bodyEnd + 0.05 * L, y: -0.1 * L))
        context.addLine(to: CGPoint(x: bodyEnd + 0.05 * L, y: 0.1 * L))
        context.strokePath()
        if white {
            // The recessed panel moulded into the front of white bases.
            let panel = CGRect(x: 0.05 * L, y: -0.075 * L, width: (bodyEnd - 0.1 * L) * 0.55, height: 0.15 * L)
            context.setStrokeColor(CGColor(gray: 0.5, alpha: 0.45))
            context.setLineWidth(0.01 * L)
            context.stroke(panel)
        } else {
            context.setStrokeColor(CGColor(srgbRed: 0.45, green: 0.62, blue: 0.55, alpha: 0.25))
            context.setLineWidth(0.008 * L)
            context.move(to: CGPoint(x: 0.02 * L, y: 0.06 * L * lightSide))
            context.addLine(to: CGPoint(x: bodyEnd - 0.02 * L, y: 0.06 * L * lightSide))
            context.strokePath()
        }
        context.restoreGState()
    }

    private func cgPoint(_ p: SIMD2<Float>) -> CGPoint { CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)) }
}

/// A closed outline of axis-aligned edges with rounded corners, walked
/// clockwise on screen (y down), giving the point and inward-facing normal
/// at any distance along it. Handles inward (concave) corners too, which a
/// notch detour needs.
private struct Perimeter {
    private enum Segment {
        case line(from: SIMD2<Float>, to: SIMD2<Float>, inward: SIMD2<Float>)
        /// A turn from direction `d1` to `d2` around `center`, starting at `start`.
        case arc(center: SIMD2<Float>, start: SIMD2<Float>, inward: SIMD2<Float>, turn: Float)
    }

    private let segments: [Segment]
    private let lengths: [Float]
    let length: Float

    init(corners: [SIMD2<Float>], cornerRadius: Float) {
        let n = corners.count
        func direction(_ i: Int) -> SIMD2<Float> { simd_normalize(corners[(i + 1) % n] - corners[i]) }
        func edgeLength(_ i: Int) -> Float { simd_distance(corners[(i + 1) % n], corners[i]) }
        func inward(_ d: SIMD2<Float>) -> SIMD2<Float> { SIMD2(-d.y, d.x) }
        // Each corner's radius is limited so neighbouring fillets never overlap.
        let radii = (0..<n).map { i in min(cornerRadius, edgeLength((i + n - 1) % n) / 2, edgeLength(i) / 2) }

        var segments: [Segment] = []
        var lengths: [Float] = []
        for i in 0..<n {
            let d = direction(i)
            let next = (i + 1) % n
            let from = corners[i] + d * radii[i]
            let to = corners[next] - d * radii[next]
            segments.append(.line(from: from, to: to, inward: inward(d)))
            lengths.append(simd_distance(from, to))

            let d2 = direction(next)
            let r = radii[next]
            let turn: Float = (d.x * d2.y - d.y * d2.x) > 0 ? .pi / 2 : -.pi / 2
            segments.append(.arc(center: corners[next] - d * r + d2 * r, start: to, inward: inward(d), turn: turn))
            lengths.append(r * .pi / 2)
        }
        self.segments = segments
        self.lengths = lengths
        length = lengths.reduce(0, +)
    }

    func point(at distance: Float) -> (SIMD2<Float>, SIMD2<Float>) {
        var s = distance.truncatingRemainder(dividingBy: length)
        if s < 0 { s += length }
        for (index, (segment, segmentLength)) in zip(segments, lengths).enumerated() {
            if s <= segmentLength || index == segments.count - 1 {
                let f = segmentLength > 0 ? min(s / segmentLength, 1) : 0
                switch segment {
                case let .line(a, b, inward):
                    return (a + (b - a) * f, inward)
                case let .arc(center, start, inward, turn):
                    let angle = turn * f
                    func rotate(_ v: SIMD2<Float>) -> SIMD2<Float> {
                        SIMD2(v.x * cos(angle) - v.y * sin(angle), v.x * sin(angle) + v.y * cos(angle))
                    }
                    return (center + rotate(start - center), rotate(inward))
                }
            }
            s -= segmentLength
        }
        return (SIMD2(0, 0), SIMD2(0, 1))
    }
}
