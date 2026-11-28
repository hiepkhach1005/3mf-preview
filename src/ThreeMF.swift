import Foundation
import simd

// MARK: - Model data

struct TMesh { var verts: [SIMD3<Float>] = []; var tris: [UInt32] = [] }
struct TComp { let path: String; let id: Int; let m: simd_float4x4 }
struct TObject { var mesh: TMesh?; var comps: [TComp] = [] }
struct TItem { let id: Int; let path: String; let m: simd_float4x4 }

struct Plate { let name: String; let items: [TItem] }

/// Flattened, world-space triangles of one color, ready for rendering.
struct FlatMesh { var positions: [SIMD3<Float>] = []; var normals: [SIMD3<Float>] = []; let color: SIMD4<Float> }

/// 3MF transform "m00 m01 m02 m10 m11 m12 m20 m21 m22 m30 m31 m32" (row-vector convention).
func parse3MFMatrix(_ s: String?) -> simd_float4x4 {
    guard let s else { return matrix_identity_float4x4 }
    let a = s.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).compactMap { Float($0) }
    guard a.count == 12 else { return matrix_identity_float4x4 }
    return simd_float4x4(columns: (SIMD4(a[0], a[1], a[2], 0), SIMD4(a[3], a[4], a[5], 0),
                                   SIMD4(a[6], a[7], a[8], 0), SIMD4(a[9], a[10], a[11], 1)))
}

private func normPath(_ p: String) -> String {
    var s = p
    while s.hasPrefix("/") { s.removeFirst() }
    return s
}

// MARK: - Fast .model parser (byte scanner; model files can be hundreds of MB)

final class ModelFile {
    var objects: [Int: TObject] = [:]
    var items: [TItem] = []

    private static let kVertex = Array("vertex".utf8), kTriangle = Array("triangle".utf8)
    private static let kObject = Array("object".utf8), kMesh = Array("mesh".utf8)
    private static let kComponent = Array("component".utf8), kItem = Array("item".utf8)
    private static let kX = Array("x".utf8), kY = Array("y".utf8), kZ = Array("z".utf8)
    private static let kV1 = Array("v1".utf8), kV2 = Array("v2".utf8), kV3 = Array("v3".utf8)
    private static let kId = Array("id".utf8), kObjectId = Array("objectid".utf8)
    private static let kTransform = Array("transform".utf8), kPath = Array("path".utf8)

    init(data: Data, path: String) {
        data.withUnsafeBytes { raw in
            guard let b = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            parse(b, raw.count, path)
        }
    }

    private func parse(_ b: UnsafePointer<UInt8>, _ n: Int, _ path: String) {
        @inline(__always) func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D }
        @inline(__always) func eq(_ s: Int, _ len: Int, _ k: [UInt8]) -> Bool {
            len == k.count && memcmp(b + s, k, len) == 0
        }
        // Returns the index of the first char of the attribute value, or nil.
        func attr(_ k: [UInt8], _ from: Int, _ to: Int) -> Int? {
            var j = from
            let kl = k.count
            while j + kl + 2 <= to {
                if b[j] == k[0], memcmp(b + j, k, kl) == 0,
                   isSpace(b[j - 1]) || b[j - 1] == 0x3A,
                   b[j + kl] == 0x3D, b[j + kl + 1] == 0x22 || b[j + kl + 1] == 0x27 {
                    return j + kl + 2
                }
                j += 1
            }
            return nil
        }
        func f(_ k: [UInt8], _ a: Int, _ z: Int) -> Float {
            guard let v = attr(k, a, z) else { return 0 }
            return UnsafeRawPointer(b + v).withMemoryRebound(to: CChar.self, capacity: 1) { strtof($0, nil) }
        }
        func i(_ k: [UInt8], _ a: Int, _ z: Int) -> Int? {
            guard let v = attr(k, a, z) else { return nil }
            return UnsafeRawPointer(b + v).withMemoryRebound(to: CChar.self, capacity: 1) { Int(strtol($0, nil, 10)) }
        }
        func str(_ k: [UInt8], _ a: Int, _ z: Int) -> String? {
            guard let v = attr(k, a, z) else { return nil }
            let q = b[v - 1]
            var e = v
            while e < z && b[e] != q { e += 1 }
            return String(decoding: UnsafeBufferPointer(start: b + v, count: e - v), as: UTF8.self)
        }

        var pos = 0
        var curId: Int?
        var cur = TObject()
        var mesh: TMesh?

