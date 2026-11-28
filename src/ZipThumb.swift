import Foundation
import Compression

/// Reads an embedded PNG thumbnail from a .3mf (ZIP) file without spawning processes.
enum ZipThumb {
    static let candidates = [
        "Auxiliaries/.thumbnails/thumbnail_middle.png",
        "Metadata/plate_1.png",
        "Auxiliaries/.thumbnails/thumbnail_3mf.png",
        "Metadata/thumbnail.png",
        "Metadata/top_1.png",
        "Auxiliaries/.thumbnails/thumbnail_small.png",
        "Metadata/plate_1_small.png",
    ]

    static func thumbnail(at url: URL) -> Data? {
        guard let z = ZipArchive(url: url) else { return nil }
        return thumbnail(in: z)
    }

    static func thumbnail(in z: ZipArchive) -> Data? {
        let d = z.data, entries = z.entries
        for c in candidates {
            if let e = entries[c], let out = extract(d, e) { return out }
        }
        // Fallback: first PNG under Metadata/ or .thumbnails
        for (name, e) in entries where name.lowercased().hasSuffix(".png")
            && (name.hasPrefix("Metadata/") || name.contains(".thumbnails/")) {
            if let out = extract(d, e) { return out }
        }
        return nil
    }

    struct Entry { let method: UInt16; let csize: Int; let usize: Int; let offset: Int }

    private static func u16(_ d: Data, _ o: Int) -> Int {
        guard o + 2 <= d.count else { return 0 }
        return Int(d[d.startIndex + o]) | Int(d[d.startIndex + o + 1]) << 8
    }
    private static func u32(_ d: Data, _ o: Int) -> Int { u16(d, o) | u16(d, o + 2) << 16 }

    static func centralDirectory(_ d: Data) -> [String: Entry] {
        var res: [String: Entry] = [:]
        let n = d.count
        guard n > 22 else { return res }
        var eocd = -1
        var i = n - 22
        let stop = max(0, n - 22 - 65535)
        while i >= stop {
            if u32(d, i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { return res }
        let count = u16(d, eocd + 10)
        var p = u32(d, eocd + 16)
        for _ in 0..<count {
            guard p + 46 <= n, u32(d, p) == 0x02014b50 else { break }
            let method = UInt16(u16(d, p + 10))
            let cs = u32(d, p + 20), us = u32(d, p + 24)
            let nl = u16(d, p + 28), el = u16(d, p + 30), cl = u16(d, p + 32)
            let off = u32(d, p + 42)
            if p + 46 + nl <= n,
               let name = String(data: d.subdata(in: d.startIndex + p + 46 ..< d.startIndex + p + 46 + nl), encoding: .utf8) {
                res[name] = Entry(method: method, csize: cs, usize: us, offset: off)
            }
            p += 46 + nl + el + cl
        }
        return res
    }

    static func extract(_ d: Data, _ e: Entry) -> Data? {
        let o = e.offset
        guard o + 30 <= d.count, u32(d, o) == 0x04034b50 else { return nil }
        let start = o + 30 + u16(d, o + 26) + u16(d, o + 28)
        guard start + e.csize <= d.count, e.usize > 0, e.usize < 1_500_000_000 else { return nil }
        let comp = d.subdata(in: d.startIndex + start ..< d.startIndex + start + e.csize)
        switch e.method {
        case 0: return comp
        case 8:
            var out = Data(count: e.usize)
            let written = out.withUnsafeMutableBytes { dst in
                comp.withUnsafeBytes { src in
                    compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, e.usize,
                                              src.bindMemory(to: UInt8.self).baseAddress!, e.csize,
                                              nil, COMPRESSION_ZLIB)
                }
            }
            return written == e.usize ? out : nil
        default: return nil
        }
    }
}

/// Memory-mapped ZIP archive with lookup by entry name.
final class ZipArchive {
    let data: Data
    let entries: [String: ZipThumb.Entry]
    private let lower: [String: String]

    init?(url: URL) {
        guard let d = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        data = d
        entries = ZipThumb.centralDirectory(d)
        guard !entries.isEmpty else { return nil }
        var l: [String: String] = [:]
        for k in entries.keys { l[k.lowercased()] = k }
        lower = l
    }

    /// Reads an entry; accepts leading "/" and is case-insensitive as a fallback.
    func read(_ name: String) -> Data? {
        var n = name
        while n.hasPrefix("/") { n.removeFirst() }
        if let e = entries[n] ?? lower[n.lowercased()].flatMap({ entries[$0] }) {
            return ZipThumb.extract(data, e)
        }
        return nil
    }
}
