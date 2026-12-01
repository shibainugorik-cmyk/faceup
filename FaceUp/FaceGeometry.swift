import CoreGraphics
import CoreImage
import Vision

// MARK: - Помощники для массивов точек

extension Array where Element == CGPoint {
    var centroid: CGPoint {
        guard !isEmpty else { return .zero }
        let s = reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: s.x / CGFloat(count), y: s.y / CGFloat(count))
    }
    var minX: CGFloat { map(\.x).min() ?? 0 }
    var maxX: CGFloat { map(\.x).max() ?? 0 }
    var minY: CGFloat { map(\.y).min() ?? 0 }
    var maxY: CGFloat { map(\.y).max() ?? 0 }
    var width: CGFloat { maxX - minX }
    var height: CGFloat { maxY - minY }

    func scaled(by k: CGFloat, about c: CGPoint) -> [CGPoint] {
        map { CGPoint(x: c.x + ($0.x - c.x) * k, y: c.y + ($0.y - c.y) * k) }
    }
    func scaled(by k: CGFloat) -> [CGPoint] { scaled(by: k, about: centroid) }

    func polygon() -> CGPath {
        let p = CGMutablePath()
        guard let f = first else { return p }
        p.move(to: f)
        for q in dropFirst() { p.addLine(to: q) }
        p.closeSubpath()
        return p
    }
    func polyline() -> CGPath {
        let p = CGMutablePath()
        guard let f = first else { return p }
        p.move(to: f)
        for q in dropFirst() { p.addLine(to: q) }
        return p
    }
}

// MARK: - Геометрия лица
// Координаты: начало в левом верхнем углу, ось Y вниз.
// Анализатор возвращает нормализованные (0…1) координаты, scaled(to:) переводит в пиксели.

struct Face {
    var contour: [CGPoint]
    var leftEye: [CGPoint]
    var rightEye: [CGPoint]
    var leftBrow: [CGPoint]
    var rightBrow: [CGPoint]
    var outerLips: [CGPoint]
    var innerLips: [CGPoint]
    var nose: [CGPoint]
    var noseCrest: [CGPoint]

    func scaled(to size: CGSize) -> Face {
        func s(_ a: [CGPoint]) -> [CGPoint] { a.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) } }
        return Face(contour: s(contour), leftEye: s(leftEye), rightEye: s(rightEye),
                    leftBrow: s(leftBrow), rightBrow: s(rightBrow),
                    outerLips: s(outerLips), innerLips: s(innerLips),
                    nose: s(nose), noseCrest: s(noseCrest))
    }

    var eyes: [[CGPoint]] { [leftEye, rightEye] }
    var leftEyeCenter: CGPoint { leftEye.centroid }
    var rightEyeCenter: CGPoint { rightEye.centroid }
    var eyeWidth: CGFloat { Swift.max(1, (leftEye.width + rightEye.width) / 2) }
    var eyeY: CGFloat { (leftEyeCenter.y + rightEyeCenter.y) / 2 }
    var centerX: CGFloat { (leftEyeCenter.x + rightEyeCenter.x) / 2 }
    var mouthCenter: CGPoint { outerLips.centroid }
    var mouthWidth: CGFloat { Swift.max(1, outerLips.width) }
    var chin: CGPoint {
        contour.max(by: { $0.y < $1.y }) ?? CGPoint(x: centerX, y: mouthCenter.y + mouthWidth)
    }
    var faceWidth: CGFloat { Swift.max(contour.width, eyeWidth * 4) }
    var browTop: CGFloat {
        let brows = leftBrow + rightBrow
        return brows.isEmpty ? eyeY - eyeWidth * 0.8 : brows.minY
    }
    var foreheadTop: CGFloat { browTop - (chin.y - browTop) * 0.42 }
    var faceHeight: CGFloat { Swift.max(1, chin.y - foreheadTop) }
    var faceCenter: CGPoint { CGPoint(x: centerX, y: (foreheadTop + chin.y) / 2) }
    var noseCenter: CGPoint { nose.isEmpty ? CGPoint(x: centerX, y: (eyeY + mouthCenter.y) / 2) : nose.centroid }
    var noseWidth: CGFloat { nose.isEmpty ? eyeWidth : Swift.max(1, nose.width) }

    /// Точка контура щеки/челюсти. side: −1 — левая сторона кадра, +1 — правая.
    /// t: 0 — уровень глаз, 1 — подбородок.
    func jawPoint(side: CGFloat, t: CGFloat) -> CGPoint? {
        let span = Swift.max(1, chin.y - eyeY)
        let candidates = contour.filter { side < 0 ? $0.x < centerX : $0.x > centerX }
        return candidates.min(by: { abs(($0.y - eyeY) / span - t) < abs(($1.y - eyeY) / span - t) })
    }

    /// Нижняя часть контура (челюсть), в порядке обхода
    func jawLine(from t0: CGFloat) -> [CGPoint] {
        let span = Swift.max(1, chin.y - eyeY)
        return contour.filter { ($0.y - eyeY) / span > t0 }
    }

    /// Овал лица: контур челюсти + дуга лба
    var ovalPoints: [CGPoint] {
        guard let first = contour.first, let last = contour.last else { return [] }
        let ctrl = CGPoint(x: centerX, y: 2 * foreheadTop - 0.5 * (first.y + last.y))
        var pts = contour
        for i in 1..<16 {
            let t = CGFloat(i) / 16
            let a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, c = t * t
            pts.append(CGPoint(x: a * last.x + b * ctrl.x + c * first.x,
                               y: a * last.y + b * ctrl.y + c * first.y))
        }
        return pts
    }

    func ovalPath(scale k: CGFloat = 1) -> CGPath {
        ovalPoints.scaled(by: k, about: faceCenter).polygon()
    }
}

// MARK: - Распознавание

enum FaceAnalyzer {
    static func analyze(_ image: CGImage) -> (face: Face?, personMask: CIImage?) {
        let size = CGSize(width: image.width, height: image.height)
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])

        let faceRequest = VNDetectFaceLandmarksRequest()
        try? handler.perform([faceRequest])

        // Маска человека — нужна для причёсок и загара (на симуляторе может не работать)
        var mask: CIImage?
        let personRequest = VNGeneratePersonSegmentationRequest()
        personRequest.qualityLevel = .accurate
        personRequest.outputPixelFormat = kCVPixelFormatType_OneComponent8
        if (try? handler.perform([personRequest])) != nil,
           let buffer = personRequest.results?.first?.pixelBuffer {
            mask = CIImage(cvPixelBuffer: buffer)
        }

        guard let obs = faceRequest.results?.max(by: {
            $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
        }), let lm = obs.landmarks else { return (nil, mask) }

        func pts(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint] {
            guard let region = region else { return [] }
            return region.pointsInImage(imageSize: size).map {
                CGPoint(x: $0.x / size.width, y: 1 - $0.y / size.height)
            }
        }

        let face = Face(contour: pts(lm.faceContour),
                        leftEye: pts(lm.leftEye), rightEye: pts(lm.rightEye),
                        leftBrow: pts(lm.leftEyebrow), rightBrow: pts(lm.rightEyebrow),
                        outerLips: pts(lm.outerLips), innerLips: pts(lm.innerLips),
                        nose: pts(lm.nose), noseCrest: pts(lm.noseCrest))

        guard face.contour.count >= 5, !face.leftEye.isEmpty, !face.rightEye.isEmpty,
              face.outerLips.count >= 3 else { return (nil, mask) }
        return (face, mask)
    }
}
