// CustomLayout.swift
// "My dash": a screen put together by the rider from tiles on a 4 × 3 grid.
// This file is the model (what lies where, what may be moved) and the drawing of the tiles;
// the editor is LayoutEditorView.swift.

import UIKit

struct DashTile: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        case speed, lean, map, music, stats                 // the big blocks of the ready-made screens
        case gear, rpm, throttle, coolant, air, mode, tyres // from the CAN board / sensors
        case trip, odo, time, clock, average, top, maxLean, gforce, altitude, compass

        var title: String {
            switch self {
            case .speed:    return String(localized: "Prędkość")
            case .lean:     return String(localized: "Przechył")
            case .map:      return String(localized: "Mapa")
            case .music:    return String(localized: "Muzyka")
            case .stats:    return String(localized: "Trasa")
            case .gear:     return String(localized: "Bieg")
            case .rpm:      return String(localized: "Obroty")
            case .throttle: return String(localized: "Gaz")
            case .coolant:  return String(localized: "Płyn")
            case .air:      return String(localized: "Powietrze")
            case .mode:     return String(localized: "Tryb jazdy")
            case .tyres:    return String(localized: "Opony")
            case .trip:     return String(localized: "Dystans")
            case .odo:      return String(localized: "Przebieg")
            case .time:     return String(localized: "Czas jazdy")
            case .clock:    return String(localized: "Zegar")
            case .average:  return String(localized: "Średnia")
            case .top:      return String(localized: "Maks. prędkość")
            case .maxLean:  return String(localized: "Maks. przechył")
            case .gforce:   return String(localized: "Przeciążenie")
            case .altitude: return String(localized: "Wysokość")
            case .compass:  return String(localized: "Kompas")
            }
        }
        var icon: String {
            switch self {
            case .speed: return "speedometer"
            case .lean, .maxLean: return "angle"
            case .map: return "map"
            case .music: return "music.note"
            case .stats: return "list.bullet"
            case .gear: return "gearshape.2"
            case .rpm: return "gauge.with.dots.needle.67percent"
            case .throttle: return "slider.horizontal.below.rectangle"
            case .coolant: return "thermometer.medium"
            case .air: return "wind"
            case .mode: return "dial.medium"
            case .tyres: return "circle.circle"
            case .trip: return "arrow.left.and.right"
            case .odo: return "number"
            case .time: return "timer"
            case .clock: return "clock"
            case .average: return "divide.circle"
            case .top: return "arrow.up.to.line"
            case .gforce: return "scalemass"
            case .altitude: return "mountain.2"
            case .compass: return "location.north"
            }
        }
        /// Allowed sizes in cells, the best one first.
        var sizes: [Size] {
            switch self {
            case .speed: return [.init(2, 2), .init(2, 3), .init(1, 1)]
            case .lean:  return [.init(1, 3), .init(1, 1)]
            case .map:   return [.init(2, 3), .init(2, 2), .init(3, 3)]
            case .music: return [.init(1, 3), .init(2, 1)]
            case .stats: return [.init(1, 3)]
            case .rpm, .throttle: return [.init(1, 1), .init(2, 1)]
            default:     return [.init(1, 1)]
            }
        }
        var needsBoard: Bool { [.gear, .rpm, .throttle, .coolant, .air, .mode, .odo].contains(self) }
    }

    struct Size: Codable, Equatable, Hashable {
        var w: Int, h: Int
        init(_ w: Int, _ h: Int) { self.w = w; self.h = h }
    }

    var id = UUID()
    var kind: Kind
    var x: Int, y: Int
    var size: Size

    init(_ kind: Kind, _ x: Int, _ y: Int, _ size: Size? = nil) { self.kind = kind; self.x = x; self.y = y; self.size = size ?? kind.sizes[0] }

    var cells: Set<Int> {
        var s = Set<Int>()
        for i in x..<(x + size.w) { for j in y..<(y + size.h) { s.insert(j * CustomLayout.cols + i) } }
        return s
    }
}

struct CustomLayout: Codable, Equatable {
    static let cols = 4, rows = 3
    var header = true
    var tiles: [DashTile] = []

    static let standard = CustomLayout(tiles: [
        DashTile(.lean, 0, 0), DashTile(.speed, 1, 0), DashTile(.gear, 1, 2), DashTile(.coolant, 2, 2), DashTile(.music, 3, 0),
    ])

    static let key = "customLayout"
    static func load(_ d: UserDefaults = .standard) -> CustomLayout {
        d.data(forKey: key).flatMap { try? JSONDecoder().decode(CustomLayout.self, from: $0) } ?? .standard
    }
    func save(_ d: UserDefaults = .standard) { d.set(try? JSONEncoder().encode(self), forKey: Self.key) }

