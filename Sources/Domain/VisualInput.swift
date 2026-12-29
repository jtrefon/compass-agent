import Foundation
import ImageIO
import UniformTypeIdentifiers

struct VisualInput: Sendable, Equatable {
    let png: Data
    let width: Int

    private static let invalid = ToolError.executionFailed("Choose a still PNG, JPEG, TIFF or HEIC under 16 MiB and 32 megapixels.")

    init(data: Data) throws {
        guard data.count <= 16 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              [UTType.png, .jpeg, .heic, .tiff].contains(where: { $0.identifier == type }),
              CGImageSourceGetCount(source) == 1,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              height > 0, width > 0, width <= 32_000_000 / height,
              let frame = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1280
              ] as CFDictionary) else { throw Self.invalid }
        try self.init(frame)
    }

    init(_ frame: CGImage) throws {
        let scale = min(1, 1280 / Double(max(frame.width, frame.height)))
        width = max(1, Int(Double(frame.width) * scale))
        let height = max(1, Int(Double(frame.height) * scale))
        let bytes = NSMutableData()
        guard let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ),
              let output = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
        else { throw Self.invalid }
        context.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { throw Self.invalid }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw Self.invalid }
        png = bytes as Data
    }

    static func validateWeights(in directory: URL) throws {
        let index = try Data(contentsOf: directory.appendingPathComponent("model.safetensors.index.json"))
        let files = try JSONDecoder().decode(Index.self, from: index)
        let shards = Set(files.weightMap.filter { $0.key.hasPrefix("vision_tower.") }.values)
        guard !shards.isEmpty, shards.allSatisfy({ name in
            name == "model.safetensors" && FileManager.default.isReadableFile(atPath: directory.appendingPathComponent(name).path)
        }) else {
            throw ToolError.executionFailed("Vision weights are missing.")
        }
    }

    private struct Index: Decodable {
        let weightMap: [String: String]
        enum CodingKeys: String, CodingKey { case weightMap = "weight_map" }
    }
}
