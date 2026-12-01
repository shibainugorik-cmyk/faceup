import UIKit

extension UIImage {
    /// Поворачивает фото «как надо» (.up) и уменьшает до maxDimension
    func normalized(maxDimension: CGFloat) -> UIImage {
        let scale = min(1, maxDimension / max(size.width, size.height))
        let newSize = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

/// Плёночное зерно — считается прямо на телефоне, мгновенно и бесплатно
enum Grain {
    static func apply(_ image: UIImage, amount: Double) -> UIImage {
        guard amount > 0.001, let cg = image.cgImage else { return image }
        let w = cg.width, h = cg.height, bpr = w * 4
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return image }
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        var pixels = [UInt8](repeating: 0, count: bpr * h)

        let drawn = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: bpr, space: cs, bitmapInfo: info) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return image }

        // Монохромное зерно с мягким (треугольным) распределением, макс. ±28 уровней
        let amp = amount * 28
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        pixels.withUnsafeMutableBufferPointer { p in
            var i = 0
            let n = p.count
            while i < n {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let r1 = Double((seed >> 40) & 0xFFFF) / 65535.0
                let r2 = Double((seed >> 20) & 0xFFFF) / 65535.0
                let delta = Int(((r1 + r2) - 1.0) * amp)
                p[i] = UInt8(clamping: Int(p[i]) + delta)
                p[i + 1] = UInt8(clamping: Int(p[i + 1]) + delta)
                p[i + 2] = UInt8(clamping: Int(p[i + 2]) + delta)
                i += 4
            }
        }

        let result = pixels.withUnsafeMutableBytes { buf -> CGImage? in
            CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                      bytesPerRow: bpr, space: cs, bitmapInfo: info)?.makeImage()
        }
        return result.map { UIImage(cgImage: $0) } ?? image
    }
}
