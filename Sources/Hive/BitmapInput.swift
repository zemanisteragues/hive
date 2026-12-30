import Foundation
import ImageIO

/// Inspect image metadata before ImageIO creates a bitmap, including artwork
/// embedded in a project opened directly in HiveKit.
enum BitmapInput {
    static let maximumBytes = 64 * 1024 * 1024
    static let maximumPixels = 67_108_864

    struct TooLarge: LocalizedError {
        var errorDescription: String? { "Use an image of at most 67 megapixels." }
    }

    static func validate(width: Int, height: Int) throws {
        guard width > 0, height > 0 else { throw CocoaError(.fileReadCorruptFile) }
        guard width <= maximumPixels / height else { throw TooLarge() }
    }

    static func source(_ data: Data) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw CocoaError(.fileReadCorruptFile) }
        try validate(width: width, height: height)
        return source
    }
}