    // MARK: Moving tiles

    static func inside(_ t: DashTile) -> Bool { t.x >= 0 && t.y >= 0 && t.x + t.size.w <= cols && t.y + t.size.h <= rows }

    func fits(_ t: DashTile) -> Bool {
        Self.inside(t) && tiles.allSatisfy { $0.id == t.id || $0.cells.isDisjoint(with: t.cells) }
    }

    /// First free place for a new tile, trying its sizes from the best one.
    func place(for kind: DashTile.Kind) -> DashTile? {
        for s in kind.sizes {
            for y in 0...max(0, Self.rows - s.h) { for x in 0...max(0, Self.cols - s.w) {
                let t = DashTile(kind, x, y, s)
                if fits(t) { return t }
            } }
        }
        return nil
    }

    /// Drops a tile on a new place. A single tile lying there changes places with it when both
    /// fit; otherwise nothing moves. Returns whether anything did.
    @discardableResult
    mutating func move(_ id: UUID, toX x: Int, y: Int) -> Bool {
        guard let i = tiles.firstIndex(where: { $0.id == id }) else { return false }
        var t = tiles[i]
        t.x = max(0, min(Self.cols - t.size.w, x)); t.y = max(0, min(Self.rows - t.size.h, y))
        guard t.x != tiles[i].x || t.y != tiles[i].y else { return false }
        if fits(t) { tiles[i] = t; return true }
        let hit = tiles.indices.filter { $0 != i && !tiles[$0].cells.isDisjoint(with: t.cells) }
        guard hit.count == 1, let j = hit.first else { return false }
        var other = tiles[j]
        // The other one goes where this one was — or just beside it, when it is moving over.
        for (ox, oy) in [(tiles[i].x, tiles[i].y), (t.x < tiles[i].x ? t.x + t.size.w : t.x - other.size.w, other.y)] {
            other.x = ox; other.y = oy
            var next = self
            next.tiles[i] = t; next.tiles[j] = other
            if Self.inside(other), next.fits(other), next.fits(t) { self = next; return true }
        }
        return false
    }

    @discardableResult
    mutating func resize(_ id: UUID, to s: DashTile.Size) -> Bool {
        guard let i = tiles.firstIndex(where: { $0.id == id }) else { return false }
        var t = tiles[i]
        t.size = s
        // Growing at the edge: shift back so it stays on the screen.
        for dx in 0..<s.w { for dy in 0..<s.h {
            var c = t; c.x = min(t.x, Self.cols - s.w) - dx; c.y = min(t.y, Self.rows - s.h) - dy
            if fits(c) { tiles[i] = c; return true }
        } }
        return false
    }

    func rect(_ t: DashTile, in size: CGSize) -> CGRect {
        let top: CGFloat = header ? 32 * size.height / 320 : 0
        let w = size.width / CGFloat(Self.cols), h = (size.height - top) / CGFloat(Self.rows)
        return CGRect(x: CGFloat(t.x) * w, y: top + CGFloat(t.y) * h, width: CGFloat(t.size.w) * w, height: CGFloat(t.size.h) * h)
    }
}

// MARK: — Drawing

extension FrameRenderer {

