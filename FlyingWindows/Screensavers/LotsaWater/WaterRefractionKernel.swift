import Foundation
import CoreImage

/// The custom Core Image kernel that does the actual "underwater" look:
/// for every destination pixel, it reads the field map built by
/// `WaterFieldMapBuilder` (R/G = encoded refraction displacement, B =
/// shade) and uses it to both displace where it samples the screenshot
/// and tint the result — refraction and shading in a single pass.
///
/// This has to be a general `CIKernel` (not `CIWarpKernel`): the Core
/// Image kernel compiler rejects any kernel that reads a `sampler` unless
/// it returns `vec4`/`half4`, which rules out `CIWarpKernel`'s `vec2`
/// return for a kernel that also needs to read the field map itself.
enum WaterRefractionKernel {

    private static let kernel: CIKernel? = {
        let source = """
        kernel vec4 waterRefract(sampler image, sampler fieldMap, float maxPixelOffset, vec2 imageSize)
        {
            vec4 field = sample(fieldMap, samplerCoord(fieldMap));
            // 128/255 is the encoded "no offset" value (see WaterFieldMapBuilder).
            vec2 offset = (field.rg - vec2(128.0 / 255.0)) * 2.0 * maxPixelOffset;
            vec2 samplePos = destCoord() + offset;

            // Keep the sample on the screenshot so edges never smear.
            float clampedX = clamp(samplePos.x, 1.0, imageSize.x - 1.0);
            float clampedY = clamp(samplePos.y, 1.0, imageSize.y - 1.0);
            samplePos = vec2(clampedX, clampedY);

            vec4 c = sample(image, samplerTransform(image, samplePos));
            return vec4(c.rgb * field.b, c.a);
        }
        """
        do {
            return try CIKernel(source: source)
        } catch {
            NSLog("LotsaWater: failed to compile water refraction kernel: \(error)")
            return nil
        }
    }()

    /// Returns `image` refracted and shaded by `fieldMap`. `fieldMap` must
    /// cover `image`'s extent and be tagged with no color space (see
    /// `LotsaWaterOverlayView.render`) so its encoded values reach the
    /// kernel unaltered.
    ///
    /// Deliberately invoked directly (not wrapped as a `CIFilter` run via
    /// `CALayer.filters`) — confirmed by several long-standing Apple
    /// Developer Forum reports that custom `CIFilter`/`CIKernel`-backed
    /// filters silently never have their `outputImage` called when used
    /// as a layer filter on macOS; only Apple's own built-in filters
    /// (e.g. Bulge's `CIBumpDistortion`) actually run there.
    static func apply(to image: CIImage, fieldMap: CIImage, maxPixelOffset: CGFloat) -> CIImage {
        guard let kernel else { return image }

        let imageSize = CIVector(x: image.extent.width, y: image.extent.height)
        let output = kernel.apply(
            extent: image.extent,
            roiCallback: { _, _ in image.extent },
            arguments: [image, fieldMap, maxPixelOffset, imageSize]
        )
        return output ?? image
    }
}
