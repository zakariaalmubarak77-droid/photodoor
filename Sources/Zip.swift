import Foundation
import Network

/// CRC-32 (the checksum every ZIP entry needs).
enum CRC32 {
    static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func update(_ crc: UInt32, _ data: Data) -> UInt32 {
        var c = ~crc
        table.withUnsafeBufferPointer { t in
            data.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
                for b in p { c = t[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
            }
        }
        return ~c
    }

    static func file(_ url: URL) -> UInt32? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        var crc: UInt32 = 0
        while true {
            let d = fh.readData(ofLength: 1 << 20)
            if d.isEmpty { break }
            crc = update(crc, d)
        }
        return crc
    }
}

extension Data {
    mutating func le16(_ v: UInt16) { var x = v.littleEndian; Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) } }
    mutating func le32(_ v: UInt32) { var x = v.littleEndian; Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) } }
    mutating func le64(_ v: UInt64) { var x = v.littleEndian; Swift.withUnsafeBytes(of: &x) { append(contentsOf: $0) } }
}

/// Streams a ZIP file (stored, not compressed: photos and videos are already compressed) over one HTTP connection,
/// so the laptop gets all chosen photos as a single download. Uses ZIP64 only where a file or the archive passes 4 GB.
final class ZipStream {
    private let c: NWConnection
    private let q = DispatchQueue(label: "photodoor.zip")
    private var offset: UInt64 = 0
    private var central = Data()
    private var count: UInt64 = 0
    private var used = Set<String>()
    private(set) var failed: [String] = []

    init(_ c: NWConnection) { self.c = c }

    func markFailed(_ name: String) { q.async { self.failed.append(name) } }

    private func write(_ d: Data, _ done: @escaping (Bool) -> Void) {
        c.send(content: d, completion: .contentProcessed { [weak self] err in
            guard let self = self else { done(false); return }
            self.q.async {
                if err == nil { self.offset += UInt64(d.count) }
                done(err == nil)
            }
        })
    }

    func begin(filename: String, _ done: @escaping (Bool) -> Void) {
        let h = "HTTP/1.1 200 OK\r\nContent-Type: application/zip\r\nContent-Disposition: attachment; filename=\"\(filename)\"\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        c.send(content: Data(h.utf8), completion: .contentProcessed { err in done(err == nil) })
    }

    private func unique(_ name: String) -> String {
        var n = name.isEmpty ? "file" : name.replacingOccurrences(of: "/", with: "_")
        let base = (n as NSString).deletingPathExtension
        let ext = (n as NSString).pathExtension
        var i = 2
        while used.contains(n.lowercased()) {
            n = ext.isEmpty ? "\(base) (\(i))" : "\(base) (\(i)).\(ext)"
            i += 1
        }
        used.insert(n.lowercased())
        return n
    }

    private static func dos(_ date: Date) -> (UInt16, UInt16) {
        let cal = Calendar(identifier: .gregorian)
        let k = cal.dateComponents(in: TimeZone.current, from: date)
        let year: Int = k.year ?? 1980
        let y: Int = min(max(year - 1980, 0), 127)
        let hh: Int = k.hour ?? 0
        let mm: Int = k.minute ?? 0
        let ss: Int = k.second ?? 0
        let mo: Int = k.month ?? 1
        let dd: Int = k.day ?? 1
        let t: Int = (hh << 11) | (mm << 5) | (ss / 2)
        let d: Int = (y << 9) | (mo << 5) | dd
        return (UInt16(truncatingIfNeeded: t), UInt16(truncatingIfNeeded: d))
    }

