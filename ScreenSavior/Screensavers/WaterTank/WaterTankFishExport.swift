#if DEBUG
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Debug builds only: writes Water Tank's built-in fish out as 3D files,
/// for looking at them outside the app (see scripts/fish_browser.py).
///
/// For each fish, into `folder`:
/// - `<slug>.glb`: binary glTF, for the fish browser web page. Each
///   primitive's `extras.flaps` marks the paired fins (their u runs root to
///   tip), and the node's `extras` hold how it swims.
/// - `<slug>/<slug>.usda` and its skins as PNGs, which usdzip packs into a
///   `.usdz` that Xcode and Quick Look open.
///
/// Model space as in the app: nose toward +x, y up, about one unit long.
enum WaterTankFishExport {

    static func export(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for fish in WaterTankBuiltInFish.builtAll().map(windingNormals) {
            let slug = slug(fish.name)
            try glb(fish).write(to: folder.appendingPathComponent("\(slug).glb"))
            let usd = folder.appendingPathComponent(slug)
            try FileManager.default.createDirectory(at: usd, withIntermediateDirectories: true)
            for (name, image) in skins(fish) {
                try png(image).write(to: usd.appendingPathComponent(name))
            }
            try usda(fish, slug: slug).write(to: usd.appendingPathComponent("\(slug).usda"), atomically: true, encoding: .utf8)
        }
    }

    /// The app lights flat fins from whichever side faces the camera, so
    /// their normals' direction doesn't matter there; other viewers trust it
    /// to match the triangles' winding, so give the fins normals that do.
    private static func windingNormals(_ fish: WaterTankBuiltInFish.Built) -> WaterTankBuiltInFish.Built {
        var vertices = fish.vertices
        WaterTankBuiltInFish.smoothNormals(&vertices, indices: fish.parts.filter { $0.name != "Body" }.flatMap(\.indices))
        return WaterTankBuiltInFish.Built(name: fish.name, motion: fish.motion, vertices: vertices, parts: fish.parts)
    }

    static func slug(_ name: String) -> String {
        name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
    }

    /// Each distinct skin image, with a file name; parts sharing a skin share the file.
    private static func skins(_ fish: WaterTankBuiltInFish.Built) -> [(String, CGImage)] {
        var result: [(String, CGImage)] = []
        for part in fish.parts where !result.contains(where: { $0.1 === part.skin }) {
            result.append((result.isEmpty ? "skin.png" : "fins.png", part.skin))
        }
        return result
    }

    private static func skinName(of part: WaterTankBuiltInFish.Built.Part, in fish: WaterTankBuiltInFish.Built) -> String {
        skins(fish).first(where: { $0.1 === part.skin })?.0 ?? "skin.png"
    }

    private static func png(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return data as Data
    }

    /// Just `part`'s vertices, and its triangles renumbered to match.
    private static func vertices(of part: WaterTankBuiltInFish.Built.Part,
                                 in fish: WaterTankBuiltInFish.Built) -> ([WaterTankMeshVertex], [Int32]) {
        var remap: [UInt32: Int32] = [:]
        var used: [WaterTankMeshVertex] = []
        let indices: [Int32] = part.indices.map { i in
            if let j = remap[i] { return j }
            let j = Int32(used.count)
            remap[i] = j
            used.append(fish.vertices[Int(i)])
            return j
        }
        return (used, indices)
    }

    // MARK: glTF

