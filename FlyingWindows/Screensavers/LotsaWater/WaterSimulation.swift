import Foundation

/// A direct Swift port of the original LotsaWater screensaver's `Water.c` —
/// a 2D wave-equation solver via Fourier mode synthesis (a superposition of
/// `cos(pπx/lx)cos(qπy/ly)` standing waves, each with its own oscillating
/// or decaying amplitude, following the damped-wave dispersion relation).
/// Formulas and constants are kept identical to the original; only the
/// surrounding rendering technique (OpenGL → Core Image) differs.

/// The set of modal coefficients (apq, bpq) that fully describes a wave
/// state at a point in time — either the surface's running state, or a
/// single drip impulse about to be superimposed onto it.
private struct WaterModeState {
    var apq: [Float]
    var bpq: [Float]

    init(maxP: Int, maxQ: Int) {
        apq = [Float](repeating: 0, count: maxP * maxQ)
        bpq = [Float](repeating: 0, count: maxP * maxQ)
    }
}

final class WaterSurface {
    let w: Int
    let h: Int
    let maxP: Int
    let maxQ: Int
    let v: Float
    let b: Float
    let lx: Float
    let ly: Float

    /// Height field and its (x, y) gradient at every grid cell, row-major
    /// (index = y * w + x) — refreshed by `calculateSurface(atTime:)`.
    /// The gradient's implicit z-component is always 1, as in the original.
    private(set) var z: [Float]
    private(set) var gradX: [Float]
    private(set) var gradY: [Float]

    private var t0: Float = 0
    private var state: WaterModeState

    /// Per-mode dispersion frequency (negative for evanescent/overdamped
    /// modes, which decay exponentially instead of oscillating).
    private let wpq: [Float]
    private var ampl: [Float]

    // Precomputed per-axis basis tables, flattened as [axisIndex * maxMode + mode].
    private let sinPX: [Float]
    private let cosPX: [Float]
    private let sinQY: [Float]
    private let cosQY: [Float]

    init(w: Int, h: Int, maxP: Int, maxQ: Int, v: Float, b: Float, lx: Float, ly: Float) {
        self.w = w
        self.h = h
        self.maxP = maxP
        self.maxQ = maxQ
        self.v = v
        self.b = b
        self.lx = lx
        self.ly = ly

        state = WaterModeState(maxP: maxP, maxQ: maxQ)
        z = [Float](repeating: 0, count: w * h)
        gradX = [Float](repeating: 0, count: w * h)
        gradY = [Float](repeating: 0, count: w * h)
        ampl = [Float](repeating: 0, count: maxP * maxQ)

        let pi = Float.pi

        var wpqTable = [Float](repeating: 0, count: maxP * maxQ)
        var i = 0
        for q in 0..<maxQ {
            for p in 0..<maxP {
                let discr = Float(p * p) / (lx * lx) + Float(q * q) / (ly * ly) - b * b * v * v / (4 * pi * pi)
                wpqTable[i] = discr > 0 ? v * pi * sqrt(discr) : -v * pi * sqrt(-discr)
                i += 1
            }
        }
        wpq = wpqTable

        var sinPXTable = [Float](repeating: 0, count: w * maxP)
        var cosPXTable = [Float](repeating: 0, count: w * maxP)
        i = 0
        for x in 0..<w {
            for p in 0..<maxP {
                let theta = Float(p) * pi * Float(x) / Float(w - 1)
                sinPXTable[i] = Float(p) * pi / lx * sin(theta)
                cosPXTable[i] = cos(theta)
                i += 1
            }
        }
        sinPX = sinPXTable
        cosPX = cosPXTable

        var sinQYTable = [Float](repeating: 0, count: h * maxQ)
        var cosQYTable = [Float](repeating: 0, count: h * maxQ)
        i = 0
        for y in 0..<h {
            for q in 0..<maxQ {
                let theta = Float(q) * pi * Float(y) / Float(h - 1)
                sinQYTable[i] = Float(q) * pi / ly * sin(theta)
                cosQYTable[i] = cos(theta)
                i += 1
            }
        }
        sinQY = sinQYTable
        cosQY = cosQYTable
    }

    /// Adds a single water-drop impact at `(x0, y0)` (in the surface's own
    /// `lx`/`ly` physical units) at time `t`. Two superimposed drips of
    /// opposite sign and different radius — matching the original — give
    /// the classic dip-then-rise ripple shape of a real droplet.
    func addDrip(x0: Float, y0: Float, atTime t: Float) {
        addState(dripState(x0: x0, y0: y0, d: 0.14, amplitude: -0.01), atTime: t)
        addState(dripState(x0: x0, y0: y0, d: 0.07, amplitude: 0.01), atTime: t)
    }

