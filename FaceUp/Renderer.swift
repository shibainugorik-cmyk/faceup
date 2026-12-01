import CoreImage
import UIKit

struct RenderInput: @unchecked Sendable {
    let image: UIImage
    let face: Face?
    let personMask: CIImage?
    let values: [Tool: Double]
}

final class Renderer: @unchecked Sendable {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let skinCube: Data = Renderer.makeSkinCube()

    func render(_ input: RenderInput) -> CGImage? {
        guard let cg = input.image.cgImage else { return nil }
        let size = CGSize(width: cg.width, height: cg.height)
        let values = input.values
        let v: (Tool) -> CGFloat = { CGFloat(values[$0] ?? 0) }

        let base = CIImage(cgImage: cg)
        let extent = base.extent
        var img = base
        var ops: [WarpOp] = []

        if let normalized = input.face {
            let face = normalized.scaled(to: size)
            let masks = FaceMasks(face: face, size: size, base: base,
                                  personMask: input.personMask, skinCube: skinCube)
            let result = applyLooks(base, masks, v)
            img = result.image
            ops = WarpBuilder.ops(face, v, volume: result.volume)
        }

        guard var out = context.createCGImage(img, from: extent) else { return nil }
        if !ops.isEmpty { out = Warper.apply(out, ops: ops) }

        let noise = v(.noise)
        if noise > 0,
           let noisy = context.createCGImage(Renderer.addNoise(CIImage(cgImage: out), amount: noise), from: extent) {
            out = noisy
        }
        return out
    }

    // MARK: - Цвет, ретушь, макияж, импрессии

    private func applyLooks(_ input: CIImage, _ m: FaceMasks, _ v: (Tool) -> CGFloat) -> (image: CIImage, volume: CGFloat) {
        var img = input
        let f = m.f
        let fw = f.faceWidth

        var brushing = v(.hairBrushing)
        var volume = v(.hairVolume)
        var smooth = v(.smoothness)
        var eyeBright: CGFloat = 0
        var blush: CGFloat = 0
        var hairTint: (CIColor, CGFloat)? = nil
        var hairExposure: CGFloat = 0
        var lipTint: (CIColor, CGFloat)? = nil
        var grade: ((CIImage) -> CIImage)? = nil
        var gradeAmount: CGFloat = 0

        // Импрессия (одна активная)
        let active = Tool.impressions.map { ($0, v($0)) }.max(by: { $0.1 < $1.1 })
        if let active = active, active.1 > 0 {
            let a = active.1
            gradeAmount = a
            switch active.0 {
            case .impFresh:
                brushing += 0.4 * a
                eyeBright += 0.35 * a
                grade = { $0.exposure(0.22).vibrance(0.35).channels(r: 0.98, g: 1.0, b: 1.04) }
            case .impCute:
                blush += 0.6 * a
                volume += 0.3 * a
                grade = { $0.channels(r: 1.04, g: 1.0, b: 1.01).controls(brightness: 0.02).glow(radius: fw * 0.05, amount: 0.3) }
            case .impMuse:
                volume += 0.5 * a
                hairExposure -= 0.2 * a
                grade = { $0.controls(saturation: 0.7, contrast: 0.92).channels(r: 0.94, g: 0.95, b: 0.98, bias: 0.04) }
            case .impSilk:
                brushing += 1.0 * a
                smooth += 0.4 * a
                grade = { $0.glow(radius: fw * 0.06, amount: 0.35).controls(contrast: 0.93) }
            case .impCharm:
                volume += 0.3 * a
                hairTint = (CIColor(red: 1.0, green: 0.8, blue: 0.5), 0.4 * a)
                grade = { $0.channels(r: 1.06, g: 1.02, b: 0.9).controls(contrast: 1.08).vignette(0.8) }
            case .impPassion:
                volume += 0.4 * a
                lipTint = (CIColor(red: 0.75, green: 0.05, blue: 0.12), 0.6 * a)
                hairTint = (CIColor(red: 0.6, green: 0.1, blue: 0.12), 0.35 * a)
                grade = { $0.controls(saturation: 1.2, contrast: 1.15).channels(r: 1.06, g: 0.97, b: 0.97).vignette(1.0) }
            default:
                break
            }
        }

        // ── Кожа ──
        if smooth > 0 {
            let s = img.mixed(with: img.blurred(fw * 0.014), 0.85).controls(brightness: 0.015)
            img = img.blend(s, mask: m.faceSkin, amount: min(1, smooth))
        }
        let tan = v(.tan)
        if tan > 0 {
            let tanned = img.channels(r: 0.96, g: 0.84, b: 0.68).controls(saturation: 1.12, contrast: 1.04)
            img = img.blend(tanned, mask: m.bodySkin, amount: tan)
        }

        // ── Макияж ──
        let base = v(.makeupBase)
        if base > 0 {
            let even = img.mixed(with: img.blurred(fw * 0.02), 0.55)
                .controls(saturation: 0.93, brightness: 0.025)
                .channels(r: 1.01, g: 1.0, b: 0.98)
            img = img.blend(even, mask: m.faceSkin, amount: 0.85 * base)
        }
        let smoothMakeup = v(.makeupSmooth)
        if smoothMakeup > 0 {
            let s = img.mixed(with: img.blurred(fw * 0.018), 0.9).glow(radius: fw * 0.03, amount: 0.25)
            img = img.blend(s, mask: m.faceSkin, amount: smoothMakeup)
        }
        let refined = v(.makeupRefined)
        if refined > 0 {
            let shadow = img.blendMode("CIMultiplyBlendMode", color: CIColor(red: 0.78, green: 0.66, blue: 0.58))
            img = img.blend(shadow, mask: m.contourShadow, amount: 0.75 * refined)
            img = img.blend(shadow, mask: m.cheekShadow, amount: 0.7 * refined)
            let light = img.exposure(0.4)
            img = img.blend(light, mask: m.contourHighlight, amount: 0.55 * refined)
            img = img.blend(light, mask: m.cheekHighlight, amount: 0.45 * refined)
        }
        let eyesMakeup = v(.makeupEyes)
        if eyesMakeup > 0 {
            img = img.blend(img.blendMode("CIMultiplyBlendMode", color: CIColor(red: 0.80, green: 0.62, blue: 0.62)),
                            mask: m.eyeShadow, amount: 0.7 * eyesMakeup)
            img = img.blend(img.blendMode("CIMultiplyBlendMode", color: CIColor(red: 0.22, green: 0.18, blue: 0.18)),
                            mask: m.eyeLiner, amount: 0.85 * eyesMakeup)
            eyeBright += 0.6 * eyesMakeup
        }
        if eyeBright > 0 {
            img = img.blend(img.exposure(0.25).controls(contrast: 1.1), mask: m.eyes, amount: eyeBright)
        }
        let gloss = v(.makeupGloss)
        if gloss > 0 {
            img = img.blend(img.blendMode("CISoftLightBlendMode", color: CIColor(red: 0.85, green: 0.25, blue: 0.38)),
                            mask: m.lips, amount: 0.55 * gloss)
            img = img.blend(img.controls(saturation: 1.2), mask: m.lips, amount: 0.6 * gloss)
            img = img.blend(img.exposure(0.7), mask: m.lipHighlights, amount: 0.8 * gloss)
        }

        // ── Черты ──
        let cheek = v(.cheekbones)
        if cheek > 0 {
            img = img.blend(img.exposure(0.3), mask: m.cheekHighlight, amount: 0.5 * cheek)
            img = img.blend(img.blendMode("CIMultiplyBlendMode", color: CIColor(red: 0.80, green: 0.68, blue: 0.60)),
                            mask: m.cheekShadow, amount: 0.6 * cheek)
        }
        let groomed = v(.groomedLips)
        if groomed > 0 {
            let l = img.mixed(with: img.blurred(f.mouthWidth * 0.03), 0.7).controls(saturation: 1.15, contrast: 1.05)
            img = img.blend(l, mask: m.lips, amount: 0.8 * groomed)
        }
        if blush > 0 {
            img = img.blend(img.blendMode("CISoftLightBlendMode", color: CIColor(red: 0.95, green: 0.45, blue: 0.55)),
                            mask: m.blush, amount: blush)
        }
        if let lipTint = lipTint {
            img = img.blend(img.blendMode("CISoftLightBlendMode", color: lipTint.0), mask: m.lips, amount: lipTint.1)
        }

        // ── Волосы ──
        if brushing > 0 {
            let brushed = img.mixed(with: img.blurred(fw * 0.012), 0.7)
                .controls(saturation: 1.08, brightness: 0.02, contrast: 1.2)
            img = img.blend(brushed, mask: m.hair, amount: min(1, brushing))
        }
        if let hairTint = hairTint {
            img = img.blend(img.blendMode("CISoftLightBlendMode", color: hairTint.0), mask: m.hair, amount: hairTint.1)
        }
        if hairExposure != 0 {
            img = img.blend(img.exposure(hairExposure * 2.5).controls(saturation: 1.1), mask: m.hair, amount: 1)
        }

        // ── Общий тон импрессии ──
        if let grade = grade, gradeAmount > 0 {
            img = img.mixed(with: grade(img).cropped(to: img.extent), gradeAmount)
        }

        return (img, volume)
    }

