// DashNavPaint.swift
// Navigation on the dash, shared by both map screens: the banner with the turn arrow, the bar
// that shrinks towards the turn, and the strip with the distance left, speed and arrival time.

import UIKit

extension FrameRenderer {

    /// Distance as a rider reads it: 1.2 km, 12 km, 350 m, 40 m.
    static func navDistance(_ m: Double) -> String {
        if m >= 9950 { return String(format: "%.0f km", m / 1000) }
        if m >= 995 { return String(format: "%.1f km", m / 1000) }
        return String(format: "%.0f m", (m / 10).rounded() * 10)
    }

    func drawNavBanner(_ n: NavSnapshot, on map: CGRect) {
        let box = CGRect(x: map.minX + 6, y: map.minY + 6, width: map.width - 12, height: 58)
        let near = n.toNextM < 150 && n.maneuver != .reroute && n.maneuver != .straight
        let tint = n.maneuver == .reroute ? ORANGE : (n.maneuver == .arrive || n.maneuver == .waypoint ? GREEN : BLUE)

        BG.withAlphaComponent(0.92).setFill()
        UIBezierPath(roundedRect: box, cornerRadius: 12).fill()
        tint.withAlphaComponent(near ? 1 : 0.6).setStroke()
        let rim = UIBezierPath(roundedRect: box, cornerRadius: 12); rim.lineWidth = near ? 2.5 : 1.5; rim.stroke()

        // The arrow on a coloured tile.
        let tile = CGRect(x: box.minX + 6, y: box.minY + 6, width: 46, height: 46)
        tint.setFill()
        UIBezierPath(roundedRect: tile, cornerRadius: 9).fill()
        drawManeuver(n.maneuver, in: tile.insetBy(dx: 5, dy: 5), color: .white)

        var x = tile.maxX + 10
        var right = box.maxX - 10
        if let then = n.then, n.maneuver != .reroute {
            // The turn right after this one: a small arrow at the edge.
            let small = CGRect(x: right - 26, y: box.minY + 8, width: 26, height: 26)
            tint.withAlphaComponent(0.35).setFill()
            UIBezierPath(roundedRect: small, cornerRadius: 6).fill()
            drawManeuver(then, in: small.insetBy(dx: 3.5, dy: 3.5), color: WHITE)
            writeCtr(String(localized: "potem"), x: small.midX, y: small.maxY + 8, size: 9, color: GRAY, bold: true)
            right = small.minX - 8
        }
        if n.maneuver != .reroute, !(n.maneuver == .arrive && n.remainingM == 0) {
            let d = Self.navDistance(n.toNextM)
            write(d, x: x, y: box.midY - 1, size: 25, color: near ? tint : WHITE, bold: true)
            x += (d as NSString).size(withAttributes: [.font: mono(25, bold: true)]).width + 12
        }
        drawWrapped(n.text, in: CGRect(x: x, y: box.minY + 5, width: right - x, height: box.height - 12), size: 15)

        // Bar: full at 500 m, gone at the turn.
        if n.toNextM < 500, n.maneuver != .reroute, n.maneuver != .straight, n.remainingM > 0 {
            let w = (box.width - 24) * CGFloat(max(0, min(1, n.toNextM / 500)))
            let bar = CGRect(x: box.minX + 12, y: box.maxY - 4, width: box.width - 24, height: 3)
            TRACK.setFill(); UIBezierPath(roundedRect: bar, cornerRadius: 1.5).fill()
            (near ? ORANGE : tint).setFill()
            UIBezierPath(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: max(3, w), height: 3), cornerRadius: 1.5).fill()
        }
    }

    /// Strip at the bottom of the map: distance left · speed · time left and arrival.
    func drawNavFooter(_ n: NavSnapshot, on map: CGRect, speed: Bool) {
        let box = CGRect(x: map.minX + 6, y: map.maxY - 34, width: map.width - 12, height: 28)
        BG.withAlphaComponent(0.88).setFill()
        UIBezierPath(roundedRect: box, cornerRadius: 8).fill()
        write(Self.navDistance(n.remainingM), x: box.minX + 10, y: box.midY, size: 15, color: GREEN, bold: true)
        let min = Int((n.remainingTime / 60).rounded(.up))
        let left = min >= 60 ? String(format: "%d h %02d min", min / 60, min % 60) : "\(min) min"
        let eta = Self.navClock.string(from: nowDate.addingTimeInterval(n.remainingTime))
        func width(_ t: String, _ s: CGFloat) -> CGFloat { (t as NSString).size(withAttributes: [.font: mono(s, bold: true)]).width }
        let kmh = "\(Int(max(0, speedKmh))) km/h"
        let room = speed ? box.width / 2 - 10 - width(kmh, 17) / 2 - 12 : box.width / 2
        let both = "\(left) · \(eta)"
        writeR(width(both, 15) <= room ? both : eta, x: box.maxX - 10, y: box.midY, size: 15, color: WHITE, bold: true)
        if speed { writeCtr(kmh, x: box.midX, y: box.midY, size: 17, color: SPEED_DIGIT, bold: true) }
    }

    private static let navClock: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    /// Up to two lines, vertically centred; the size drops a little when the text is long.
    private func drawWrapped(_ text: String, in r: CGRect, size: CGFloat) {
        guard r.width > 20 else { return }
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byWordWrapping
        var font = mono(size, bold: true), h: CGFloat = 0
        for s in dashFont == .pixel ? [18, 14, 9] : [size, size - 2, size - 4] {     // the pixel font is sharp only at 9, 18…
            font = mono(s, bold: true)
            h = (text as NSString).boundingRect(with: CGSize(width: r.width, height: 200), options: [.usesLineFragmentOrigin],
                                                attributes: [.font: font, .paragraphStyle: p], context: nil).height
            if h <= r.height { break }
        }
        h = min(ceil(h), r.height)
        (text as NSString).draw(with: px(CGRect(x: r.minX, y: r.midY - h / 2, width: r.width, height: h)),
                                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [.font: font, .foregroundColor: WHITE, .paragraphStyle: p], context: nil)
    }

    // MARK: Arrows

    /// A maneuver sign filling the rectangle.
    func drawManeuver(_ m: Maneuver, in r: CGRect, color: UIColor) {
        let s = min(r.width, r.height)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.midX + x * s, y: r.midY - y * s) }   // −0.5…0.5, y up
        let lw = s * 0.15

        func shaft(_ pts: [CGPoint], _ c: UIColor, width: CGFloat = lw) {
            let path = UIBezierPath()
            path.move(to: pts[0]); pts.dropFirst().forEach { path.addLine(to: $0) }
            path.lineWidth = width; path.lineJoinStyle = .round; path.lineCapStyle = .round
            c.setStroke(); path.stroke()
        }
        /// Arrowhead with its tip `len` ahead of `at`, pointing `deg` clockwise from up.
        func head(at: CGPoint, deg: CGFloat, _ c: UIColor, len: CGFloat = 0.21, half: CGFloat = 0.2) {
            let a = deg * .pi / 180, u = CGPoint(x: sin(a), y: -cos(a)), v = CGPoint(x: cos(a), y: sin(a))
            let path = UIBezierPath()
            path.move(to: CGPoint(x: at.x + u.x * len * s, y: at.y + u.y * len * s))
            path.addLine(to: CGPoint(x: at.x + v.x * half * s, y: at.y + v.y * half * s))
            path.addLine(to: CGPoint(x: at.x - v.x * half * s, y: at.y - v.y * half * s))
            path.close(); path.lineJoinStyle = .round; path.lineWidth = s * 0.04
            c.setFill(); path.fill(); c.setStroke(); path.stroke()
        }
        /// From the bottom, bend in the middle, out at `deg`.
        func turn(_ deg: CGFloat) {
            let a = deg * .pi / 180
            // The shaft moves away from the side it turns to, so the sign stays centred.
            let sharp = abs(deg) > 100
            let x0 = sharp ? (deg < 0 ? 0.24 : -0.24) : -sin(a) * 0.17
            let bendY: CGFloat = sharp ? 0.36 : (abs(deg) > 60 ? 0.12 : 0.0)
            let len: CGFloat = sharp ? 0.4 : 0.27
            let end = p(x0 + sin(a) * len, bendY + cos(a) * len)
            shaft([p(x0, -0.42), p(x0, bendY), end], color)
            head(at: end, deg: deg, color)
        }
        func symbol(_ name: String) {
            guard let img = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: s * 0.72, weight: .bold))?
                .withTintColor(color, renderingMode: .alwaysOriginal) else { return }
            let k = min(1, min(r.width / img.size.width, r.height / img.size.height))
            let sz = CGSize(width: img.size.width * k, height: img.size.height * k)
            img.draw(in: CGRect(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2, width: sz.width, height: sz.height))
        }

        switch m {
        case .straight:
            shaft([p(0, -0.42), p(0, 0.18)], color); head(at: p(0, 0.18), deg: 0, color)
        case .slightLeft:  turn(-35)
        case .left:        turn(-90)
        case .sharpLeft:   turn(-140)
        case .slightRight: turn(35)
        case .right:       turn(90)
        case .sharpRight:  turn(140)
        case .keepLeft, .keepRight:
            let k: CGFloat = m == .keepLeft ? -1 : 1
            shaft([p(0, -0.42), p(0, -0.12), p(-k * 0.24, 0.3)], color.withAlphaComponent(0.4), width: lw * 0.8)
            shaft([p(0, -0.42), p(0, -0.12), p(k * 0.2, 0.18)], color)
            head(at: p(k * 0.2, 0.18), deg: k * 33, color)
        case .uTurn:
            let path = UIBezierPath()
            path.move(to: p(0.24, -0.42)); path.addLine(to: p(0.24, 0.12))
            path.addArc(withCenter: p(0.02, 0.12), radius: 0.22 * s, startAngle: 0, endAngle: .pi, clockwise: false)
            path.addLine(to: p(-0.2, -0.1))
            path.lineWidth = lw; path.lineCapStyle = .round; path.lineJoinStyle = .round
            color.setStroke(); path.stroke()
            head(at: p(-0.2, -0.12), deg: 180, color)
        case .roundabout(let exit):
            // Ring with the way in from the bottom; the exit number in the middle says the rest.
            let ring = UIBezierPath(arcCenter: p(0, 0.08), radius: 0.31 * s, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
            ring.lineWidth = lw * 0.8; color.withAlphaComponent(0.45).setStroke(); ring.stroke()
            let way = UIBezierPath(arcCenter: p(0, 0.08), radius: 0.31 * s, startAngle: .pi / 2, endAngle: -.pi * 0.2, clockwise: false)
            way.lineWidth = lw; way.lineCapStyle = .round; color.setStroke(); way.stroke()
            shaft([p(0, -0.46), p(0, -0.24)], color)
            if let exit {
                let f = UIFont.systemFont(ofSize: s * 0.42, weight: .heavy)
                let t = "\(exit)" as NSString, a: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color]
                let z = t.size(withAttributes: a)
                t.draw(at: CGPoint(x: r.midX - z.width / 2, y: r.midY - 0.08 * s - z.height / 2), withAttributes: a)
            }
        case .waypoint: symbol("mappin.and.ellipse")
        case .arrive:   symbol("flag.checkered")
        case .reroute:  symbol("arrow.triangle.2.circlepath")
        }
    }
}