    func paintCustomScreen(_ l: Layout) {
        let layout = customLayout
        BG_DARK.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: l.W, height: l.H))
        drawAmbient(in: CGRect(x: 0, y: 0, width: l.W, height: l.H))
        if layout.header { draw(.header, in: CGRect(x: 0, y: 0, width: l.W, height: l.hH)) }
        for t in layout.tiles {
            let r = layout.rect(t, in: CGSize(width: l.W, height: l.H))
            guard let ctx = UIGraphicsGetCurrentContext() else { return }
            ctx.saveGState(); ctx.clip(to: r)
            draw(t, in: r)
            ctx.restoreGState()
        }
        // Hairlines between tiles.
        ACCENT_LINE.setFill()
        for t in layout.tiles {
            let r = layout.rect(t, in: CGSize(width: l.W, height: l.H))
            if r.maxX < l.W - 1 { UIRectFillUsingBlendMode(CGRect(x: r.maxX - 0.5, y: r.minY, width: 1, height: r.height), .normal) }
            if r.maxY < l.H - 1 { UIRectFillUsingBlendMode(CGRect(x: r.minX, y: r.maxY - 0.5, width: r.width, height: 1), .normal) }
        }
        if layout.tiles.isEmpty {
            writeCtr(String(localized: "Ułóż swoją deskę w apce: Ekrany na desce → Moja deska"), x: l.W / 2, y: l.H / 2, size: 16, color: GRAY)
        }
    }

    private func draw(_ t: DashTile, in r: CGRect) {
        switch t.kind {
        case .speed where t.size.h == 3: draw(.speed, in: r)
        case .lean where t.size.h == 3:  draw(.lean, in: r)
        case .map:                       draw(.navMap, in: r)
        case .music where t.size.h == 3: draw(.nowPlaying, in: r)
        case .stats:                     draw(.stats, in: r)
        case .music:                     drawMusicStrip(in: r)
        case .rpm where t.size.w == 2:   drawBarTile(in: r, label: "RPM", value: bike.map { "\($0.rpm)" }, fraction: bike.map { Double($0.rpm) / 11_000 }, hot: 0.85)
        case .throttle where t.size.w == 2:
            drawBarTile(in: r, label: "THROTTLE", value: bike.map { "\(Int($0.throttlePct.rounded()))%" }, fraction: bike.map { $0.throttlePct / 100 }, hot: 2)
        case .tyres:                     drawTyresTile(in: r)
        case .compass:
            writeCtr("HEADING", x: r.midX, y: r.minY + 14, size: 11, color: DIMMER, bold: true)
            drawCompassCell(cx: r.midX, cy: r.midY + 8, size: 26)
        default:
            let v = tileValue(t.kind)
            drawValueTile(in: r, label: v.label, value: v.value, unit: v.unit, color: v.color)
        }
    }

    /// Label, value and unit of a small tile; "—" when the source is silent.
    func tileValue(_ k: DashTile.Kind) -> (label: String, value: String, unit: String, color: UIColor) {
        let b = bike.flatMap { $0.engineFresh ? $0 : nil }
        func n(_ v: Double?, _ f: String = "%.0f") -> String { v.map { String(format: f, $0) } ?? "—" }
        switch k {
        case .speed:    return ("SPEED", "\(Int(max(0, speedKmh)))", "km/h", SPEED_DIGIT)
        case .lean:
            let l = leanAngleDeg
            return (l < -1.5 ? "LEAN L" : (l > 1.5 ? "LEAN R" : "LEAN"), String(format: "%.0f°", abs(l)), "", l < -1.5 ? BLUE : (l > 1.5 ? RED : WHITE))
        case .gear:     return ("GEAR", b.map { $0.gear == 0 ? "N" : "\($0.gear)" } ?? "—", "", b?.gear == 0 ? GREEN : WHITE)
        case .rpm:      return ("RPM", b.map { "\($0.rpm)" } ?? "—", "", WHITE)
        case .throttle: return ("THROTTLE", n(b?.throttlePct), "%", WHITE)
        case .coolant:
            let c = bike?.coolantC
            return ("ENGINE", n(c), "°C", c.map { $0 >= Self.coolantHotC ? RED : ($0 < 50 ? BLUE : WHITE) } ?? DIM)
        case .air:
            let a = bike?.airC ?? temperatureC
            return ("AIR", n(a), "°C", a.map { $0 <= 3 ? BLUE : WHITE } ?? DIM)
        case .mode:     return ("MODE", bike?.rideMode ?? "—", bike?.traction.map { $0 == 0 ? "TC OFF" : "TC \($0)" } ?? "", WHITE)
        case .trip:     return ("TRIP", String(format: tripDistKm < 100 ? "%.1f" : "%.0f", tripDistKm), "km", WHITE)
        case .odo:      return ("ODO", b?.odometer.map { "\($0)" } ?? "—", "km", WHITE)
        case .time:     return ("RIDE TIME", String(format: "%d:%02d", sessionSec / 3600, sessionSec % 3600 / 60), "h", WHITE)
        case .clock:    return ("CLOCK", Self.tileClock.string(from: nowDate), "", WHITE)
        case .average:  return ("AVG", "\(Int(avgSpeedKmh))", "km/h", WHITE)
        case .top:      return ("MAX", "\(Int(maxSpeedKmh))", "km/h", WHITE)
        case .maxLean:  return ("MAX LEAN", String(format: "%.0f°/%.0f°", maxLeanLeft, maxLeanRight), "", ORANGE)
        case .gforce:   return ("G-FORCE", String(format: "%.1f", gForce), "g", gForce > 1 ? ORANGE : WHITE)
        case .altitude: return ("ALT", String(format: "%.0f", altitudeM), "m", WHITE)
        case .map, .music, .stats, .tyres, .compass: return ("", "", "", WHITE)
        }
    }

    private static let tileClock: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()

    /// Label on top, the value as large as the tile allows, the unit after it.
    func drawValueTile(in r: CGRect, label: String, value: String, unit: String, color: UIColor) {
        let labelSize: CGFloat = r.height > 150 ? 13 : 11
        writeCtr(label, x: r.midX, y: r.minY + 14, size: labelSize, color: DIMMER, bold: true)
        let unitSize: CGFloat = r.height > 150 ? 22 : 15
        func w(_ t: String, _ s: CGFloat) -> CGFloat { t.isEmpty ? 0 : (t as NSString).size(withAttributes: [.font: mono(s, bold: true)]).width }
        let unitW = unit.isEmpty ? 0 : w(unit, unitSize) + 6
        var size = min(150, (r.height - 30) * 0.78)
        while size > 14, w(value, size) + unitW > r.width - 20 { size -= 2 }
        let total = w(value, size) + unitW, y = r.midY + 9, x = r.midX - total / 2
        if r.height > 150 {
            writeGlow(value, x: x + w(value, size) / 2, y: y, size: size, color: value == "—" ? DIM : color, glow: ACCENT.withAlphaComponent(0.5))
        } else {
            write(value, x: x, y: y, size: size, color: value == "—" ? DIM : color, bold: true)
        }
        if !unit.isEmpty { write(unit, x: x + total - w(unit, unitSize), y: y + size * 0.36 - unitSize * 0.36, size: unitSize, color: GRAY, bold: true) }
    }

    private func drawBarTile(in r: CGRect, label: String, value: String?, fraction: Double?, hot: Double) {
        writeL(label, x: r.minX + 16, y: r.minY + 18, size: 11, color: DIMMER)
        writeR(value ?? "—", x: r.maxX - 16, y: r.minY + 26, size: 30, color: value == nil ? DIM : WHITE, bold: true)
        let bar = CGRect(x: r.minX + 16, y: r.maxY - 38, width: r.width - 32, height: 20)
        WHITE.withAlphaComponent(0.12).setFill(); UIBezierPath(roundedRect: bar, cornerRadius: 6).fill()
        let f = CGFloat(max(0, min(1, fraction ?? 0)))
        if f > 0.01 {
            (Double(f) >= hot ? RED : ACCENT).setFill()
            UIBezierPath(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: max(12, bar.width * f), height: bar.height), cornerRadius: 6).fill()
        }
    }

    private func writeL(_ t: String, x: CGFloat, y: CGFloat, size: CGFloat, color: UIColor) { write(t, x: x, y: y, size: size, color: color, bold: true) }

    private func drawMusicStrip(in r: CGRect) {
        let art = CGRect(x: r.minX + 12, y: r.midY - (r.height - 24) / 2, width: r.height - 24, height: r.height - 24)
        let path = UIBezierPath(roundedRect: art, cornerRadius: 8)
        if let img = npArtwork, let ctx = UIGraphicsGetCurrentContext() {
            ctx.saveGState(); path.addClip(); img.draw(in: art); ctx.restoreGState()
        } else {
            TRACK.withAlphaComponent(0.25).setFill(); path.fill()
            writeCtr("♪", x: art.midX, y: art.midY, size: 28, color: DIM)
        }
        let x = art.maxX + 14, w = r.maxX - x - 14
        writeClipped(npTitle.isEmpty ? "—" : npTitle, x: x, y: r.midY - 18, width: w, size: 20, color: WHITE, bold: true)
        writeClipped(npArtist, x: x, y: r.midY + 6, width: w, size: 15, color: GRAY)
        let bar = CGRect(x: x, y: r.midY + 26, width: w, height: 5)
        TRACK.withAlphaComponent(0.45).setFill(); UIBezierPath(roundedRect: bar, cornerRadius: 2.5).fill()
        if npDuration > 0 {
            ACCENT.setFill()
            UIBezierPath(roundedRect: CGRect(x: x, y: bar.minY, width: max(3, w * CGFloat(max(0, min(1, npElapsed / npDuration)))), height: 5), cornerRadius: 2.5).fill()
        }
    }

    /// Two wheels with their pressures. Drawn grey until a sensor has been heard.
    func drawTyresTile(in r: CGRect) {
        writeCtr("TYRES", x: r.midX, y: r.minY + 14, size: 11, color: DIMMER, bold: true)
        for (i, side) in [tyres?.front, tyres?.rear].enumerated() {
            let cx = r.minX + r.width * (i == 0 ? 0.27 : 0.73)
            writeCtr(i == 0 ? "F" : "R", x: cx, y: r.maxY - 14, size: 11, color: DIMMER, bold: true)
            let col: UIColor = side.map { $0.isLow ? RED : ($0.isStale ? DIM : WHITE) } ?? DIM
            writeCtr(side.map { String(format: "%.1f", $0.bar) } ?? "—", x: cx, y: r.midY + 4, size: 30, color: col, bold: true)
        }
    }
}
