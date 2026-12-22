// A picture's pixels written as a PNG file, not compressed: for a view that has pixels to show where
// an SVG takes files.
import Foundation

public enum PNG {
    private static let crcTable: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1
        }
        return value
    }

    private static func crc(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        bytes.withUnsafeBufferPointer { bytes in
            crcTable.withUnsafeBufferPointer { table in
                for byte in bytes {
                    crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
                }
            }
        }
        return crc ^ 0xFFFF_FFFF
    }

    private static func big(_ value: UInt32) -> [UInt8] {
        [UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
    }

    private static func chunk(_ kind: String, _ data: [UInt8]) -> [UInt8] {
        let body = Array(kind.utf8) + data
        return big(UInt32(data.count)) + body + big(crc(body))
    }

    /// `rgba`: row by row from the top, 4 bytes a pixel.
    public static func file(rgba: Data, width: Int, height: Int) -> Data? {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else { return nil }
        let row = width * 4
        // Each row after a byte that says it's as it is.
        var lines = [UInt8](repeating: 0, count: (row + 1) * height)
        rgba.withUnsafeBytes { (pixels: UnsafeRawBufferPointer) in
            lines.withUnsafeMutableBytes { lines in
                for y in 0..<height {
                    lines.baseAddress!.advanced(by: y * (row + 1) + 1)
                        .copyMemory(from: pixels.baseAddress!.advanced(by: y * row), byteCount: row)
                }
            }
        }
        var a: UInt32 = 1
        var b: UInt32 = 0
        lines.withUnsafeBufferPointer { lines in
            var index = 0
            while index < lines.count {
                // As many as can be added before the sums must be brought back under the modulus.
                let end = min(index + 5552, lines.count)
                while index < end {
                    a &+= UInt32(lines[index])
                    b &+= a
                    index += 1
                }
                a %= 65521
                b %= 65521
            }
        }
        var stream: [UInt8] = [0x78, 0x01]
        stream.reserveCapacity(lines.count + lines.count / 65535 * 5 + 16)
        var index = 0
        while index < lines.count {
            let count = min(65535, lines.count - index)
            let last: UInt8 = index + count == lines.count ? 1 : 0
            stream += [last, UInt8(count & 0xFF), UInt8(count >> 8), UInt8(~count & 0xFF), UInt8((~count >> 8) & 0xFF)]
            stream += lines[index..<(index + count)]
            index += count
        }
        stream += big((b << 16) | a)
        var file: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        file += chunk("IHDR", big(UInt32(width)) + big(UInt32(height)) + [8, 6, 0, 0, 0])
        file += chunk("IDAT", stream)
        file += chunk("IEND", [])
        return Data(file)
    }
}
