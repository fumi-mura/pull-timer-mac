import SwiftUI

/// メニューバーの丸をそのまま引っ張った形。
/// まん丸の根元から細くなり(くびれ)、まっすぐな首を通って、カーソルの丸につながる。
/// 距離が短いうちは首がなく、太くつながる。
struct PullShape: Shape {
    /// 根元の丸の中心(メニューバーのアイコンの位置)
    var origin: CGPoint
    /// 引っ張る向き(画面座標、y は下向き)
    var angle: CGFloat
    /// 根元の中心から先の丸の中心までの距離
    var distance: CGFloat
    var rootRadius: CGFloat
    var tipRadius: CGFloat
    var neckWidth: CGFloat
    /// くびれの丸み。大きいほどなだらかに細くなる
    var fillet: CGFloat
    /// 離したあと根元が弾む分。引っ張った向きに沿って伸び(1 より大きい)、横は同じ割合で縮む
    var rootStretch: CGFloat = 1
    /// 弾みで根元が引っ張った向きに沿ってずれる量(pt)。勢いで反対側へ行き過ぎるときはマイナス
    var rootShift: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        if distance <= 0.5 {
            // 根元だけのときは、引っ張った向きに沿った楕円で弾ませる
            let transform = CGAffineTransform(translationX: origin.x, y: origin.y).rotated(by: angle)
            let rx = rootRadius * rootStretch, ry = rootRadius / max(rootStretch, 0.1)
            var path = Path()
            path.addEllipse(in: CGRect(x: rootShift - rx, y: -ry, width: rx * 2, height: ry * 2), transform: transform)
            return path
        }
        return PullGeometry(
            distance: distance,
            rootRadius: rootRadius,
            tipRadius: tipRadius,
            neckWidth: neckWidth,
            fillet: fillet
        ).path(origin: origin, angle: angle)
    }
}

/// 形の計算。根元の中心を原点、引っ張る向きを +x とした座標で作り、最後に回して置く。
struct PullGeometry {
    let distance: CGFloat
    let rootRadius: CGFloat
    let tipRadius: CGFloat
    let neckWidth: CGFloat
    let fillet: CGFloat

    /// 先の丸は根元から生まれて、離れるにつれて大きくなる(止まっているときはまん丸 1 つ)
    var currentTipRadius: CGFloat {
        tipRadius * min(1, max(0, distance) / (rootRadius * 2 + tipRadius))
    }

    func path(origin: CGPoint, angle: CGFloat) -> Path {
        let transform = CGAffineTransform(translationX: origin.x, y: origin.y).rotated(by: angle)
        var path = Path()
        for part in localParts() {
            switch part {
            case .circle(let center, let radius):
                path.addEllipse(
                    in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2),
                    transform: transform
                )
            case .outline(let points):
                path.addLines(points.map { $0.applying(transform) })
                path.closeSubpath()
            }
        }
        return path
    }

    enum Part {
        case circle(CGPoint, CGFloat)
        case outline([CGPoint])
    }

    func localParts() -> [Part] {
        let d = distance
        let R = rootRadius
        let r2 = currentTipRadius
        let root = Part.circle(.zero, R)
        guard d > 0.5, r2 > 0.5 else { return [root] }
        let tip = Part.circle(CGPoint(x: d, y: 0), r2)

        // くびれの丸(半径 f)が、丸と首の線の両方に接する位置
        func reach(_ radius: CGFloat, _ w: CGFloat, _ f: CGFloat) -> CGFloat {
            sqrt(max(0, (radius + f) * (radius + f) - (w + f) * (w + f)))
        }
        func length(_ w: CGFloat, _ f: CGFloat) -> CGFloat { reach(R, w, f) + reach(r2, w, f) }

        let wMax = 0.92 * min(R, r2)
        let wMin = min(neckWidth / 2, 0.9 * min(R, r2))
        guard wMax > 0.2, length(wMax, 0) <= d else { return [root, tip] }

        // 近いうちは、くびれを小さくして 2 つの丸を離さずにつなぐ
        var f = fillet
        if length(wMax, f) > d {
            var lo: CGFloat = 0, hi = f
            for _ in 0..<24 {
                let mid = (lo + hi) / 2
                if length(wMax, mid) > d { hi = mid } else { lo = mid }
            }
            f = lo
        }

        // 首の太さ。遠ければ最小の太さで首がまっすぐ伸び、近ければ太くして首の長さを 0 にする
        var w = wMin
        if length(wMin, f) > d {
            var lo = wMin, hi = wMax
            for _ in 0..<24 {
                let mid = (lo + hi) / 2
                if length(mid, f) > d { lo = mid } else { hi = mid }
            }
            w = hi
        }

        let a1 = reach(R, w, f)
        let a2 = reach(r2, w, f)
        let h = w + f
        let theta1 = atan2(h, a1)
        let phi = atan2(-h, -a1)
        let psi = atan2(-h, a2)
        let alpha = atan2(h, -a2)

        var points: [CGPoint] = []
        // 根元の丸の後ろ側
        arc(&points, center: .zero, radius: R, from: theta1, to: 2 * .pi - theta1)
        // 下側: くびれ → 首 → 先の丸のくびれ
        arc(&points, center: CGPoint(x: a1, y: -h), radius: f, from: -phi, to: .pi / 2)
        arc(&points, center: CGPoint(x: d - a2, y: -h), radius: f, from: .pi / 2, to: -psi)
        // 先の丸の前側
        arc(&points, center: CGPoint(x: d, y: 0), radius: r2, from: -alpha, to: alpha)
        // 上側: 先の丸のくびれ → 首 → 根元のくびれ
        arc(&points, center: CGPoint(x: d - a2, y: h), radius: f, from: psi, to: -.pi / 2)
        arc(&points, center: CGPoint(x: a1, y: h), radius: f, from: -.pi / 2, to: phi)
        return [.outline(points)]
    }

    private func arc(_ points: inout [CGPoint], center: CGPoint, radius: CGFloat, from start: CGFloat, to end: CGFloat) {
        let steps = max(4, Int(abs(end - start) / (.pi / 32)))
        for i in 0...steps {
            let t = start + (end - start) * CGFloat(i) / CGFloat(steps)
            points.append(CGPoint(x: center.x + radius * cos(t), y: center.y + radius * sin(t)))
        }
    }
}
