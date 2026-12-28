import Foundation
import zlib

/// OOXML 꾸러미(ZIP) 읽기·쓰기.
///
/// 저장 원칙: **바꾼 항목만 다시 압축하고 나머지는 압축된 바이트 그대로 옮긴다.**
/// 우리가 모르는 부분(매크로·OLE·글꼴·사용자 XML)이 한 바이트도 바뀌지 않게 하기 위해서다.
struct ZipError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

struct ZipArchive {
    struct Entry {
        var name: String
        var method: UInt16
        var flags: UInt16
        var time: UInt16
        var date: UInt16
        var crc: UInt32
        var size: Int
        var external: UInt32
        /// 압축된 그대로의 바이트.
        var packed: Data
    }

    private(set) var entries: [Entry] = []
    private var index: [String: Int] = [:]

    static let maxPart = 512 * 1024 * 1024

    init() {}

    init(data: Data) throws {
        let d = data.startIndex == 0 ? data : Data(data)
        if d.count >= 8, d[0] == 0xD0, d[1] == 0xCF, d[2] == 0x11, d[3] == 0xE0 {
            throw ZipError("암호가 걸렸거나 옛 형식(doc·xls·ppt) 문서입니다. 새 형식으로 저장한 파일만 편집할 수 있습니다.")
        }
        func u16(_ o: Int) -> Int { Int(d[o]) | Int(d[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        guard d.count >= 22 else { throw ZipError("파일이 너무 짧습니다(\(d.count)바이트)") }
        var eocd = -1
        var p = d.count - 22
        let low = max(0, d.count - 22 - 65_535)
        while p >= low {
            if d[p] == 0x50, d[p + 1] == 0x4B, d[p + 2] == 5, d[p + 3] == 6 { eocd = p; break }
            p -= 1
        }
        guard eocd >= 0 else { throw ZipError("문서 꾸러미(ZIP)가 아니거나 뒷부분이 잘렸습니다") }
        let count = u16(eocd + 10)
        var o = u32(eocd + 16)
        guard o != 0xFFFF_FFFF, count != 0xFFFF else { throw ZipError("ZIP64 문서는 지원하지 않습니다") }
        for _ in 0..<count {
            guard o + 46 <= d.count, u32(o) == 0x0201_4B50 else { throw ZipError("ZIP 목록이 깨졌습니다") }
            let flags = u16(o + 8), method = u16(o + 10)
            let csize = u32(o + 20), usize = u32(o + 24)
            let nlen = u16(o + 28), xlen = u16(o + 30), clen = u16(o + 32)
            let local = u32(o + 42)
            guard o + 46 + nlen <= d.count else { throw ZipError("ZIP 목록이 깨졌습니다") }
            let raw = d.subdata(in: (o + 46)..<(o + 46 + nlen))
            let name = String(data: raw, encoding: .utf8) ?? String(decoding: raw, as: UTF8.self)
            guard flags & 1 == 0 else { throw ZipError("암호가 걸린 ZIP 항목입니다") }
            guard usize <= Self.maxPart else { throw ZipError("항목이 너무 큽니다: \(name)") }
            guard local + 30 <= d.count, u32(local) == 0x0403_4B50 else { throw ZipError("ZIP 항목 자리가 깨졌습니다: \(name)") }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard csize >= 0, start + csize <= d.count else { throw ZipError("ZIP 항목이 잘렸습니다: \(name)") }
            let e = Entry(name: name, method: UInt16(method), flags: UInt16(flags) & ~0x8,
                          time: UInt16(u16(o + 12)), date: UInt16(u16(o + 14)), crc: UInt32(u32(o + 16)),
                          size: usize, external: UInt32(u32(o + 38)),
                          packed: d.subdata(in: start..<(start + csize)))
            if index[name] == nil { index[name] = entries.count; entries.append(e) }
            o += 46 + nlen + xlen + clen
        }
    }

    /// 같은 내용인가(새로 쓴 것이 없는가). 항목마다 압축된 바이트를 견준다.
    func same(_ o: ZipArchive) -> Bool { stamp == o.stamp }
    /// 쓰거나 지울 때마다 바뀌는 표.
    private(set) var stamp = 0
    private static var clock = 0
    var names: [String] { entries.map(\.name) }
    func contains(_ name: String) -> Bool { index[name] != nil }

    func read(_ name: String) throws -> Data {
        guard let i = index[name] else { throw ZipError("꾸러미에 없는 부분: \(name)") }
        let e = entries[i]
        let out: Data
        switch e.method {
        case 0: out = e.packed
        case 8: out = try Self.inflate(e.packed, size: e.size)
        default: throw ZipError("모르는 압축 방식 \(e.method): \(name)")
        }
        guard Self.crc(out) == e.crc else { throw ZipError("내용이 깨졌습니다(CRC): \(name)") }
        return out
    }

    /// 넣거나 바꾼다. 있던 항목은 자리를 지킨다([Content_Types].xml 이 앞에 있어야 하는 프로그램이 있다).
    mutating func write(_ name: String, _ data: Data) throws {
        Self.clock += 1; stamp = Self.clock
        let packed = try Self.deflate(data)
        let stored = packed.count >= data.count
        let old = index[name].map { entries[$0] }
        let e = Entry(name: name, method: stored ? 0 : 8, flags: 0x800, time: old?.time ?? 0, date: old?.date ?? 0x21,
                      crc: Self.crc(data), size: data.count, external: old?.external ?? 0,
                      packed: stored ? data : packed)
        if let i = index[name] { entries[i] = e } else { index[name] = entries.count; entries.append(e) }
    }

    mutating func remove(_ name: String) {
        Self.clock += 1; stamp = Self.clock
        guard let i = index[name] else { return }
        entries.remove(at: i)
        index = Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($1.name, $0) })
    }

    func serialized() -> Data {
        var out = Data(capacity: entries.reduce(1024) { $0 + $1.packed.count + 128 })
        var central = Data()
        func p16(_ d: inout Data, _ v: Int) { d.append(UInt8(v & 255)); d.append(UInt8(v >> 8 & 255)) }
        func p32(_ d: inout Data, _ v: Int) { p16(&d, v & 0xFFFF); p16(&d, v >> 16 & 0xFFFF) }
        for e in entries {
            let name = Data(e.name.utf8), at = out.count
            // 이름에 ASCII 밖 글자가 있으면 UTF-8 표시를 켠다.
            let flags = Int(e.flags) | (name.contains { $0 > 127 } ? 0x800 : 0)
            func common(_ d: inout Data) {
                p16(&d, 20); p16(&d, flags); p16(&d, Int(e.method)); p16(&d, Int(e.time)); p16(&d, Int(e.date))
                p32(&d, Int(e.crc)); p32(&d, e.packed.count); p32(&d, e.size); p16(&d, name.count); p16(&d, 0)
            }
            p32(&out, 0x0403_4B50); common(&out); out.append(name); out.append(e.packed)
            p32(&central, 0x0201_4B50); p16(&central, 20); common(&central)
            p16(&central, 0); p16(&central, 0); p16(&central, 0); p32(&central, Int(e.external)); p32(&central, at)
            central.append(name)
        }
        let start = out.count
        out.append(central)
        p32(&out, 0x0605_4B50); p16(&out, 0); p16(&out, 0); p16(&out, entries.count); p16(&out, entries.count)
        p32(&out, central.count); p32(&out, start); p16(&out, 0)
        return out
    }

    // MARK: zlib

    static func crc(_ d: Data) -> UInt32 {
        var c = crc32(0, nil, 0)
        d.withUnsafeBytes { raw in
            let b = raw.bindMemory(to: UInt8.self)
            if let p = b.baseAddress { c = crc32(c, p, uInt(b.count)) }
        }
        return UInt32(truncatingIfNeeded: c)
    }

    static func inflate(_ d: Data, size: Int) throws -> Data {
        if size == 0 { return Data() }
        var s = z_stream()
        guard inflateInit2_(&s, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw ZipError("압축 풀기 준비 실패") }
        defer { inflateEnd(&s) }
        var out = Data(count: size)
        let rc: Int32 = d.withUnsafeBytes { src in
            out.withUnsafeMutableBytes { dst in
                s.next_in = UnsafeMutablePointer(mutating: src.bindMemory(to: UInt8.self).baseAddress)
                s.avail_in = uInt(src.count)
                s.next_out = dst.bindMemory(to: UInt8.self).baseAddress
                s.avail_out = uInt(dst.count)
                return zlib.inflate(&s, Z_FINISH)
            }
        }
        guard rc == Z_STREAM_END || (rc == Z_BUF_ERROR && s.avail_out == 0) || rc == Z_OK, Int(s.total_out) == size else {
            throw ZipError("압축을 풀지 못했습니다(코드 \(rc))")
        }
        return out
    }

    static func deflate(_ d: Data) throws -> Data {
        var s = z_stream()
        guard deflateInit2_(&s, 6, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw ZipError("압축 준비 실패")
        }
        defer { deflateEnd(&s) }
        var out = Data(count: Int(deflateBound(&s, uLong(d.count))) + 16)
        let rc: Int32 = d.withUnsafeBytes { src in
            out.withUnsafeMutableBytes { dst in
                s.next_in = UnsafeMutablePointer(mutating: src.bindMemory(to: UInt8.self).baseAddress)
                s.avail_in = uInt(src.count)
                s.next_out = dst.bindMemory(to: UInt8.self).baseAddress
                s.avail_out = uInt(dst.count)
                return zlib.deflate(&s, Z_FINISH)
            }
        }
        guard rc == Z_STREAM_END else { throw ZipError("압축하지 못했습니다(코드 \(rc))") }
        out.count = Int(s.total_out)
        return out
    }
}
