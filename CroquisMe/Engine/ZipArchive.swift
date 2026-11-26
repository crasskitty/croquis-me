import Compression
import Foundation

/// A small ZIP reader (stored and deflate entries) and writer (stored entries).
/// Procreate .brush, .brushset and .swatches files are ZIPs, and so is the app's own .croquisme document.
struct ZipArchive {
    struct Entry {
        var path: String
        var method: UInt16
        var compressedSize: Int
        var uncompressedSize: Int
        var localHeaderOffset: Int
        var isDirectory: Bool { path.hasSuffix("/") }
    }

    enum ZipError: LocalizedError {
        case notZip, damaged(String), unsupportedMethod(UInt16), tooLarge

        var errorDescription: String? {
            switch self {
            case .notZip: return "This file is not a ZIP archive."
            case .damaged(let detail): return "The archive is damaged (\(detail))."
            case .unsupportedMethod(let method): return "The archive uses compression method \(method), which is not supported."
            case .tooLarge: return "The archive is too large."
            }
        }
    }

    static let maxEntrySize = 256 * 1024 * 1024

    let data: Data
    private(set) var entries: [Entry] = []

    init(data: Data) throws {
        self.data = data
        guard data.count >= 22 else { throw ZipError.notZip }
        // Find the end-of-central-directory record from the end.
        var eocd = -1
        var index = data.count - 22
        let lowest = max(0, data.count - 22 - 65_535)
        while index >= lowest {
            if readUInt32(index) == 0x0605_4B50 { eocd = index; break }
            index -= 1
        }
        guard eocd >= 0 else { throw ZipError.notZip }
        let count = Int(readUInt16(eocd + 10))
        var offset = Int(readUInt32(eocd + 16))
        for _ in 0..<count {
            guard offset + 46 <= data.count, readUInt32(offset) == 0x0201_4B50 else { throw ZipError.damaged("central directory") }
            let method = readUInt16(offset + 10)
            let compressed = Int(readUInt32(offset + 20))
            let uncompressed = Int(readUInt32(offset + 24))
            let nameLength = Int(readUInt16(offset + 28))
            let extraLength = Int(readUInt16(offset + 30))
            let commentLength = Int(readUInt16(offset + 32))
            let localOffset = Int(readUInt32(offset + 42))
            guard offset + 46 + nameLength <= data.count else { throw ZipError.damaged("name") }
            let nameData = data.subdata(in: (data.startIndex + offset + 46)..<(data.startIndex + offset + 46 + nameLength))
            let name = String(data: nameData, encoding: .utf8) ?? String(decoding: nameData, as: UTF8.self)
            entries.append(Entry(path: name, method: method, compressedSize: compressed, uncompressedSize: uncompressed, localHeaderOffset: localOffset))
            offset += 46 + nameLength + extraLength + commentLength
        }
    }

    func entry(named path: String) -> Entry? {
        entries.first { $0.path == path } ?? entries.first { $0.path.lowercased() == path.lowercased() }
    }

    /// Entries whose last path component matches, e.g. every "Brush.archive" in a brushset.
    func entries(withFileName name: String) -> [Entry] {
        entries.filter { ($0.path as NSString).lastPathComponent.lowercased() == name.lowercased() && !$0.path.hasPrefix("__MACOSX") }
    }

    func contents(of entry: Entry) throws -> Data {
        guard entry.uncompressedSize <= Self.maxEntrySize else { throw ZipError.tooLarge }
        let header = entry.localHeaderOffset
        guard header + 30 <= data.count, readUInt32(header) == 0x0403_4B50 else { throw ZipError.damaged("local header") }
        let start = header + 30 + Int(readUInt16(header + 26)) + Int(readUInt16(header + 28))
        guard start + entry.compressedSize <= data.count else { throw ZipError.damaged("entry bounds") }
        let raw = data.subdata(in: (data.startIndex + start)..<(data.startIndex + start + entry.compressedSize))
        switch entry.method {
        case 0: return raw
        case 8: return try Self.inflate(raw, expectedSize: entry.uncompressedSize)
        default: throw ZipError.unsupportedMethod(entry.method)
        }
    }

    func contents(of path: String) throws -> Data? {
        guard let entry = entry(named: path) else { return nil }
        return try contents(of: entry)
    }

    /// Raw DEFLATE (what ZIP uses) via the Compression framework's ZLIB algorithm, which is raw RFC 1951.
    static func inflate(_ input: Data, expectedSize: Int) throws -> Data {
        if expectedSize == 0 { return Data() }
        var output = Data(count: expectedSize)
        let written = output.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) -> Int in
            input.withUnsafeBytes { (inp: UnsafeRawBufferPointer) -> Int in
                compression_decode_buffer(
                    out.bindMemory(to: UInt8.self).baseAddress!, expectedSize,
                    inp.bindMemory(to: UInt8.self).baseAddress!, input.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expectedSize else { throw ZipError.damaged("inflate wrote \(written) of \(expectedSize) bytes") }
        return output
    }

    private func readUInt16(_ offset: Int) -> UInt16 {
        let i = data.startIndex + offset
        return UInt16(data[i]) | UInt16(data[i + 1]) << 8
    }

    private func readUInt32(_ offset: Int) -> UInt32 {
        let i = data.startIndex + offset
        return UInt32(data[i]) | UInt32(data[i + 1]) << 8 | UInt32(data[i + 2]) << 16 | UInt32(data[i + 3]) << 24
    }

    // MARK: - Writing (stored, no compression; PNGs are already compressed)

    static func write(_ files: [(path: String, data: Data)]) -> Data {
        var out = Data()
        var central = Data()
        func u16(_ v: Int, into d: inout Data) { var x = UInt16(truncatingIfNeeded: v).littleEndian; d.append(Data(bytes: &x, count: 2)) }
        func u32(_ v: Int, into d: inout Data) { var x = UInt32(truncatingIfNeeded: v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
        for file in files {
            let name = Data(file.path.utf8)
            let crc = Int(CRC32.checksum(file.data))
            let offset = out.count
            u32(0x0403_4B50, into: &out); u16(20, into: &out); u16(0x0800, into: &out); u16(0, into: &out)
            u16(0, into: &out); u16(0x21, into: &out)
            u32(crc, into: &out); u32(file.data.count, into: &out); u32(file.data.count, into: &out)
            u16(name.count, into: &out); u16(0, into: &out)
            out.append(name); out.append(file.data)

            u32(0x0201_4B50, into: &central); u16(20, into: &central); u16(20, into: &central); u16(0x0800, into: &central); u16(0, into: &central)
            u16(0, into: &central); u16(0x21, into: &central)
            u32(crc, into: &central); u32(file.data.count, into: &central); u32(file.data.count, into: &central)
            u16(name.count, into: &central); u16(0, into: &central); u16(0, into: &central); u16(0, into: &central); u16(0, into: &central)
            u32(0, into: &central); u32(offset, into: &central)
            central.append(name)
        }
        let centralOffset = out.count
        out.append(central)
        u32(0x0605_4B50, into: &out); u16(0, into: &out); u16(0, into: &out)
        u16(files.count, into: &out); u16(files.count, into: &out)
        u32(central.count, into: &out); u32(centralOffset, into: &out); u16(0, into: &out)
        return out
    }
}

enum CRC32 {
    static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var c = UInt32(index)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            for byte in bytes { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        }
        return crc ^ 0xFFFF_FFFF
    }
}
