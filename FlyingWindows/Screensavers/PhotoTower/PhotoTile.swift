import Cocoa
import QuartzCore

/// A single photo tile: a lightweight 3D physics body plus the CALayer used
/// to render it. It has two modes:
///
/// - **Free flight**: tumbles and drifts around the screen, bouncing softly
///   off the edges — the "Fenêtres Volantes" flair.
/// - **Assembling / assembled**: eases toward a slot on the building's
///   surface (given in the building's own local coordinates) and holds
///   there, riding along as the whole building slowly turns.
///
/// Position is expressed directly as the layer's transform translation;
/// the layer's own `position` stays pinned at screen center and
/// `anchorPoint` at center, so the transform alone fully determines
/// placement and rotation.
///
/// `position` deliberately isn't `.zero`: the perspective divide (`m34`)
/// in `syncLayer` is baked into the same transform as the translation, so
/// whatever point maps to `position` acts as its vanishing point — a tile
/// at any nonzero `z` has its *entire* world position scaled toward or
/// away from that point, not just its own on-screen size. Anchoring it at
/// screen center keeps that scaling radially symmetric around the middle
/// of the screen; anchoring at `.zero` (the bottom-left corner, in this
/// view's un-flipped coordinate space) would instead pull every tile's
/// position toward or away from that corner — barely visible for chaotic
/// free-flying tiles, but a glaring off-center wobble for an assembled
/// shape sitting at a shared depth.
final class PhotoTile {

    struct LocalTarget {
        var x: CGFloat
        var y: CGFloat
        var z: CGFloat
        var facingY: CGFloat
    }

    let layer: CALayer
    let size: CGSize
    private let screenCenter: CGPoint

    // Free-flight physics state.
    var x: CGFloat
    var y: CGFloat
    var z: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var vz: CGFloat
    var rotX: CGFloat
    var rotY: CGFloat
    var rotZ: CGFloat
    var spinX: CGFloat
    var spinY: CGFloat
    var spinZ: CGFloat

    // Assembly state.
    private(set) var localTarget: LocalTarget?
    private var timeSinceTargetAssigned: CGFloat = 0
    private var assemblyDelay: CGFloat = 0
    private let bobPhase = CGFloat.random(in: 0...(2 * .pi))

    /// Once set, `stepFreeFly` stops bouncing this tile off the screen
    /// edges and just lets it sail straight past them — used for the
    /// wake-up scatter, where tiles should fully exit the frame instead of
    /// bouncing back in and looking like they got cut off partway through.
    private(set) var isExiting = false

    init(bounds: CGRect, size: CGSize, image: CGImage?, colors: (NSColor, NSColor)) {
        self.size = size
        self.screenCenter = CGPoint(x: bounds.midX, y: bounds.midY)
        self.layer = PhotoTile.makeLayer(size: size, image: image, colors: colors)

        let insetX = size.width * 0.5
        let insetY = size.height * 0.5
        x = CGFloat.random(in: (bounds.minX + insetX)...(max(bounds.maxX - insetX, bounds.minX + insetX + 1)))
        y = CGFloat.random(in: (bounds.minY + insetY)...(max(bounds.maxY - insetY, bounds.minY + insetY + 1)))
        z = CGFloat.random(in: -400...200)

        let speed: CGFloat = 26
        vx = CGFloat.random(in: -speed...speed)
        vy = CGFloat.random(in: -speed...speed)
        vz = CGFloat.random(in: -speed * 0.4...speed * 0.4)

        rotX = CGFloat.random(in: 0...(2 * .pi))
        rotY = CGFloat.random(in: 0...(2 * .pi))
        rotZ = CGFloat.random(in: -0.15...0.15)

        spinX = CGFloat.random(in: -0.5...0.5)
        spinY = CGFloat.random(in: 0.25...0.9) * (Bool.random() ? 1 : -1)
        spinZ = CGFloat.random(in: -0.08...0.08)

        layer.position = screenCenter
    }

    /// Assigns (or clears) the slot this tile should assemble into.
    /// Passing `nil` releases it back to free flight; `kick` gives it an
    /// outward push so it visibly peels away from the building rather than
    /// just hanging there with zero velocity.
    func setTarget(_ target: LocalTarget?, kick: (CGFloat, CGFloat, CGFloat) = (0, 0, 0)) {
        localTarget = target
        timeSinceTargetAssigned = 0
        assemblyDelay = CGFloat.random(in: 0...2.2)
        if target == nil {
            vx += kick.0
            vy += kick.1
            vz += kick.2
        }
    }

    /// Stops this tile from bouncing off the screen edges — see
    /// `isExiting`. One-way: nothing currently clears it, since a tile
    /// only ever needs this once, right before the show ends.
    func beginExiting() {
        isExiting = true
    }

    func step(dt: CGFloat, bounds: CGRect, speedMultiplier: CGFloat,
              buildingYaw: CGFloat, buildingCenter: (CGFloat, CGFloat, CGFloat)) {
        if let target = localTarget {
            timeSinceTargetAssigned += dt
            if timeSinceTargetAssigned >= assemblyDelay {
                stepAssembling(dt: dt, speedMultiplier: speedMultiplier, target: target,
                                buildingYaw: buildingYaw, buildingCenter: buildingCenter)
                return
            }
        }
        stepFreeFly(dt: dt, bounds: bounds, speedMultiplier: speedMultiplier)
    }

