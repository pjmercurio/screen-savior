import Foundation
import CoreGraphics

/// Turns a `WaterSurface`'s height field and gradient into a small RGB
/// image every frame: R/G encode the refracted UV displacement (the same
/// Snell's-law calculation the original LotsaWater did per-vertex), B
/// encodes a simple slope-based shade. `WaterRefractionKernel` reads this
/// map to warp and tint the full-resolution screenshot.
///
/// Built at the simulation's own coarse grid resolution and smoothly
/// upsampled (via Core Image's default bilinear sampling once it's wrapped
/// in a scaled `CIImage`) — mirroring how the original interpolated its
/// coarse vertex mesh across the full screen in hardware.
enum WaterFieldMapBuilder {

    private static let refractiveIndex: Float = 1.333
    private static let colorIntensity: Float = 3.0

    /// Both the typical scale of the refraction offset *and* the hard
    /// ceiling it can never cross — see how it's used below via `tanh`.
    /// The ported Snell's-law formula, taken at face value and converted
    /// straight to today's (often Retina, so much higher-resolution-in-
    /// pixels-than-the-original-ever-ran-at) screen, can produce pixel
    /// displacements well into the hundreds for a typical ripple, which
    /// both looks wrong and — near screen edges — pushes the sample
    /// position clean off the screenshot, hitting Core Image's
    /// edge-clamped sampling and painting a solid band of whatever color
    /// sits at that edge.
    static let maxPixelOffset: Float = 70

    static func build(surface: WaterSurface, waterW: Float, waterH: Float, waterDepth: Float,
                       pixelWidth: Float, pixelHeight: Float) -> CGImage? {
        let w = surface.w
        let h = surface.h
        var pixels = [UInt8](repeating: 0, count: w * h * 4)

        surface.z.withUnsafeBufferPointer { zBuf in
            surface.gradX.withUnsafeBufferPointer { gxBuf in
                surface.gradY.withUnsafeBufferPointer { gyBuf in
                    pixels.withUnsafeMutableBufferPointer { out in
                        for i in 0..<(w * h) {
                            let dx = gxBuf[i]
                            let dy = gyBuf[i]

                            let d = zBuf[i] + waterDepth
                            let nAbs2 = dx * dx + dy * dy + 1
                            let cosA = 1 / sqrt(nAbs2)
                            let sinA = sqrt(max(0, 1 - cosA * cosA))
                            let sinB = sinA / refractiveIndex
                            let cosB = sqrt(max(0, 1 - sinB * sinB))
                            let sinAB = sinA * cosB - cosA * sinB

                            let r = sqrt(dx * dx + dy * dy)

                            var rawOffsetX: Float = 0
                            var rawOffsetY: Float = 0
                            if r > 0.000001 {
                                rawOffsetX = -dx / r * sinAB * d / waterW * pixelWidth
                                rawOffsetY = -dy / r * sinAB * d / waterH * pixelHeight
                            }

                            // Soft-saturate rather than hard-clamp: for
                            // |raw| well under maxPixelOffset, tanh(x) ≈ x,
                            // so Depth still visibly changes the ripple
                            // across its normal range — it only flattens
                            // out approaching maxPixelOffset, which it can
                            // now mathematically never reach or exceed.
                            let offsetXPixels = maxPixelOffset * tanh(rawOffsetX / maxPixelOffset)
                            let offsetYPixels = maxPixelOffset * tanh(rawOffsetY / maxPixelOffset)

                            let encodedR = min(max(offsetXPixels / maxPixelOffset * 0.5 + 0.5, 0), 1)
                            let encodedG = min(max(offsetYPixels / maxPixelOffset * 0.5 + 0.5, 0), 1)
                            let shade = min(max(-(dx + dy) * colorIntensity + 1, 0), 1)

                            let base = i * 4
                            // Rounded so zero offset encodes as exactly 128,
                            // the kernel's neutral value.
                            out[base] = UInt8((encodedR * 255).rounded())
                            out[base + 1] = UInt8((encodedG * 255).rounded())
                            out[base + 2] = UInt8((shade * 255).rounded())
                            out[base + 3] = 255
                        }
                    }
                }
            }
        }

        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: w, height: h,
                        bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