    private static func glb(_ fish: WaterTankBuiltInFish.Built) throws -> Data {
        var bin = Data()
        var views: [[String: Any]] = []
        var accessors: [[String: Any]] = []

        func append(_ data: Data, target: Int? = nil) -> Int {
            while bin.count % 4 != 0 { bin.append(0) }
            var view: [String: Any] = ["buffer": 0, "byteOffset": bin.count, "byteLength": data.count]
            if let target { view["target"] = target }
            bin.append(data)
            views.append(view)
            return views.count - 1
        }
        func floats(_ values: [Float]) -> Data { values.withUnsafeBufferPointer { Data(buffer: $0) } }

        var images: [[String: Any]] = []
        var materials: [[String: Any]] = []
        var primitives: [[String: Any]] = []
        let skins = skins(fish)
        for (_, image) in skins {
            images.append(["bufferView": append(try png(image)), "mimeType": "image/png"])
        }
        for part in fish.parts {
            // Each part gets its own vertices, so viewers that recompute one
            // part's normals (as the fish browser does while swimming) can't
            // disturb another's.
            let (v, renumbered) = vertices(of: part, in: fish)
            let lo = [v.map(\.px).min()!, v.map(\.py).min()!, v.map(\.pz).min()!]
            let hi = [v.map(\.px).max()!, v.map(\.py).max()!, v.map(\.pz).max()!]
            let first = accessors.count
            accessors.append(["bufferView": append(floats(v.flatMap { [$0.px, $0.py, $0.pz] }), target: 34962),
                              "componentType": 5126, "count": v.count, "type": "VEC3", "min": lo, "max": hi])
            accessors.append(["bufferView": append(floats(v.flatMap { [$0.nx, $0.ny, $0.nz] }), target: 34962),
                              "componentType": 5126, "count": v.count, "type": "VEC3"])
            accessors.append(["bufferView": append(floats(v.flatMap { [$0.u, $0.v] }), target: 34962),
                              "componentType": 5126, "count": v.count, "type": "VEC2"])
            let indices = renumbered.map(UInt32.init).withUnsafeBufferPointer { Data(buffer: $0) }
            accessors.append(["bufferView": append(indices, target: 34963), "componentType": 5125,
                              "count": renumbered.count, "type": "SCALAR"])
            let texture = skins.firstIndex(where: { $0.1 === part.skin }) ?? 0
            let isBody = part.name == "Body"
            materials.append([
                "name": part.name,
                "pbrMetallicRoughness": ["baseColorTexture": ["index": texture], "metallicFactor": 0,
                                         "roughnessFactor": isBody ? 0.35 : 0.6],
                "alphaMode": isBody ? "MASK" : "BLEND",
                "alphaCutoff": 0.5,
                "doubleSided": true
            ])
            primitives.append(["attributes": ["POSITION": first, "NORMAL": first + 1, "TEXCOORD_0": first + 2],
                               "indices": accessors.count - 1, "material": materials.count - 1,
                               "extras": ["flaps": part.flaps, "part": part.name]])
        }
        while bin.count % 4 != 0 { bin.append(0) }

        let m = fish.motion
        let json: [String: Any] = [
            "asset": ["version": "2.0", "generator": "Screen Savior"],
            "scene": 0,
            "scenes": [["nodes": [0]]],
            "nodes": [["name": fish.name, "mesh": 0,
                       "extras": ["length": m.length, "cruise": m.cruise, "beat": m.beat, "sway": m.sway]]],
            "meshes": [["name": fish.name, "primitives": primitives]],
            "materials": materials,
            "textures": skins.indices.map { ["source": $0, "sampler": 0] },
            "samplers": [["magFilter": 9729, "minFilter": 9987, "wrapS": 33071, "wrapT": 33071]],
            "images": images,
            "accessors": accessors,
            "bufferViews": views,
            "buffers": [["byteLength": bin.count]]
        ]
        var text = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        while text.count % 4 != 0 { text.append(0x20) }

        var out = Data()
        func u32(_ x: Int) { withUnsafeBytes(of: UInt32(x).littleEndian) { out.append(contentsOf: $0) } }
        u32(0x4654_6C67); u32(2); u32(12 + 8 + text.count + 8 + bin.count)
        u32(text.count); u32(0x4E4F_534A); out.append(text)
        u32(bin.count); u32(0x004E_4942); out.append(bin)
        return out
    }

    // MARK: USD

    private static func usda(_ fish: WaterTankBuiltInFish.Built, slug: String) -> String {
        func list<T>(_ values: [T], _ format: (T) -> String) -> String {
            "[" + values.map(format).joined(separator: ", ") + "]"
        }
        func f(_ x: Float) -> String { String(format: "%.5g", x) }

        var out = """
        #usda 1.0
        (
            defaultPrim = "Fish"
            metersPerUnit = 0.1
            upAxis = "Y"
        )

        def Xform "Fish" (
            kind = "component"
            customData = { string name = "\(fish.name)" }
        )
        {

        """
        for part in fish.parts {
            let (used, indices) = vertices(of: part, in: fish)
            let material = part.flaps ? "Fins" : "Skin"
            out += """
                def Mesh "\(part.name)" (
                    prepend apiSchemas = ["MaterialBindingAPI"]
                )
                {
                    uniform bool doubleSided = 1
                    int[] faceVertexCounts = \(list(Array(repeating: 3, count: indices.count / 3)) { "\($0)" })
                    int[] faceVertexIndices = \(list(indices) { "\($0)" })
                    point3f[] points = \(list(used) { "(\(f($0.px)), \(f($0.py)), \(f($0.pz)))" })
                    normal3f[] normals = \(list(used) { "(\(f($0.nx)), \(f($0.ny)), \(f($0.nz)))" }) (
                        interpolation = "vertex"
                    )
                    texCoord2f[] primvars:st = \(list(used) { "(\(f($0.u)), \(f(1 - $0.v)))" }) (
                        interpolation = "vertex"
                    )
                    uniform token subdivisionScheme = "none"
                    rel material:binding = </Fish/Materials/\(material)>
                }


            """
        }
        out += "    def Scope \"Materials\"\n    {\n"
        for (name, file, roughness) in [("Skin", "skin.png", 0.35), ("Fins", "fins.png", 0.6)] {
            let path = "/Fish/Materials/\(name)"
            out += """
                    def Material "\(name)"
                    {
                        token outputs:surface.connect = <\(path)/Surface.outputs:surface>

                        def Shader "Surface"
                        {
                            uniform token info:id = "UsdPreviewSurface"
                            color3f inputs:diffuseColor.connect = <\(path)/Texture.outputs:rgb>
                            float inputs:opacity.connect = <\(path)/Texture.outputs:a>
                            float inputs:roughness = \(roughness)
                            float inputs:metallic = 0
                            token outputs:surface
                        }

                        def Shader "Texture"
                        {
                            uniform token info:id = "UsdUVTexture"
                            asset inputs:file = @\(file)@
                            float2 inputs:st.connect = <\(path)/Reader.outputs:result>
                            token inputs:wrapS = "clamp"
                            token inputs:wrapT = "clamp"
                            float3 outputs:rgb
                            float outputs:a
                        }

                        def Shader "Reader"
                        {
                            uniform token info:id = "UsdPrimvarReader_float2"
                            string inputs:varname = "st"
                            float2 outputs:result
                        }
                    }

            """
        }
        out += "    }\n}\n"
        return out
    }
}
#endif
