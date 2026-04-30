import Foundation

enum SimpleZipArchive {
    static func createArchive(from files: [URL], to destination: URL) throws {
        var archive = Data()
        var centralDirectory = Data()
        var localOffset: UInt32 = 0
        var entryCount: UInt16 = 0

        for fileURL in files {
            let fileName = fileURL.lastPathComponent
            guard let nameData = fileName.data(using: .utf8) else { continue }
            guard nameData.count <= Int(UInt16.max) else { continue }

            let payload = try Data(contentsOf: fileURL)
            guard payload.count <= Int(UInt32.max) else { continue }

            let crc = CRC32.checksum(payload)
            let payloadSize = UInt32(payload.count)
            let nameSize = UInt16(nameData.count)

            let localHeaderOffset = localOffset
            archive.appendLE(UInt32(0x04034b50))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(crc)
            archive.appendLE(payloadSize)
            archive.appendLE(payloadSize)
            archive.appendLE(nameSize)
            archive.appendLE(UInt16(0))
            archive.append(nameData)
            archive.append(payload)

            centralDirectory.appendLE(UInt32(0x02014b50))
            centralDirectory.appendLE(UInt16(20))
            centralDirectory.appendLE(UInt16(20))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(crc)
            centralDirectory.appendLE(payloadSize)
            centralDirectory.appendLE(payloadSize)
            centralDirectory.appendLE(nameSize)
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt32(0))
            centralDirectory.appendLE(localHeaderOffset)
            centralDirectory.append(nameData)

            localOffset += UInt32(30 + nameData.count + payload.count)
            entryCount += 1
        }

        let centralSize = UInt32(centralDirectory.count)
        let centralOffset = UInt32(archive.count)
        archive.append(centralDirectory)

        archive.appendLE(UInt32(0x06054b50))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(0))
        archive.appendLE(entryCount)
        archive.appendLE(entryCount)
        archive.appendLE(centralSize)
        archive.appendLE(centralOffset)
        archive.appendLE(UInt16(0))

        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        try archive.write(to: destination, options: .atomic)
    }
}

private enum CRC32 {
    private static let table: [UInt32] = {
        (0..<256).map { value in
            var c = UInt32(value)
            for _ in 0..<8 {
                if (c & 1) == 1 {
                    c = 0xEDB88320 ^ (c >> 1)
                } else {
                    c >>= 1
                }
            }
            return c
        }
    }()

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = table[index] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { bytes in
            append(bytes.bindMemory(to: UInt8.self))
        }
    }

    mutating func appendLE(_ value: UInt32) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { bytes in
            append(bytes.bindMemory(to: UInt8.self))
        }
    }
}
