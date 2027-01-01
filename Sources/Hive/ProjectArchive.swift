import Foundation
import zlib

/// HivePack v1 is the six bytes HIVEPK, a big-endian UInt16 version, a big-endian
/// UInt32 decoded length and a single checksummed zlib stream containing project JSON.
enum ProjectArchive {
    private static let magic = Data("HIVEPK".utf8)
    private static let version: UInt16 = 1
    private static let headerSize = 12
    static let maximumSize = 256 * 1024 * 1024
    // zlib framing and an incompressible payload can exceed the JSON size.
    static let maximumFileSize = 257 * 1024 * 1024

    enum Failure: LocalizedError {
        case unsupportedVersion, tooLarge, corrupt, compression

        var errorDescription: String? {
            switch self {
            case .unsupportedVersion: "This compact project needs a newer version of Hive."
            case .tooLarge: "Hive supports up to 256 MiB of uncompressed project data."
            case .corrupt: "This compact Hive project is incomplete or damaged."
            case .compression: "Hive could not compress this project."
            }
        }
    }

    static func isArchive(_ data: Data) -> Bool { data.starts(with: magic) }

    static func encode(_ project: Project) throws -> Data {
        try project.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = try encoder.encode(project)
        guard json.count <= maximumSize else { throw Failure.tooLarge }
        var count = compressBound(UInt(json.count))
        var result = magic
        withUnsafeBytes(of: version.bigEndian) { result.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(json.count).bigEndian) { result.append(contentsOf: $0) }
        result.count = headerSize + Int(count)
        let status = result.withUnsafeMutableBytes { destination in
            json.withUnsafeBytes { source in
                compress2(
                    destination.bindMemory(to: UInt8.self).baseAddress?.advanced(by: headerSize),
                    &count, source.bindMemory(to: UInt8.self).baseAddress,
                    UInt(source.count), Z_BEST_COMPRESSION)
            }
        }
        guard status == Z_OK else { throw Failure.compression }
        result.count = headerSize + Int(count)
        return result
    }

    static func decode(_ data: Data) throws -> Project {
        let project = try JSONDecoder().decode(Project.self, from: json(data))
        try project.validate()
        return project
    }

    /// The project JSON inside a .hive or .hivepack file. Lint decodes it
    /// without validation so it can report every problem with its location.
    static func json(_ data: Data) throws -> Data {
        let packed = isArchive(data)
        guard data.count <= (packed ? maximumFileSize : maximumSize) else { throw Failure.tooLarge }
        return packed ? try inflateProject(data) : data
    }

    private static func inflateProject(_ data: Data) throws -> Data {
        guard data.count > headerSize else { throw Failure.corrupt }
        return try data.withUnsafeBytes { source in
            let format = UInt16(bigEndian: source.loadUnaligned(fromByteOffset: 6, as: UInt16.self))
            guard format == version else { throw Failure.unsupportedVersion }
            let size = Int(UInt32(bigEndian: source.loadUnaligned(fromByteOffset: 8, as: UInt32.self)))
            guard size > 0 else { throw Failure.corrupt }
            guard size <= maximumSize else { throw Failure.tooLarge }
            let length = UInt(source.count - headerSize)
            guard length <= compressBound(UInt(size)) else { throw Failure.corrupt }
            var used = length
            var decoded = UInt(size)
            var output = Data(count: size)
            let status = output.withUnsafeMutableBytes { destination in
                uncompress2(
                    destination.bindMemory(to: UInt8.self).baseAddress, &decoded,
                    source.bindMemory(to: UInt8.self).baseAddress?.advanced(by: headerSize), &used)
            }
            guard status == Z_OK, decoded == size, used == length else { throw Failure.corrupt }
            return output
        }
    }
}