    // MARK: - Шум

    static func addNoise(_ img: CIImage, amount: CGFloat) -> CIImage {
        let ext = img.extent
        let grain = max(1, ext.width / 1000)
        guard let random = CIFilter(name: "CIRandomGenerator")?.outputImage else { return img }
        let a = amount * 0.45
        let noise = random
            .transformed(by: CGAffineTransform(scaleX: grain, y: grain))
            .cropped(to: ext)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: a * 0.33, y: a * 0.33, z: a * 0.34, w: 0),
                "inputGVector": CIVector(x: a * 0.33, y: a * 0.33, z: a * 0.34, w: 0),
                "inputBVector": CIVector(x: a * 0.33, y: a * 0.33, z: a * 0.34, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0.5 - a * 0.5, y: 0.5 - a * 0.5, z: 0.5 - a * 0.5, w: 1)
            ])
        return noise.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: img]).cropped(to: ext)
    }

    // MARK: - Таблица «цвет кожи» (YCbCr)

    static func makeSkinCube() -> Data {
        let n = 32
        var data = [Float](repeating: 0, count: n * n * n * 4)
        func soft(_ v: Float, _ lo: Float, _ hi: Float, _ edge: Float) -> Float {
            let d = min(v - (lo - edge), (hi + edge) - v) / (2 * edge)
            return min(1, max(0, d))
        }
        var i = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let R = Float(r) / Float(n - 1) * 255
                    let G = Float(g) / Float(n - 1) * 255
                    let B = Float(b) / Float(n - 1) * 255
                    let y = 0.299 * R + 0.587 * G + 0.114 * B
                    let cb = 128 - 0.168736 * R - 0.331264 * G + 0.5 * B
                    let cr = 128 + 0.5 * R - 0.418688 * G - 0.081312 * B
                    let s = soft(cb, 77, 127, 6) * soft(cr, 133, 173, 6) * min(1, max(0, (y - 35) / 20))
                    data[i] = s; data[i + 1] = s; data[i + 2] = s; data[i + 3] = 1
                    i += 4
                }
            }
        }
        return data.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}