        while pos < n {
            guard let lt = memchr(b + pos, 0x3C, n - pos) else { break }
            let s = UnsafeRawPointer(lt) - UnsafeRawPointer(b) + 1
            guard s < n else { break }
            guard let gt = memchr(b + s, 0x3E, n - s) else { break }
            let end = UnsafeRawPointer(gt) - UnsafeRawPointer(b)
            pos = end + 1
            let c0 = b[s]
            if c0 == 0x3F || c0 == 0x21 { continue } // <? or <!
            let closing = c0 == 0x2F
            var ns = closing ? s + 1 : s
            var ne = ns
            while ne < end && !isSpace(b[ne]) && b[ne] != 0x2F { ne += 1 }
            // strip namespace prefix
            var k = ne - 1
            while k > ns { if b[k] == 0x3A { ns = k + 1; break }; k -= 1 }
            let len = ne - ns
            let selfClosing = b[end - 1] == 0x2F

            if closing {
                if eq(ns, len, Self.kMesh) {
                    cur.mesh = mesh; mesh = nil
                } else if eq(ns, len, Self.kObject) {
                    if let id = curId { objects[id] = cur }
                    curId = nil
                }
                continue
            }
            if eq(ns, len, Self.kVertex) {
                mesh?.verts.append(SIMD3(f(Self.kX, ne, end), f(Self.kY, ne, end), f(Self.kZ, ne, end)))
            } else if eq(ns, len, Self.kTriangle) {
                if let v1 = i(Self.kV1, ne, end), let v2 = i(Self.kV2, ne, end), let v3 = i(Self.kV3, ne, end) {
                    mesh?.tris.append(contentsOf: [UInt32(truncatingIfNeeded: v1), UInt32(truncatingIfNeeded: v2), UInt32(truncatingIfNeeded: v3)])
                }
            } else if eq(ns, len, Self.kMesh) {
                mesh = TMesh()
            } else if eq(ns, len, Self.kObject) {
                curId = i(Self.kId, ne, end); cur = TObject()
                if selfClosing, let id = curId { objects[id] = cur; curId = nil }
            } else if eq(ns, len, Self.kComponent) {
                if let id = i(Self.kObjectId, ne, end) {
                    let p = str(Self.kPath, ne, end).map(normPath) ?? path
                    cur.comps.append(TComp(path: p, id: id, m: parse3MFMatrix(str(Self.kTransform, ne, end))))
                }
            } else if eq(ns, len, Self.kItem) {
                if let id = i(Self.kObjectId, ne, end) {
                    let p = str(Self.kPath, ne, end).map(normPath) ?? path
                    items.append(TItem(id: id, path: p, m: parse3MFMatrix(str(Self.kTransform, ne, end))))
                }
            }
        }
    }
}

// MARK: - Bambu/Orca model_settings.config (plates + extruders)

private final class SettingsParser: NSObject, XMLParserDelegate {
    var plates: [(name: String, ids: [Int])] = []
    var objectExtruder: [Int: Int] = [:]
    var partExtruder: [Int: Int] = [:]
    private var stack: [String] = []
    private var plateId = "", plateName = "", ids: [Int] = []
    private var objId: Int?, partId: Int?

    func parser(_ parser: XMLParser, didStartElement el: String, namespaceURI: String?,
                qualifiedName: String?, attributes a: [String: String] = [:]) {
        let parent = stack.last
        stack.append(el)
        switch el {
        case "plate": plateId = ""; plateName = ""; ids = []
        case "object" where parent == "config": objId = Int(a["id"] ?? "")
        case "part" where parent == "object": partId = Int(a["id"] ?? "")
        case "metadata":
            let key = a["key"] ?? "", val = a["value"] ?? ""
            switch parent {
            case "model_instance": if key == "object_id", let v = Int(val) { ids.append(v) }
            case "plate":
                if key == "plater_id" { plateId = val } else if key == "plater_name" { plateName = val }
            case "object": if key == "extruder", let o = objId, let v = Int(val) { objectExtruder[o] = v }
            case "part": if key == "extruder", let p = partId, let v = Int(val) { partExtruder[p] = v }
            default: break
            }
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement el: String, namespaceURI: String?, qualifiedName: String?) {
        stack.removeLast()
        switch el {
        case "plate":
            let n = plateName.trimmingCharacters(in: .whitespaces)
            plates.append((n.isEmpty ? "Plate \(plateId.isEmpty ? String(plates.count + 1) : plateId)" : n, ids))
        case "object": objId = nil
        case "part": partId = nil
        default: break
        }
    }
}

// MARK: - Document

final class ThreeMFDocument {
    let zip: ZipArchive
    let rootPath: String
    private(set) var plates: [Plate] = []
    private var cache: [String: ModelFile] = [:]
    private var objectExtruder: [Int: Int] = [:]
    private var partExtruder: [Int: Int] = [:]
    private var filamentColors: [SIMD4<Float>] = []
    private let lock = NSLock()

    static let palette: [SIMD4<Float>] = [
        SIMD4(0.95, 0.55, 0.20, 1), SIMD4(0.30, 0.62, 0.95, 1), SIMD4(0.45, 0.80, 0.40, 1),
        SIMD4(0.90, 0.35, 0.45, 1), SIMD4(0.75, 0.55, 0.95, 1), SIMD4(0.95, 0.85, 0.30, 1),
    ]