    private func dripState(x0: Float, y0: Float, d: Float, amplitude: Float) -> WaterModeState {
        var drip = WaterModeState(maxP: maxP, maxQ: maxQ)
        let pi = Float.pi

        var i = 0
        for q in 0..<maxQ {
            for p in 0..<maxP {
                let pf = Float(p)
                let qf = Float(q)
                var value = amplitude * 4.0 / (wpq[i] * lx * ly) *
                    cos(pf * pi * x0 / lx) * cos(qf * pi * y0 / ly) *
                    exp(-pi * pi * d * d * (pf * pf / (lx * lx) + qf * qf / (ly * ly)) / 4.0)

                if p == 0 { value /= 2 }
                if q == 0 { value /= 2 }

                drip.bpq[i] = value
                i += 1
            }
        }

        return drip
    }

    /// Rotates the running state to time `t`, applying the decay every
    /// mode has accumulated since it was last rebased, then superimposes
    /// `other` on top and rebases to `t`.
    private func addState(_ other: WaterModeState, atTime t: Float) {
        let decay = exp(-v * v * b * (t - t0) / 2)
        let dt = t - t0

        for i in 0..<(maxP * maxQ) {
            let napq: Float
            let nbpq: Float

            if wpq[i] > 0 {
                napq = state.apq[i] * cos(wpq[i] * dt) + state.bpq[i] * sin(wpq[i] * dt)
                nbpq = -state.apq[i] * sin(wpq[i] * dt) + state.bpq[i] * cos(wpq[i] * dt)
            } else {
                napq = state.apq[i] * exp(wpq[i] * dt)
                nbpq = 0
            }

            state.apq[i] = napq * decay + other.apq[i]
            state.bpq[i] = nbpq * decay + other.bpq[i]
        }

        t0 = t
    }

    /// Recomputes the height field and gradient for every grid cell at
    /// time `t`. This is the hot path — `O(w·h·maxP·maxQ)` — so the inner
    /// loop uses raw pointers to avoid Swift's array bounds-checking
    /// overhead, matching the original C's pointer-marching structure.
    func calculateSurface(atTime t: Float) {
        let dt = t - t0
        let decay = exp(-v * v * b * dt / 2)

        for i in 0..<(maxP * maxQ) {
            if wpq[i] >= 0 {
                ampl[i] = (state.apq[i] * cos(wpq[i] * dt) + state.bpq[i] * sin(wpq[i] * dt)) * decay
            } else {
                ampl[i] = state.apq[i] * exp(wpq[i] * dt)
            }
        }

        ampl.withUnsafeBufferPointer { amplBuf in
            sinPX.withUnsafeBufferPointer { sinPXBuf in
                cosPX.withUnsafeBufferPointer { cosPXBuf in
                    sinQY.withUnsafeBufferPointer { sinQYBuf in
                        cosQY.withUnsafeBufferPointer { cosQYBuf in
                            z.withUnsafeMutableBufferPointer { zBuf in
                                gradX.withUnsafeMutableBufferPointer { gradXBuf in
                                    gradY.withUnsafeMutableBufferPointer { gradYBuf in
                                        accumulateSurface(amplBuf: amplBuf, sinPXBuf: sinPXBuf, cosPXBuf: cosPXBuf,
                                                           sinQYBuf: sinQYBuf, cosQYBuf: cosQYBuf,
                                                           zBuf: zBuf, gradXBuf: gradXBuf, gradYBuf: gradYBuf)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func accumulateSurface(amplBuf: UnsafeBufferPointer<Float>, sinPXBuf: UnsafeBufferPointer<Float>, cosPXBuf: UnsafeBufferPointer<Float>,
                                    sinQYBuf: UnsafeBufferPointer<Float>, cosQYBuf: UnsafeBufferPointer<Float>,
                                    zBuf: UnsafeMutableBufferPointer<Float>, gradXBuf: UnsafeMutableBufferPointer<Float>, gradYBuf: UnsafeMutableBufferPointer<Float>) {
        var i = 0
        for y in 0..<h {
            let sinQYRow = sinQYBuf.baseAddress! + y * maxQ
            let cosQYRow = cosQYBuf.baseAddress! + y * maxQ

            for x in 0..<w {
                let sinPXRowStart = sinPXBuf.baseAddress! + x * maxP
                let cosPXRowStart = cosPXBuf.baseAddress! + x * maxP

                var zCurr: Float = 0
                var ndzdx: Float = 0
                var ndzdy: Float = 0

                for q in 0..<maxQ {
                    var ampCos: Float = 0
                    var ampSin: Float = 0
                    let amplRow = amplBuf.baseAddress! + q * maxP

                    for p in 0..<maxP {
                        let a = amplRow[p]
                        ampSin += a * sinPXRowStart[p]
                        ampCos += a * cosPXRowStart[p]
                    }

                    ndzdx += ampSin * cosQYRow[q]
                    ndzdy += ampCos * sinQYRow[q]
                    zCurr += ampCos * cosQYRow[q]
                }

                zBuf[i] = zCurr
                gradXBuf[i] = ndzdx
                gradYBuf[i] = ndzdy
                i += 1
            }
        }
    }
}
