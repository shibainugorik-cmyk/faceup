import CoreGraphics
import Foundation

/// Одна локальная деформация (как «пластика» в редакторах)
struct WarpOp {
    enum Kind {
        /// Увеличение (s > 0) или уменьшение (s < 0) вокруг центра
        case scale(sx: Double, sy: Double)
        /// Сдвиг содержимого в центре на (dx, dy)
        case translate(dx: Double, dy: Double)
        /// Объём волос: раздвигает всё, что вокруг овала лица
        case headVolume(rx: Double, ry: Double, amount: Double, fullAboveY: Double, zeroBelowY: Double)
    }

    let cx: Double
    let cy: Double
    let radius: Double
    let kind: Kind

    static func scale(at c: CGPoint, radius: CGFloat, sx: CGFloat, sy: CGFloat) -> WarpOp {
        WarpOp(cx: Double(c.x), cy: Double(c.y), radius: Double(radius), kind: .scale(sx: Double(sx), sy: Double(sy)))
    }
    static func translate(at c: CGPoint, radius: CGFloat, dx: CGFloat, dy: CGFloat) -> WarpOp {
        WarpOp(cx: Double(c.x), cy: Double(c.y), radius: Double(radius), kind: .translate(dx: Double(dx), dy: Double(dy)))
    }

    var bounds: CGRect {
        switch kind {
        case let .headVolume(rx, ry, _, _, _):
            return CGRect(x: cx - rx * 1.9, y: cy - ry * 1.9, width: rx * 3.8, height: ry * 3.8)
        default:
            return CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)
        }
    }

    /// Обратное отображение: для точки результата — откуда брать пиксель исходника
    @inline(__always)
    func inverse(_ x: inout Double, _ y: inout Double) {
        let dx0 = x - cx, dy0 = y - cy
        switch kind {
        case let .scale(sx, sy):
            let t2 = (dx0 * dx0 + dy0 * dy0) / (radius * radius)
            guard t2 < 1 else { return }
            let u = 1 - t2
            let f = u * u
            x = cx + dx0 * (1 - sx * f)
            y = cy + dy0 * (1 - sy * f)
        case let .translate(tx, ty):
            let t2 = (dx0 * dx0 + dy0 * dy0) / (radius * radius)
            guard t2 < 1 else { return }
            let u = 1 - t2
            let f = u * u
            x -= tx * f
            y -= ty * f
        case let .headVolume(rx, ry, amount, top, bottom):
            let nx = dx0 / rx, ny = dy0 / ry
            let rho = (nx * nx + ny * ny).squareRoot()
            guard rho > 1, rho < 1.9 else { return }
            var w = 1.0
            if y > top {
                w = y >= bottom ? 0 : 1 - (y - top) / (bottom - top)
                w = w * w * (3 - 2 * w)
            }
            guard w > 0 else { return }
            let t = (rho - 1) / 0.9
            let s = sin(Double.pi * t)
            let delta = amount * 0.9 * s * s * w
            let k = (rho - delta) / rho
            x = cx + dx0 * k
            y = cy + dy0 * k
        }
    }
}