    init?(url: URL) {
        guard let z = ZipArchive(url: url) else { return nil }
        zip = z
        rootPath = Self.findRoot(z)
        guard let root = model(rootPath) else { return nil }

        if let cfg = z.read("Metadata/model_settings.config") ?? z.read("Metadata/Slic3r_PE_model.config") {
            let sp = SettingsParser()
            let xp = XMLParser(data: cfg)
            xp.delegate = sp
            xp.parse()
            objectExtruder = sp.objectExtruder
            partExtruder = sp.partExtruder
            for p in sp.plates {
                let set = Set(p.ids)
                let its = root.items.filter { set.contains($0.id) }
                if !its.isEmpty { plates.append(Plate(name: p.name, items: its)) }
            }
        }
        if let ps = z.read("Metadata/project_settings.config"),
           let json = try? JSONSerialization.jsonObject(with: ps) as? [String: Any],
           let cols = json["filament_colour"] as? [String] {
            filamentColors = cols.compactMap(Self.hex)
        }
        if plates.isEmpty, !root.items.isEmpty {
            plates = [Plate(name: "Model", items: root.items)]
        }
        if plates.isEmpty { return nil }
    }

    private static func findRoot(_ z: ZipArchive) -> String {
        if let rels = z.read("_rels/.rels"), let s = String(data: rels, encoding: .utf8),
           let r = s.range(of: #"Target="([^"]+\.model)""#, options: .regularExpression) {
            let t = s[r].dropFirst(8).dropLast(1)
            return normPath(String(t))
        }
        if z.entries["3D/3dmodel.model"] != nil { return "3D/3dmodel.model" }
        return z.entries.keys.first { $0.hasSuffix(".model") } ?? "3D/3dmodel.model"
    }

    private static func hex(_ s: String) -> SIMD4<Float>? {
        var h = s.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count >= 6, let v = UInt64(h.prefix(6), radix: 16) else { return nil }
        return SIMD4(Float((v >> 16) & 0xFF) / 255, Float((v >> 8) & 0xFF) / 255, Float(v & 0xFF) / 255, 1)
    }

    func model(_ path: String) -> ModelFile? {
        lock.lock(); defer { lock.unlock() }
        if let m = cache[path] { return m }
        guard let d = zip.read(path) else { return nil }
        let m = ModelFile(data: d, path: path)
        cache[path] = m
        return m
    }

    private func color(extruder e: Int?, fallbackIndex: Int) -> SIMD4<Float> {
        if let e, e >= 1, e <= filamentColors.count { return filamentColors[e - 1] }
        if let e, e >= 1 { return Self.palette[(e - 1) % Self.palette.count] }
        if !filamentColors.isEmpty { return filamentColors[0] }
        return Self.palette[fallbackIndex % Self.palette.count]
    }

    /// Builds world-space meshes for a plate, grouped by color. Returns meshes and bounds.
    func flatten(plate: Plate) -> (meshes: [FlatMesh], min: SIMD3<Float>, max: SIMD3<Float>) {
        var groups: [SIMD4<Float>: FlatMesh] = [:]
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo

        func add(_ mesh: TMesh, _ m: simd_float4x4, _ col: SIMD4<Float>) {
            var g = groups[col] ?? FlatMesh(color: col)
            let v = mesh.verts, t = mesh.tris, vc = UInt32(v.count)
            g.positions.reserveCapacity(g.positions.count + t.count)
            g.normals.reserveCapacity(g.normals.count + t.count)
            var k = 0
            while k + 2 < t.count {
                let i0 = t[k], i1 = t[k + 1], i2 = t[k + 2]
                k += 3
                guard i0 < vc, i1 < vc, i2 < vc else { continue }
                let a4 = m * SIMD4(v[Int(i0)], 1), b4 = m * SIMD4(v[Int(i1)], 1), c4 = m * SIMD4(v[Int(i2)], 1)
                let a = SIMD3(a4.x, a4.y, a4.z), b = SIMD3(b4.x, b4.y, b4.z), c = SIMD3(c4.x, c4.y, c4.z)
                var nrm = cross(b - a, c - a)
                let l = length(nrm)
                nrm = l > 0 ? nrm / l : SIMD3(0, 0, 1)
                g.positions.append(a); g.positions.append(b); g.positions.append(c)
                g.normals.append(nrm); g.normals.append(nrm); g.normals.append(nrm)
                lo = simd_min(lo, simd_min(a, simd_min(b, c)))
                hi = simd_max(hi, simd_max(a, simd_max(b, c)))
            }
            groups[col] = g
        }

        func walk(_ path: String, _ id: Int, _ m: simd_float4x4, _ ext: Int?, _ depth: Int, _ idx: Int) {
            guard depth < 16, let obj = model(path)?.objects[id] else { return }
            if let mesh = obj.mesh, !mesh.tris.isEmpty { add(mesh, m, color(extruder: ext, fallbackIndex: idx)) }
            for c in obj.comps {
                walk(c.path, c.id, m * c.m, partExtruder[c.id] ?? ext, depth + 1, idx)
            }
        }

        for (n, it) in plate.items.enumerated() {
            walk(it.path, it.id, it.m, objectExtruder[it.id], 0, n)
        }
        if lo.x > hi.x { lo = .zero; hi = .zero }
        return (Array(groups.values), lo, hi)
    }
}