    private func stepAssembling(dt: CGFloat, speedMultiplier: CGFloat, target: LocalTarget,
                                 buildingYaw: CGFloat, buildingCenter: (CGFloat, CGFloat, CGFloat)) {
        let cosY = cos(buildingYaw)
        let sinY = sin(buildingYaw)
        let wx = target.x * cosY + target.z * sinY + buildingCenter.0
        let wz = -target.x * sinY + target.z * cosY + buildingCenter.2
        let wy = target.y + buildingCenter.1

        let rate = min(1, dt * 1.4 * max(speedMultiplier, 0.4))
        var dx = (wx - x) * rate
        var dy = (wy - y) * rate
        var dz = (wz - z) * rate

        // A tile can start this frame far from its target — a big shape,
        // or an assembly delay that just elapsed mid-flight — and the
        // rate above alone would let it leap most of that distance in a
        // single frame. Cap the step to a steady cruise speed instead, so
        // it flies in smoothly and only eases into the exponential
        // slow-down once it's actually close.
        let maxStep = 260 * dt * max(speedMultiplier, 0.4)
        let stepMagnitude = sqrt(dx * dx + dy * dy + dz * dz)
        if stepMagnitude > maxStep, stepMagnitude > 0 {
            let scale = maxStep / stepMagnitude
            dx *= scale
            dy *= scale
            dz *= scale
        }

        x += dx
        y += dy
        z += dz

        let desiredRotY = target.facingY + buildingYaw
        rotY += PhotoTile.shortestAngleDelta(from: rotY, to: desiredRotY) * rate
        rotX += (0 - rotX) * rate
        rotZ += (0 - rotZ) * rate

        // Small idle shimmer once basically in place, so the tower doesn't
        // feel frozen. Amplitude is tiny so the silhouette stays clean.
        let remaining = abs(wx - x) + abs(wy - y) + abs(wz - z)
        let settled = 1 - min(1, remaining / 40)
        if settled > 0.6 {
            let t = CACurrentMediaTime()
            z += CGFloat(sin(t * 0.8 + Double(bobPhase))) * 0.6 * settled
        }
    }

    private func stepFreeFly(dt: CGFloat, bounds: CGRect, speedMultiplier: CGFloat) {
        // An exiting tile always moves at full speed, ignoring whatever
        // Speed the user picked for the ongoing show — the wake scatter
        // should read as quick and decisive every time, in about a second,
        // not stretch out under a slow-motion setting meant for the show's
        // own pacing.
        let effectiveSpeed = isExiting ? 1 : speedMultiplier
        x += vx * dt * effectiveSpeed
        y += vy * dt * effectiveSpeed
        z += vz * dt * effectiveSpeed

        rotX += spinX * dt * effectiveSpeed
        rotY += spinY * dt * effectiveSpeed
        rotZ += spinZ * dt * effectiveSpeed

        guard !isExiting else { return }

        let marginX = size.width / 2
        let marginY = size.height / 2

        if x < bounds.minX - marginX {
            x = bounds.minX - marginX
            vx = abs(vx)
        } else if x > bounds.maxX + marginX {
            x = bounds.maxX + marginX
            vx = -abs(vx)
        }

        if y < bounds.minY - marginY {
            y = bounds.minY - marginY
            vy = abs(vy)
        } else if y > bounds.maxY + marginY {
            y = bounds.maxY + marginY
            vy = -abs(vy)
        }

        // Wide enough to comfortably hold the deepest/nearest point of any
        // assembled shape (the building sits at buildingCenter.z, ± each
        // shape's own extent) — otherwise a tile released from a wide
        // shape via `setTarget(nil, kick:)` would immediately get snapped
        // back by this same bounce the very next frame.
        if z < -520 {
            z = -520
            vz = abs(vz)
        } else if z > 800 {
            z = 800
            vz = -abs(vz)
        }
    }

    func syncLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        var t = CATransform3DIdentity
        t.m34 = -1.0 / 900.0
        t = CATransform3DTranslate(t, x - screenCenter.x, y - screenCenter.y, z)
        t = CATransform3DRotate(t, rotX, 1, 0, 0)
        t = CATransform3DRotate(t, rotY, 0, 1, 0)
        t = CATransform3DRotate(t, rotZ, 0, 0, 1)
        layer.transform = t

        CATransaction.commit()
    }

    private static func shortestAngleDelta(from a: CGFloat, to b: CGFloat) -> CGFloat {
        var delta = (b - a).truncatingRemainder(dividingBy: 2 * .pi)
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        return delta
    }

    // MARK: Layer construction

    static func makeLayer(size: CGSize, image: CGImage?, colors: (NSColor, NSColor)) -> CALayer {
        let container = CALayer()
        container.bounds = CGRect(origin: .zero, size: size)
        container.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        container.cornerRadius = size.width * 0.06
        container.masksToBounds = true
        container.borderWidth = 1
        container.borderColor = NSColor.white.withAlphaComponent(0.35).cgColor

        if let image = image {
            container.contents = image
            container.contentsGravity = .resizeAspectFill
        } else {
            let gradient = CAGradientLayer()
            gradient.frame = container.bounds
            gradient.colors = [colors.0.cgColor, colors.1.cgColor]
            gradient.startPoint = CGPoint(x: 0, y: 1)
            gradient.endPoint = CGPoint(x: 1, y: 0)
            container.addSublayer(gradient)
        }

        return container
    }
}