    /// Adds one file. `done(false)` means the laptop went away and the download should stop.
    func addFile(_ url: URL, name: String, date: Date, _ done: @escaping (Bool) -> Void) {
        q.async {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = attrs[.size] as? NSNumber,
                  let crc = CRC32.file(url),
                  let fh = try? FileHandle(forReadingFrom: url) else {
                self.failed.append(name)
                done(true)
                return
            }
            let n = self.unique(name)
            let nameData = Data(n.utf8)
            let sz = size.uint64Value
            let big = sz >= 0xFFFF_FFFF
            let local = self.offset
            let (t, d) = ZipStream.dos(date)
            var extra = Data()
            if big { extra.le16(1); extra.le16(16); extra.le64(sz); extra.le64(sz) }
            var h = Data()
            h.le32(0x0403_4B50)
            h.le16(big ? 45 : 20)
            h.le16(0x0800)
            h.le16(0)
            h.le16(t)
            h.le16(d)
            h.le32(crc)
            h.le32(big ? 0xFFFF_FFFF : UInt32(sz))
            h.le32(big ? 0xFFFF_FFFF : UInt32(sz))
            h.le16(UInt16(nameData.count))
            h.le16(UInt16(extra.count))
            h.append(nameData)
            h.append(extra)
            self.write(h) { ok in
                guard ok else { try? fh.close(); done(false); return }
                self.pump(fh, sz) { ok in
                    try? fh.close()
                    guard ok else { done(false); return }
                    self.q.async {
                        self.addCentral(name: nameData, crc: crc, size: sz, offset: local, time: t, date: d)
                        done(true)
                    }
                }
            }
        }
    }

    private func pump(_ fh: FileHandle, _ remaining: UInt64, _ done: @escaping (Bool) -> Void) {
        if remaining == 0 { done(true); return }
        let data = fh.readData(ofLength: Int(min(remaining, 262_144)))
        if data.isEmpty { done(false); return }
        write(data) { ok in
            guard ok else { done(false); return }
            self.q.async { self.pump(fh, remaining - UInt64(data.count), done) }
        }
    }

    private func addCentral(name: Data, crc: UInt32, size: UInt64, offset: UInt64, time: UInt16, date: UInt16) {
        let bigS = size >= 0xFFFF_FFFF
        let bigO = offset >= 0xFFFF_FFFF
        var extra = Data()
        if bigS || bigO {
            var body = Data()
            if bigS { body.le64(size); body.le64(size) }
            if bigO { body.le64(offset) }
            extra.le16(1)
            extra.le16(UInt16(body.count))
            extra.append(body)
        }
        var h = Data()
        h.le32(0x0201_4B50)
        h.le16(45)
        h.le16((bigS || bigO) ? 45 : 20)
        h.le16(0x0800)
        h.le16(0)
        h.le16(time)
        h.le16(date)
        h.le32(crc)
        h.le32(bigS ? 0xFFFF_FFFF : UInt32(size))
        h.le32(bigS ? 0xFFFF_FFFF : UInt32(size))
        h.le16(UInt16(name.count))
        h.le16(UInt16(extra.count))
        h.le16(0)
        h.le16(0)
        h.le16(0)
        h.le32(0)
        h.le32(bigO ? 0xFFFF_FFFF : UInt32(offset))
        h.append(name)
        h.append(extra)
        central.append(h)
        count += 1
    }

    func finish(_ done: @escaping (Bool) -> Void) {
        q.async {
            let cdOffset = self.offset
            let cdSize = UInt64(self.central.count)
            var tail = self.central
            if self.count >= 0xFFFF || cdOffset >= 0xFFFF_FFFF || cdSize >= 0xFFFF_FFFF {
                tail.le32(0x0606_4B50)
                tail.le64(44)
                tail.le16(45)
                tail.le16(45)
                tail.le32(0)
                tail.le32(0)
                tail.le64(self.count)
                tail.le64(self.count)
                tail.le64(cdSize)
                tail.le64(cdOffset)
                tail.le32(0x0706_4B50)
                tail.le32(0)
                tail.le64(cdOffset + cdSize)
                tail.le32(1)
            }
            let n16 = UInt16(min(self.count, 0xFFFF))
            tail.le32(0x0605_4B50)
            tail.le16(0)
            tail.le16(0)
            tail.le16(n16)
            tail.le16(n16)
            tail.le32(UInt32(min(cdSize, 0xFFFF_FFFF)))
            tail.le32(UInt32(min(cdOffset, 0xFFFF_FFFF)))
            tail.le16(0)
            self.write(tail) { ok in done(ok) }
        }
    }
}
