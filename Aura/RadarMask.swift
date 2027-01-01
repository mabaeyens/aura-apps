import CoreGraphics

/// AEMET's radar layer paints everything out of the radar's reach near-white, which on a dark map reads as
/// fog. This turns that mask into a light shade, leaving the echoes as they are.
nonisolated enum RadarMask {
    /// The mask's colour as published, and how dense it is against how dense the shade that replaces it is.
    private static let colour = (red: 239, green: 242, blue: 249)
    private static let publishedAlpha = 179
    private static let shadeAlpha = 90

    static func dimmed(_ image: CGImage) -> CGImage {
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        for offset in stride(from: 0, to: width * height * 4, by: 4) {
            let alpha = Int(pixels[offset + 3])
            guard alpha > 0, alpha <= publishedAlpha else { continue }
            // The stored values are already multiplied by the alpha; the edge of the mask keeps its colour.
            if abs(Int(pixels[offset]) - colour.red * alpha / 255) <= 4,
               abs(Int(pixels[offset + 1]) - colour.green * alpha / 255) <= 4,
               abs(Int(pixels[offset + 2]) - colour.blue * alpha / 255) <= 4 {
                pixels[offset] = 0
                pixels[offset + 1] = 0
                pixels[offset + 2] = 0
                pixels[offset + 3] = UInt8(alpha * shadeAlpha / publishedAlpha)
            }
        }
        return context.makeImage() ?? image
    }
}