enum Warper {
    /// Применяет деформации на CPU (сетка смещений + билинейная выборка)
    static func apply(_ image: CGImage, ops: [WarpOp]) -> CGImage {
        let w = image.width, h = image.height
        var region = CGRect.null
        for op in ops { region = region.union(op.bounds) }
        region = region.intersection(CGRect(x: 0, y: 0, width: w, height: h)).integral
        guard !ops.isEmpty, !region.isNull, region.width > 2, region.height > 2 else { return image }

        let bpr = w * 4
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return image }
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        var src = [UInt8](repeating: 0, count: bpr * h)
        let ok = src.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: bpr, space: cs, bitmapInfo: info) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return image }
        var dst = src

        let x0 = Int(region.minX), y0 = Int(region.minY)
        let x1 = Int(region.maxX), y1 = Int(region.maxY)
        let step = 4
        let gw = (x1 - x0 + step - 1) / step + 2
        let gh = (y1 - y0 + step - 1) / step + 2

        // Сетка обратных координат
        var gridX = [Double](repeating: 0, count: gw * gh)
        var gridY = [Double](repeating: 0, count: gw * gh)
        let reversedOps = Array(ops.reversed())
        for j in 0..<gh {
            for i in 0..<gw {
                var x = Double(x0 + i * step), y = Double(y0 + j * step)
                for op in reversedOps { op.inverse(&x, &y) }
                gridX[j * gw + i] = x
                gridY[j * gw + i] = y
            }
        }

        let stepD = Double(step)
        let maxX = Double(w - 1), maxY = Double(h - 1)
        src.withUnsafeBufferPointer { s in
            dst.withUnsafeMutableBufferPointer { d in
                gridX.withUnsafeBufferPointer { GX in
                    gridY.withUnsafeBufferPointer { GY in
                        for y in y0..<y1 {
                            let fy = Double(y - y0) / stepD
                            let j = Int(fy)
                            let ty = fy - Double(j)
                            for x in x0..<x1 {
                                let fx = Double(x - x0) / stepD
                                let i = Int(fx)
                                let tx = fx - Double(i)
                                let k00 = j * gw + i, k10 = k00 + 1, k01 = k00 + gw, k11 = k01 + 1
                                let sxv = (GX[k00] * (1 - tx) + GX[k10] * tx) * (1 - ty) + (GX[k01] * (1 - tx) + GX[k11] * tx) * ty
                                let syv = (GY[k00] * (1 - tx) + GY[k10] * tx) * (1 - ty) + (GY[k01] * (1 - tx) + GY[k11] * tx) * ty
                                let cx = min(max(sxv, 0), maxX), cy = min(max(syv, 0), maxY)
                                let ix = Int(cx), iy = Int(cy)
                                let ix1 = min(ix + 1, w - 1), iy1 = min(iy + 1, h - 1)
                                let ax = cx - Double(ix), ay = cy - Double(iy)
                                let p00 = (iy * w + ix) * 4, p10 = (iy * w + ix1) * 4
                                let p01 = (iy1 * w + ix) * 4, p11 = (iy1 * w + ix1) * 4
                                let o = (y * w + x) * 4
                                for c in 0..<4 {
                                    let top = Double(s[p00 + c]) * (1 - ax) + Double(s[p10 + c]) * ax
                                    let bottom = Double(s[p01 + c]) * (1 - ax) + Double(s[p11 + c]) * ax
                                    let v = top * (1 - ay) + bottom * ay
                                    d[o + c] = UInt8(min(255, max(0, v + 0.5)))
                                }
                            }
                        }
                    }
                }
            }
        }

        let result = dst.withUnsafeMutableBytes { buf -> CGImage? in
            CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                      bytesPerRow: bpr, space: cs, bitmapInfo: info)?.makeImage()
        }
        return result ?? image
    }
}