#if DEBUG
extension FrameRenderer {
    /// NAV_SHOT=1 → Documents/nav: every turn sign on one sheet, and both navigation screens.
    static func debugWriteNavShots() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("nav")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let all: [Maneuver] = [.straight, .slightLeft, .left, .sharpLeft, .slightRight, .right, .sharpRight, .keepLeft, .keepRight,
                               .uTurn, .roundabout(exit: 2), .roundabout(exit: nil), .waypoint, .arrive, .reroute]
        let sheet = UIGraphicsImageRenderer(size: CGSize(width: 5 * 110, height: 3 * 110)).image { _ in
            UIColor.systemBlue.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: 550, height: 330))
            let r = FrameRenderer(width: 10, height: 10)
            for (i, m) in all.enumerated() {
                r.drawManeuver(m, in: CGRect(x: CGFloat(i % 5) * 110 + 15, y: CGFloat(i / 5) * 110 + 15, width: 80, height: 80), color: .white)
            }
        }
        try? sheet.pngData()?.write(to: dir.appendingPathComponent("signs.png"))
        func shot(_ name: String, _ screen: DashboardScreen, dark: Bool, font: DashFont, _ n: NavSnapshot) {
            let r = FrameRenderer(width: 864, height: 320)
            r.activeScreen = screen.rawValue; r.isDarkMode = dark; r.dashFont = font; r.nav = n
            r.speedKmh = 87; r.leanAngleDeg = -12; r.headingDeg = 40; r.gpsAccuracy = 5; r.altitudeM = 230; r.tripDistKm = 42
            r.npTitle = "Neon Highway"; r.npArtist = "Demo Artist"; r.npDuration = 200; r.npElapsed = 60
            try? r.renderImage(scale: 1).pngData()?.write(to: dir.appendingPathComponent("\(name).png"))
        }
        shot("map_turn", .navigation, dark: true, font: .rounded, .init(maneuver: .right, text: "Skręć w prawo w pl. Wszystkich Świętych", toNextM: 340, then: .left, remainingM: 38_400, remainingTime: 2520))
        shot("dash_near", .navClassic, dark: true, font: .rounded, .init(maneuver: .roundabout(exit: 2), text: "Na rondzie drugi zjazd w Zakopiańską", toNextM: 90, then: nil, remainingM: 8_400, remainingTime: 620))
        shot("dash_light_pixel", .navClassic, dark: false, font: .pixel, .init(maneuver: .keepLeft, text: "Trzymaj się lewej w Księcia Józefa", toNextM: 1240, then: nil, remainingM: 138_400, remainingTime: 7000))
        shot("dash_reroute", .navClassic, dark: true, font: .rounded, .init(maneuver: .reroute, text: Maneuver.reroute.words, toNextM: 80, then: nil, remainingM: 38_400, remainingTime: 2520))
    }
}
#endif
