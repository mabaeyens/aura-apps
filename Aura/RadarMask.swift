import CoreGraphics

/// AEMET's radar layer paints everything out of the radar's reach near-white, with a hard edge that turns
/// ragged once the picture is scaled. That paint is removed here, and the app draws the range circle itself.
nonisolated enum RadarMask {
    static func removed(from image: CGImage) -> CGImage {
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        for offset in stride(from: 0, to: width * height * 4, by: 4) {
            let alpha = Int(pixels[offset + 3])
            guard alpha > 0 else { continue }
            // Echoes are saturated colours. The paint is near-white, and scaling leaves greys of every density
            // around its edge. The stored values are already multiplied by the alpha.
            let red = Int(pixels[offset]), green = Int(pixels[offset + 1]), blue = Int(pixels[offset + 2])
            if (max(red, green, blue) - min(red, green, blue)) * 100 <= alpha * 20 {
                pixels[offset] = 0
                pixels[offset + 1] = 0
                pixels[offset + 2] = 0
                pixels[offset + 3] = 0
            }
        }
        return context.makeImage() ?? image
    }
}
