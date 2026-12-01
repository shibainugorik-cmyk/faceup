import UIKit
import CoreImage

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

extension CIImage {
    func blurred(_ sigma: CGFloat) -> CIImage {
        guard sigma > 0.3 else { return self }
        return clampedToExtent().applyingGaussianBlur(sigma: Double(sigma)).cropped(to: extent)
    }

    func controls(saturation: CGFloat = 1, brightness: CGFloat = 0, contrast: CGFloat = 1) -> CIImage {
        applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: saturation,
            kCIInputBrightnessKey: brightness,
            kCIInputContrastKey: contrast
        ])
    }

    func exposure(_ ev: CGFloat) -> CIImage {
        applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: ev])
    }

    func vibrance(_ amount: CGFloat) -> CIImage {
        applyingFilter("CIVibrance", parameters: ["inputAmount": amount])
    }

    /// Умножение каналов + сдвиг (bias)
    func channels(r: CGFloat, g: CGFloat, b: CGFloat, bias: CGFloat = 0) -> CIImage {
        applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0)
        ])
    }

    /// Плавный переход к другому изображению (t = 0…1)
    func mixed(with other: CIImage, _ t: CGFloat) -> CIImage {
        guard t > 0.001 else { return self }
        return applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: other,
            kCIInputTimeKey: min(1, t)
        ]).cropped(to: extent)
    }

    /// Накладывает effect поверх self по маске с силой amount
    func blend(_ effect: CIImage, mask: CIImage, amount: CGFloat) -> CIImage {
        guard amount > 0.001 else { return self }
        let a = min(1, amount)
        let m = a >= 0.999 ? mask : mask.channels(r: a, g: a, b: a)
        return effect.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: self,
            kCIInputMaskImageKey: m
        ]).cropped(to: extent)
    }

    /// Режим наложения сплошного цвета (CIMultiplyBlendMode, CISoftLightBlendMode …)
    func blendMode(_ name: String, color: CIColor) -> CIImage {
        CIImage(color: color).cropped(to: extent)
            .applyingFilter(name, parameters: [kCIInputBackgroundImageKey: self])
            .cropped(to: extent)
    }

    func times(_ other: CIImage) -> CIImage {
        applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: other]).cropped(to: extent)
    }

    var inverted: CIImage { applyingFilter("CIColorInvert") }

    func glow(radius: CGFloat, amount: CGFloat) -> CIImage {
        let screen = blurred(radius).applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: self])
        return mixed(with: screen.cropped(to: extent), amount)
    }

    func vignette(_ intensity: CGFloat) -> CIImage {
        applyingFilter("CIVignetteEffect", parameters: [
            kCIInputCenterKey: CIVector(x: extent.midX, y: extent.midY),
            kCIInputRadiusKey: min(extent.width, extent.height) * 0.6,
            kCIInputIntensityKey: intensity,
            "inputFalloff": 0.6
        ]).cropped(to: extent)
    }
}