/// Собирает список деформаций из ползунков
enum WarpBuilder {
    static func ops(_ f: Face, _ v: (Tool) -> CGFloat, volume: CGFloat) -> [WarpOp] {
        var ops: [WarpOp] = []
        let fw = f.faceWidth, fh = f.faceHeight, ew = f.eyeWidth
        let sides: [CGFloat] = [-1, 1]

        func push(_ p: CGPoint?, dx: CGFloat, dy: CGFloat, r: CGFloat) {
            guard let p = p, abs(dx) + abs(dy) > 0.05 else { return }
            ops.append(.translate(at: p, radius: r, dx: dx, dy: dy))
        }
        func eyeSide(_ eye: [CGPoint]) -> CGFloat { eye.centroid.x < f.centerX ? -1 : 1 }

        // ── Форма ──
        let width = v(.faceWidth)
        if width != 0 {
            for s in sides {
                for t: CGFloat in [0.25, 0.55, 0.85] {
                    push(f.jawPoint(side: s, t: t), dx: s * fw * 0.045 * width, dy: 0, r: fw * 0.28)
                }
            }
        }
        let jaw = v(.jawline)
        if jaw != 0 {
            for s in sides {
                push(f.jawPoint(side: s, t: 0.65), dx: -s * fw * 0.04 * jaw, dy: 0, r: fw * 0.22)
                push(f.jawPoint(side: s, t: 0.88), dx: -s * fw * 0.035 * jaw, dy: 0, r: fw * 0.22)
            }
        }
        let forehead = v(.forehead)
        if forehead != 0 {
            push(CGPoint(x: f.centerX, y: f.browTop - fh * 0.12), dx: 0, dy: -fh * 0.05 * forehead, r: fw * 0.5)
        }
        let nose = v(.noseSize)
        if nose != 0 {
            ops.append(.scale(at: f.noseCenter, radius: f.noseWidth * 1.4, sx: 0.2 * nose, sy: 0.2 * nose))
        }
        let chinLen = v(.chinLength)
        if chinLen != 0 {
            push(f.chin, dx: 0, dy: fh * 0.045 * chinLen, r: fw * 0.3)
        }
        let eyeDist = v(.eyeDistance)
        if eyeDist != 0 {
            for eye in f.eyes {
                push(eye.centroid, dx: eyeSide(eye) * ew * 0.12 * eyeDist, dy: 0, r: ew * 1.3)
            }
        }

        // ── Черты ──
        let cheek = v(.cheekbones)
        if cheek > 0 {
            for s in sides {
                push(f.jawPoint(side: s, t: 0.3), dx: -s * fw * 0.02 * cheek, dy: 0, r: fw * 0.2)
                push(f.jawPoint(side: s, t: 0.5), dx: -s * fw * 0.02 * cheek, dy: 0, r: fw * 0.2)
            }
        }
        let chinShape = v(.chinShape)
        if chinShape > 0 {
            for s in sides {
                push(f.jawPoint(side: s, t: 0.75), dx: -s * fw * 0.035 * chinShape, dy: 0, r: fw * 0.2)
                push(f.jawPoint(side: s, t: 0.92), dx: -s * fw * 0.025 * chinShape, dy: 0, r: fw * 0.2)
            }
            push(f.chin, dx: 0, dy: fh * 0.02 * chinShape, r: fw * 0.25)
        }
        let groomed = v(.groomedLips)
        if groomed > 0 {
            ops.append(.scale(at: f.mouthCenter, radius: f.mouthWidth * 0.8, sx: 0.03 * groomed, sy: 0.08 * groomed))
        }

        // ── Размеры ──
        let small = v(.smallFace)
        if small > 0 {
            ops.append(.scale(at: CGPoint(x: f.centerX, y: (f.eyeY + f.chin.y) / 2), radius: fh * 0.8,
                              sx: -0.12 * small, sy: -0.12 * small))
            for s in sides {
                push(f.jawPoint(side: s, t: 0.5), dx: -s * fw * 0.03 * small, dy: 0, r: fw * 0.25)
                push(f.jawPoint(side: s, t: 0.85), dx: -s * fw * 0.03 * small, dy: 0, r: fw * 0.25)
            }
        }
        let eyes = v(.bigEyes)
        if eyes > 0 {
            for eye in f.eyes {
                ops.append(.scale(at: eye.centroid, radius: ew * 1.25, sx: 0.22 * eyes, sy: 0.22 * eyes))
            }
        }
        let lips = v(.bigLips)
        if lips > 0 {
            ops.append(.scale(at: f.mouthCenter, radius: f.mouthWidth * 0.8, sx: 0.10 * lips, sy: 0.24 * lips))
        }

        // ── Объём волос ──
        if volume > 0 {
            let amount = Double(min(0.25, 0.15 * volume))
            ops.append(WarpOp(cx: Double(f.faceCenter.x), cy: Double(f.faceCenter.y), radius: 0,
                              kind: .headVolume(rx: Double(fw * 0.53), ry: Double(fh * 0.53), amount: amount,
                                                fullAboveY: Double(f.eyeY),
                                                zeroBelowY: Double(f.chin.y + fh * 0.15))))
        }
        return ops
    }
}
