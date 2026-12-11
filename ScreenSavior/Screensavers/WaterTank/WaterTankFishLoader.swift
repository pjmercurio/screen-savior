import Foundation
import ModelIO
import MetalKit
import simd

/// Loads the user's own fish from the Water Tank Fish folder: every .usdz,
/// .usd, .usda, .usdc or .obj file there (OBJ materials and textures are
/// read from beside it) becomes one species.
///
/// A model should face +x (nose toward +x, back up +y). One whose longest
/// side runs along z is turned so +z becomes the nose, the usual "forward"
/// for USDZ. Any size works: every model is scaled to the same length.
/// The file name sets how it swims, if it ends in tags like
/// "Shark [size 2.5] [speed 0.6].usdz": size is its length relative to a
/// typical fish (1), speed its cruising speed relative to a typical fish.
enum WaterTankFishLoader {

    static let extensions: Set<String> = ["usdz", "usd", "usda", "usdc", "obj"]

    static func species(in folder: URL, renderer: WaterTankMeshFishRenderer) -> [WaterTankFishSpecies] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles])) ?? []
        return files
            .filter { extensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { url in
                let (name, size, speed) = parse(url.deletingPathExtension().lastPathComponent)
                var motion = WaterTankMeshSpecies.Motion()
                motion.length = 1.4 * size
                motion.cruise = 0.85 * speed * (0.75 + 0.25 * size)
                motion.turnRate = 0.9 / max(0.6, sqrt(size))
                motion.beat = 2.2 / max(0.5, sqrt(size))
                return WaterTankMeshSpecies(name: name, motion: motion, renderer: renderer) {
                    load(url, renderer: renderer)
                }
            }
    }

    /// "Shark [size 2.5] [speed 0.6]" → ("Shark", 2.5, 0.6).
    static func parse(_ stem: String) -> (name: String, size: Float, speed: Float) {
        var name = stem, size: Float = 1, speed: Float = 1
        let pattern = try? NSRegularExpression(pattern: #"\[\s*(size|speed)\s+([0-9]*\.?[0-9]+)\s*\]"#, options: [.caseInsensitive])
        let range = NSRange(stem.startIndex..., in: stem)
        pattern?.matches(in: stem, range: range).forEach { match in
            guard let key = Range(match.range(at: 1), in: stem), let value = Range(match.range(at: 2), in: stem),
                  let number = Float(stem[value]) else { return }
            if stem[key].lowercased() == "size" { size = max(0.2, min(5, number)) } else { speed = max(0.1, min(4, number)) }
        }
        if let pattern {
            name = pattern.stringByReplacingMatches(in: stem, range: range, withTemplate: "")
                .trimmingCharacters(in: .whitespaces)
        }
        return (name.isEmpty ? stem : name, size, speed)
    }

    // MARK: Loading

    static func load(_ url: URL, renderer: WaterTankMeshFishRenderer) -> WaterTankMeshModel? {
        let allocator = MTKMeshBufferAllocator(device: renderer.device)
        let asset = MDLAsset(url: url, vertexDescriptor: nil, bufferAllocator: allocator)
        asset.loadTextures()

        var vertices: [WaterTankMeshVertex] = []
        var parts: [(indices: [UInt32], texture: MTLTexture?, color: SIMD4<Float>)] = []
        var hadNormals = true

        for mdlMesh in asset.childObjects(of: MDLMesh.self).compactMap({ $0 as? MDLMesh }) {
            let transform = worldTransform(of: mdlMesh)
            let normalMatrix = simd_transpose(simd_inverse(simd_float3x3(
                SIMD3(transform.columns.0.x, transform.columns.0.y, transform.columns.0.z),
                SIMD3(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z),
                SIMD3(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z))))

            if mdlMesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeNormal, as: .float3) == nil {
                mdlMesh.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0.6)
                hadNormals = false
            }
            guard let positions = mdlMesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3) else {
                continue
            }
            let normals = mdlMesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeNormal, as: .float3)
            let uvs = mdlMesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeTextureCoordinate, as: .float2)

            let base = UInt32(vertices.count)
            for i in 0..<mdlMesh.vertexCount {
                let p = read3(positions, i)
                let world = transform * SIMD4(p, 1)
                var n = normals.map { read3($0, i) } ?? SIMD3(0, 1, 0)
                n = simd_length(normalMatrix * n) > 1e-9 ? simd_normalize(normalMatrix * n) : SIMD3(0, 1, 0)
                let uv = uvs.map { read2($0, i) } ?? .zero
                // Model IO's texture coordinates start at the bottom; the textures load top first.
                vertices.append(WaterTankMeshVertex(position: SIMD3(world.x, world.y, world.z), normal: n,
                                                    uv: SIMD2(uv.x, 1 - uv.y)))
            }

            for case let submesh as MDLSubmesh in mdlMesh.submeshes ?? [] {
                guard let indices = indices(of: submesh, offset: base), !indices.isEmpty else { continue }
                let (texture, color) = skin(of: submesh.material, renderer: renderer)
                parts.append((indices, texture, color))
            }
        }
        guard !vertices.isEmpty, !parts.isEmpty else {
            NSLog("Water Tank: no meshes in \(url.lastPathComponent)")
            return nil
        }
        if !hadNormals {
            WaterTankBuiltInFish.smoothNormals(&vertices, indices: parts.flatMap(\.indices))
        }
        orient(&vertices)
        WaterTankMeshModel.normalize(&vertices)
        return WaterTankMeshModel(device: renderer.device, vertices: vertices, parts: parts)
    }

    /// Turns a model whose longest side is along z so that +z becomes +x.
    private static func orient(_ vertices: inout [WaterTankMeshVertex]) {
        guard let first = vertices.first?.position else { return }
        var lo = first, hi = first
        for v in vertices { lo = simd_min(lo, v.position); hi = simd_max(hi, v.position) }
        let extent = hi - lo
        guard extent.z > extent.x * 1.05 else { return }
        // A quarter turn about y taking +z to +x.
        for i in vertices.indices {
            let p = vertices[i].position, n = vertices[i].normal
            vertices[i].position = SIMD3(p.z, p.y, -p.x)
            vertices[i].normal = SIMD3(n.z, n.y, -n.x)
        }
    }

    private static func worldTransform(of object: MDLObject) -> simd_float4x4 {
        var matrix = matrix_identity_float4x4
        var current: MDLObject? = object
        while let node = current {
            if let local = node.transform?.matrix { matrix = local * matrix }
            current = node.parent
        }
        return matrix
    }

    private static func read3(_ data: MDLVertexAttributeData, _ i: Int) -> SIMD3<Float> {
        let p = data.dataStart.advanced(by: i * data.stride).assumingMemoryBound(to: Float.self)
        return SIMD3(p[0], p[1], p[2])
    }

    private static func read2(_ data: MDLVertexAttributeData, _ i: Int) -> SIMD2<Float> {
        let p = data.dataStart.advanced(by: i * data.stride).assumingMemoryBound(to: Float.self)
        return SIMD2(p[0], p[1])
    }

    private static func indices(of submesh: MDLSubmesh, offset: UInt32) -> [UInt32]? {
        guard submesh.geometryType == .triangles else { return nil }
        let buffer = submesh.indexBuffer(asIndexType: .uInt32)
        let count = submesh.indexCount
        let map = buffer.map()
        let raw = map.bytes.assumingMemoryBound(to: UInt32.self)
        return (0..<count).map { raw[$0] + offset }
    }

    /// The material's base colour: a texture if it has one, else a plain colour.
    private static func skin(of material: MDLMaterial?, renderer: WaterTankMeshFishRenderer) -> (MTLTexture?, SIMD4<Float>) {
        guard let property = material?.property(with: .baseColor) else { return (nil, SIMD4(0.8, 0.8, 0.8, 1)) }
        switch property.type {
        case .texture:
            if let image = property.textureSamplerValue?.texture?.imageFromTexture()?.takeUnretainedValue(),
               let texture = renderer.texture(from: image) {
                return (texture, SIMD4(1, 1, 1, 1))
            }
        case .color:
            if let color = property.color, let c = color.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil),
               let parts = c.components, parts.count >= 3 {
                return (nil, SIMD4(Float(parts[0]), Float(parts[1]), Float(parts[2]), parts.count > 3 ? Float(parts[3]) : 1))
            }
        case .float3:
            return (nil, SIMD4(property.float3Value, 1))
        case .float4:
            return (nil, property.float4Value)
        case .URL, .string:
            if let url = property.urlValue, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               let image = CGImageSourceCreateImageAtIndex(source, 0, nil), let texture = renderer.texture(from: image) {
                return (texture, SIMD4(1, 1, 1, 1))
            }
        default:
            break
        }
        return (nil, SIMD4(0.8, 0.8, 0.8, 1))
    }
}
