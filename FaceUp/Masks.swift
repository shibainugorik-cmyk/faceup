import CoreImage
import CoreGraphics

enum MaskPainter {
    /// Рисует чёрно-белую маску (белое = эффект) в координатах с началом слева сверху
    static func make(_ size: CGSize, blur: CGFloat, _ draw: (CGContext) -> Void) -> CIImage {
        let w = max(1, Int(size.width)), h = max(1, Int(size.height))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
        }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.setStrokeColor(gray: 1, alpha: 1)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        draw(ctx)
        guard let cg = ctx.makeImage() else {
            return CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return CIImage(cgImage: cg).blurred(blur)
    }

    static func ellipse(_ c: CGContext, center: CGPoint, w: CGFloat, h: CGFloat, angle: CGFloat = 0) {
        c.saveGState()
        c.translateBy(x: center.x, y: center.y)
        c.rotate(by: angle)
        c.addEllipse(in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        c.fillPath()
        c.restoreGState()
    }
}

/// Все маски для одного кадра. Создаются лениво — только те, что нужны.
final class FaceMasks {
    let f: Face
    let size: CGSize
    let base: CIImage
    let person: CIImage?
    let skinCube: Data

    init(face: Face, size: CGSize, base: CIImage, personMask: CIImage?, skinCube: Data) {
        self.f = face
        self.size = size
        self.base = base
        self.skinCube = skinCube
        if let m = personMask, m.extent.width > 0, m.extent.height > 0 {
            person = m.transformed(by: CGAffineTransform(scaleX: size.width / m.extent.width,
                                                          y: size.height / m.extent.height))
                .cropped(to: base.extent)
        } else {
            person = nil
        }
    }

    private func paint(blur: CGFloat, _ draw: (CGContext) -> Void) -> CIImage {
        MaskPainter.make(size, blur: blur, draw)
    }

    private var sides: [CGFloat] { [-1, 1] }

    // MARK: Кожа

    /// Пиксели «цвета кожи» по всему кадру
    lazy var skinTone: CIImage = self.base
        .applyingFilter("CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": 32,
            "inputCubeData": self.skinCube,
            "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB)!
        ])
        .blurred(self.f.faceWidth * 0.01)

    /// Кожа тела (для загара)
    lazy var bodySkin: CIImage = {
        if let p = self.person { return self.skinTone.times(p) }
        return self.skinTone
    }()

    /// Овал лица целиком
    lazy var oval: CIImage = self.paint(blur: self.f.faceWidth * 0.03) { c in
        c.addPath(self.f.ovalPath(scale: 0.97))
        c.fillPath()
    }

    /// Кожа лица без глаз, бровей и губ
    lazy var faceSkin: CIImage = self.paint(blur: self.f.faceWidth * 0.025) { c in
        let f = self.f
        c.addPath(f.ovalPath(scale: 0.97))
        c.fillPath()
        c.setFillColor(gray: 0, alpha: 1)
        c.setStrokeColor(gray: 0, alpha: 1)
        for eye in f.eyes {
            c.addPath(eye.scaled(by: 1.6).polygon())
            c.fillPath()
        }
        c.setLineWidth(f.eyeWidth * 0.35)
        for brow in [f.leftBrow, f.rightBrow] where brow.count > 1 {
            c.addPath(brow.polygon()); c.fillPath()
            c.addPath(brow.polygon()); c.strokePath()
        }
        c.addPath(f.outerLips.scaled(by: 1.15).polygon())
        c.fillPath()
    }

    // MARK: Губы и глаза

    lazy var lips: CIImage = self.paint(blur: self.f.mouthWidth * 0.025) { c in
        c.addPath(self.f.outerLips.polygon())
        c.fillPath()
        if self.f.innerLips.count > 2 {
            c.setFillColor(gray: 0, alpha: 1)
            c.addPath(self.f.innerLips.polygon())
            c.fillPath()
        }
    }

    /// Светлые участки губ — для блеска
    lazy var lipHighlights: CIImage = self.lips.times(
        self.base.controls(saturation: 0, brightness: -0.2, contrast: 2.2).applyingFilter("CIColorClamp")
    )

    lazy var eyes: CIImage = self.paint(blur: self.f.eyeWidth * 0.08) { c in
        for eye in self.f.eyes {
            c.addPath(eye.polygon())
            c.fillPath()
        }
    }

    lazy var eyeShadow: CIImage = self.paint(blur: self.f.eyeWidth * 0.15) { c in
        let ew = self.f.eyeWidth
        for eye in self.f.eyes {
            let ctr = eye.centroid
            MaskPainter.ellipse(c, center: CGPoint(x: ctr.x, y: ctr.y - ew * 0.28), w: ew * 1.4, h: ew * 0.62)
        }
        c.setFillColor(gray: 0, alpha: 1)
        for eye in self.f.eyes {
            c.addPath(eye.scaled(by: 1.1).polygon())
            c.fillPath()
        }
    }

    lazy var eyeLiner: CIImage = self.paint(blur: self.f.eyeWidth * 0.03) { c in
        let ew = self.f.eyeWidth
        c.setLineWidth(ew * 0.07)
        for eye in self.f.eyes {
            let ctr = eye.centroid
            let upper = eye.filter { $0.y <= ctr.y + 0.5 }.sorted { $0.x < $1.x }
            guard upper.count > 1 else { continue }
            c.addPath(upper.polyline())
            c.strokePath()
        }
    }

    // MARK: Скулы, контуринг, румяна

    lazy var blush: CIImage = self.paint(blur: self.f.eyeWidth * 0.4) { c in
        let f = self.f
        for s in self.sides {
            MaskPainter.ellipse(c, center: CGPoint(x: f.centerX + s * f.faceWidth * 0.27,
                                                   y: f.eyeY + (f.mouthCenter.y - f.eyeY) * 0.5),
                                w: f.eyeWidth * 1.3, h: f.eyeWidth * 0.85)
        }
    }.times(self.oval)

    lazy var cheekHighlight: CIImage = self.paint(blur: self.f.eyeWidth * 0.25) { c in
        let f = self.f
        for s in self.sides {
            MaskPainter.ellipse(c, center: CGPoint(x: f.centerX + s * f.faceWidth * 0.30, y: f.eyeY + f.eyeWidth * 0.75),
                                w: f.eyeWidth * 1.1, h: f.eyeWidth * 0.35, angle: -s * 0.3)
        }
    }.times(self.oval)

    lazy var cheekShadow: CIImage = self.paint(blur: self.f.eyeWidth * 0.3) { c in
        let f = self.f
        for s in self.sides {
            MaskPainter.ellipse(c, center: CGPoint(x: f.centerX + s * f.faceWidth * 0.33,
                                                   y: f.eyeY + (f.mouthCenter.y - f.eyeY) * 0.75),
                                w: f.faceWidth * 0.24, h: f.faceWidth * 0.08, angle: -s * 0.45)
        }
    }.times(self.oval)

    /// Тени контуринга: линия челюсти и бока носа
    lazy var contourShadow: CIImage = self.paint(blur: self.f.faceWidth * 0.03) { c in
        let f = self.f
        let jaw = f.jawLine(from: 0.45)
        if jaw.count > 1 {
            c.setLineWidth(f.faceWidth * 0.07)
            c.addPath(jaw.polyline())
            c.strokePath()
        }
        if let top = f.noseCrest.min(by: { $0.y < $1.y }), let bottom = f.noseCrest.max(by: { $0.y < $1.y }) {
            c.setLineWidth(f.noseWidth * 0.14)
            for s in self.sides {
                c.move(to: CGPoint(x: top.x + s * f.noseWidth * 0.3, y: top.y))
                c.addLine(to: CGPoint(x: bottom.x + s * f.noseWidth * 0.3, y: bottom.y))
                c.strokePath()
            }
        }
    }.times(self.oval)

    /// Хайлайтер: спинка носа, центр лба, подбородок
    lazy var contourHighlight: CIImage = self.paint(blur: self.f.faceWidth * 0.025) { c in
        let f = self.f
        if f.noseCrest.count > 1 {
            c.setLineWidth(f.noseWidth * 0.16)
            c.addPath(f.noseCrest.polyline())
            c.strokePath()
        }
        MaskPainter.ellipse(c, center: CGPoint(x: f.centerX, y: f.browTop - f.faceHeight * 0.12),
                            w: f.faceWidth * 0.28, h: f.faceHeight * 0.1)
        MaskPainter.ellipse(c, center: CGPoint(x: f.chin.x, y: f.chin.y - f.faceHeight * 0.07),
                            w: f.faceWidth * 0.13, h: f.faceHeight * 0.05)
    }.times(self.oval)

    // MARK: Волосы

    /// Приблизительная маска волос: область вокруг головы ∩ человек ∩ не кожа
    lazy var hair: CIImage = {
        let f = self.f
        let region = self.paint(blur: f.faceWidth * 0.05) { c in
            let cx = f.centerX
            c.addEllipse(in: CGRect(x: cx - f.faceWidth * 1.05, y: f.foreheadTop - f.faceHeight * 0.45,
                                    width: f.faceWidth * 2.1, height: f.faceHeight * 1.4))
            c.fillPath()
            c.fill(CGRect(x: cx - f.faceWidth * 0.95, y: f.eyeY,
                          width: f.faceWidth * 1.9, height: f.faceHeight * 0.9))
            c.setFillColor(gray: 0, alpha: 1)
            c.addPath(f.ovalPath(scale: 1.02))
            c.fillPath()
            c.fill(CGRect(x: cx - f.faceWidth * 0.32, y: f.chin.y - f.faceHeight * 0.1,
                          width: f.faceWidth * 0.64, height: f.faceHeight))
        }
        var m = region.times(self.skinTone.inverted)
        if let p = self.person { m = m.times(p) }
        return m
    }()
}
