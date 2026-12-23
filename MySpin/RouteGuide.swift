// RouteGuide.swift
// Guidance along a route — pure geometry, no maps and no network, covered by FeatureSelfTest.
//
//   RoutePlan   — the line to follow and the maneuvers on it, measured in metres from the start.
//                 Built from Apple's route steps, from a GPX track, or by joining both.
//   RouteGuide  — where we are on that line: metres done, metres to the next maneuver,
//                 whether we have left the route, and what to say when.
//
// How Apple lays out its steps (checked on real routes, 2026-12): the instruction of a step is
// what to do at the END of the step's line. The direction of a turn is taken from the geometry,
// so it does not depend on the language; the text only adds what geometry cannot tell
// (roundabout exit, "keep left", the side of a very gentle turn).

import Foundation
import CoreLocation

// MARK: — Maneuver

enum Maneuver: Equatable {
    case straight, slightLeft, left, sharpLeft, slightRight, right, sharpRight
    case keepLeft, keepRight, uTurn
    case roundabout(exit: Int?)
    case waypoint, arrive
    case reroute                    // the route is being worked out again

    /// From the change of heading in degrees (negative = left).
    static func from(angle a: Double) -> Maneuver {
        switch a {
        case ..<(-165): return .uTurn
        case ..<(-125): return .sharpLeft
        case ..<(-45):  return .left
        case ..<(-18):  return .slightLeft
        case ...18:     return .straight
        case ...45:     return .slightRight
        case ...125:    return .right
        case ...165:    return .sharpRight
        default:        return .uTurn
        }
    }

    /// Geometry first, then what only the text knows (Polish and English instructions).
    static func from(angle: Double, text: String) -> Maneuver {
        let t = text.lowercased()
        func has(_ words: String...) -> Bool { words.contains { t.contains($0) } }
        if has("rondzie", "rondo", "roundabout", "rotary", "traffic circle") { return .roundabout(exit: exitNumber(t)) }
        if has("zawróć", "u-turn") { return .uTurn }
        if has("trzymaj się lewej", "keep left") { return .keepLeft }
        if has("trzymaj się prawej", "keep right") { return .keepRight }
        let g = from(angle: angle)
        // The side named first in the text ("Skręć w prawo w Lewą" is a right turn).
        let l = ["w lewo", "lewej", "left"].compactMap { t.range(of: $0)?.lowerBound }.min()
        let r = ["w prawo", "prawej", "right"].compactMap { t.range(of: $0)?.lowerBound }.min()
        guard let side = [l, r].compactMap({ $0 }).min() else { return g }
        let isLeft = side == l
        switch g {
        case .straight: return isLeft ? .slightLeft : .slightRight
        case .slightLeft, .left, .sharpLeft:    return isLeft ? g : .slightRight
        case .slightRight, .right, .sharpRight: return isLeft ? .slightLeft : g
        default: return g
        }
    }

    static func exitNumber(_ t: String) -> Int? {
        let words = [["pierwsz", "first"], ["drug", "second"], ["trzeci", "third"], ["czwart", "fourth"],
                     ["piąt", "fifth"], ["szóst", "sixth"]]
        for (i, w) in words.enumerated() where w.contains(where: { t.contains($0) }) { return i + 1 }
        let pattern = #"(\d)(?:\.|st|nd|rd|th)"#
        guard let m = t.range(of: pattern, options: .regularExpression) else { return nil }
        return Int(String(t[m].prefix(1)))
    }

    /// What to say and show when the route has no words of its own (GPX tracks).
    var words: String {
        switch self {
        case .straight:    return String(localized: "Jedź prosto")
        case .slightLeft:  return String(localized: "Lekko w lewo")
        case .left:        return String(localized: "Skręć w lewo")
        case .sharpLeft:   return String(localized: "Ostro w lewo")
        case .slightRight: return String(localized: "Lekko w prawo")
        case .right:       return String(localized: "Skręć w prawo")
        case .sharpRight:  return String(localized: "Ostro w prawo")
        case .keepLeft:    return String(localized: "Trzymaj się lewej")
        case .keepRight:   return String(localized: "Trzymaj się prawej")
        case .uTurn:       return String(localized: "Zawróć")
        case .roundabout(let n):
            return n.map { String(localized: "Na rondzie zjazd \($0)") } ?? String(localized: "Na rondzie")
        case .waypoint:    return String(localized: "Przystanek")
        case .arrive:      return String(localized: "Cel")
        case .reroute:     return String(localized: "Przeliczam trasę…")
        }
    }
}

// MARK: — Plan

struct RoutePlan {
    struct Point: Equatable {
        var kind: Maneuver
        var text: String
        var distM: Double           // metres from the start of the route
    }

    private(set) var coords: [CLLocationCoordinate2D] = []
    private(set) var cum: [Double] = []             // metres from the start to coords[i]
    private(set) var maneuvers: [Point] = []        // sorted; the last one is .arrive
    private(set) var travelTime: TimeInterval = 0

    var lengthM: Double { cum.last ?? 0 }
    var isEmpty: Bool { coords.count < 2 }

    static func metres(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let k = Double.pi / 180, r = 6_371_000.0
        let x = (b.longitude - a.longitude) * k * cos((a.latitude + b.latitude) / 2 * k), y = (b.latitude - a.latitude) * k
        return r * (x * x + y * y).squareRoot()
    }

    private mutating func appendLine(_ line: [CLLocationCoordinate2D]) {
        for c in line {
            if let last = coords.last {
                let d = Self.metres(last, c)
                if d < 0.5 { continue }             // steps repeat the point where they meet
                cum.append((cum.last ?? 0) + d)
            } else {
                cum.append(0)
            }
            coords.append(c)
        }
    }

    /// From route steps: the line of each step and the instruction for its end.
    static func fromSteps(_ steps: [(line: [CLLocationCoordinate2D], text: String)], travelTime: TimeInterval,
                          destination: String) -> RoutePlan {
        var p = RoutePlan()
        p.travelTime = travelTime
        var raw: [(text: String, distM: Double)] = []
        for s in steps {
            p.appendLine(s.line)
            if !s.text.isEmpty { raw.append((s.text, p.lengthM)) }
        }
        for r in raw where r.distM < p.lengthM - 1 && r.distM > 1 {
            p.maneuvers.append(Point(kind: .from(angle: p.turn(at: r.distM), text: r.text), text: r.text, distM: r.distM))
        }
        p.maneuvers.append(Point(kind: .arrive, text: destination, distM: p.lengthM))
        return p
    }

    /// From a bare line (GPX track): turns are found in its shape.
    static func fromTrack(_ line: [CLLocationCoordinate2D], destination: String, speedMS: Double = 16) -> RoutePlan {
        var p = RoutePlan()
        p.appendLine(line)
        guard !p.isEmpty else { return p }
        p.travelTime = p.lengthM / speedMS
        // Sample the turn every 10 m and keep the local maxima: a bend of the road changes the
        // heading slowly, a junction within a few metres.
        var d = 30.0, best: (d: Double, a: Double)?
        while d < p.lengthM - 30 {
            let a = p.turn(at: d, reach: 18)
            if abs(a) >= 50 {
                if abs(a) > abs(best?.a ?? 0) { best = (d, a) }
            } else if let b = best {
                p.addTrackTurn(b); best = nil
            }
            d += 10
        }
        if let b = best { p.addTrackTurn(b) }
        p.maneuvers.append(Point(kind: .arrive, text: destination, distM: p.lengthM))
        return p
    }

    private mutating func addTrackTurn(_ t: (d: Double, a: Double)) {
        // Hairpins and tight bends would announce themselves all the way up a mountain pass:
        // a junction has a straight-ish road before and after it.
        let calm = abs(turn(at: t.d - 45, reach: 18)) < 30 && abs(turn(at: t.d + 45, reach: 18)) < 30
        guard calm else { return }
        let kind = Maneuver.from(angle: t.a)
        maneuvers.append(Point(kind: kind, text: kind.words, distM: t.d))
    }

    /// Joins the next leg on; the end of this one becomes a stop on the way.
    mutating func append(_ next: RoutePlan, stopName: String?) {
        guard !next.isEmpty else { return }
        let base = lengthM
        if let i = maneuvers.lastIndex(where: { $0.kind == .arrive }) {
            if let stopName { maneuvers[i] = Point(kind: .waypoint, text: stopName, distM: base) } else { maneuvers.remove(at: i) }
        }
        appendLine(next.coords)
        let shift = lengthM - next.lengthM          // the gap between the two lines, if any
        maneuvers += next.maneuvers.map { Point(kind: $0.kind, text: $0.text, distM: $0.distM + shift) }
        travelTime += next.travelTime
    }

    /// The point `d` metres from the start.
    func coord(at d: Double) -> CLLocationCoordinate2D {
        guard coords.count > 1 else { return coords.first ?? CLLocationCoordinate2D() }
        let i = index(at: d)
        let len = cum[i + 1] - cum[i], f = len > 0 ? max(0, min(1, (d - cum[i]) / len)) : 0
        let a = coords[i], b = coords[i + 1]
        return CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * f,
                                      longitude: a.longitude + (b.longitude - a.longitude) * f)
    }

    /// Index of the segment that contains the distance (binary search).
    func index(at d: Double) -> Int {
        var lo = 0, hi = cum.count - 1
        while hi - lo > 1 {
            let m = (lo + hi) / 2
            if cum[m] <= d { lo = m } else { hi = m }
        }
        return lo
    }

    static func bearing(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let x = (b.longitude - a.longitude) * cos((a.latitude + b.latitude) / 2 * .pi / 180), y = b.latitude - a.latitude
        return atan2(x, y) * 180 / .pi
    }

    /// Change of heading at a place on the route: the direction `reach` metres before against
    /// the direction `reach` metres after. −180…180, negative = left.
    func turn(at d: Double, reach: Double = 25) -> Double {
        guard d > 1, d < lengthM - 1 else { return 0 }
        let here = coord(at: d)
        var a = Self.bearing(here, coord(at: min(lengthM, d + reach))) - Self.bearing(coord(at: max(0, d - reach)), here)
        while a > 180 { a -= 360 }
        while a < -180 { a += 360 }
        return a
    }

    /// Points of the line between two distances (for drawing just the part near us).
    func slice(from a: Double, to b: Double) -> [CLLocationCoordinate2D] {
        guard !isEmpty, b > a else { return [] }
        let lo = max(0, a), hi = min(lengthM, b)
        guard hi > lo else { return [] }
        let i = index(at: lo), j = index(at: hi)
        return [coord(at: lo)] + (i < j ? Array(coords[(i + 1)...j]) : []) + [coord(at: hi)]
    }
}

// MARK: — Guide

struct RouteGuide {
    enum Event: Equatable {
        case none
        case say(String)
        case stopReached(String)
        case offRoute               // leave it to the caller to work out a new route
        case arrived
    }

    /// Farther than this from the line (plus the GPS error) for `offFixes` fixes in a row = off the route.
    static let offRouteM = 45.0
    static let offFixes = 4

    private(set) var plan: RoutePlan
    private(set) var progressM = 0.0
    private(set) var lateralM = 0.0
    private(set) var isOff = false
    private var offCount = 0
    private var next = 0                    // index of the maneuver ahead
    private var said = Set<Int>()           // announcements already made for it: 0 = far, 1 = near
    private var started = false

    init(_ plan: RoutePlan) { self.plan = plan }

    var nextManeuver: RoutePlan.Point? { next < plan.maneuvers.count ? plan.maneuvers[next] : nil }
    /// The one right after it, when it follows so closely that the rider should know in advance.
    var thenManeuver: RoutePlan.Point? {
        guard next + 1 < plan.maneuvers.count, plan.maneuvers[next + 1].distM - plan.maneuvers[next].distM < 250 else { return nil }
        return plan.maneuvers[next + 1]
    }
    var toNextM: Double { max(0, (nextManeuver?.distM ?? plan.lengthM) - progressM) }
    var remainingM: Double { max(0, plan.lengthM - progressM) }
    var remainingTime: TimeInterval { plan.lengthM > 0 ? plan.travelTime * remainingM / plan.lengthM : 0 }

    /// Stops not reached yet, by name and place (for working the route out again).
    var stopsLeft: Int { plan.maneuvers[min(next, plan.maneuvers.count)...].filter { $0.kind == .waypoint }.count }

    /// Position from GPS, about once a second.
    mutating func update(_ here: CLLocationCoordinate2D, accuracy: Double, speedMS: Double) -> Event {
        guard !plan.isEmpty else { return .none }
        locate(here)

        let limit = Self.offRouteM + min(max(0, accuracy), 40)
        if lateralM > limit {
            offCount += 1
            if offCount >= Self.offFixes, !isOff { isOff = true; return .offRoute }
            return .none
        }
        offCount = 0; isOff = false

        // Passed a maneuver (or standing on it): on to the next one.
        while let m = nextManeuver, progressM >= m.distM - (m.kind == .arrive || m.kind == .waypoint ? 25 : 8) {
            next += 1; said = []
            if m.kind == .arrive { return .arrived }
            if m.kind == .waypoint { return .stopReached(m.text) }
        }
        return announcement(speedMS: speedMS)
    }

    /// First "in 600 m, turn right" about 20 s ahead, then "turn right" 5 s before it.
    private mutating func announcement(speedMS: Double) -> Event {
        guard let m = nextManeuver, m.kind != .straight else { return .none }
        let d = toNextM
        let far = max(250, min(900, speedMS * 20)), near = max(45, min(180, speedMS * 5))
        let text = m.kind == .arrive ? String(localized: "cel: \(m.text)") : m.text
        if d <= near, !said.contains(1) {
            said = [0, 1]
            return .say(m.kind == .arrive ? String(localized: "Dojeżdżasz do celu") : m.text)
        }
        if (d <= far || !started), !said.contains(0), d > near {
            // The first prompt after setting off may come kilometres early — it does not
            // replace the one shortly before the turn.
            if d <= far * 1.3 { said.insert(0) }
            started = true
            return .say(String(localized: "Za \(Self.spoken(d)): \(text)"))
        }
        return .none
    }

    static func spoken(_ m: Double) -> String {
        if m >= 1950 { return String(localized: "\(Int((m / 1000).rounded())) km") }
        if m >= 950 { return String(format: String(localized: "%.1f km"), (m / 100).rounded() / 10) }
        let step = m >= 200 ? 50.0 : 10.0
        return String(localized: "\(Int((m / step).rounded() * step)) m")
    }

    /// Finds us on the line. Looks around the last place first, so a route that crosses or
    /// repeats itself keeps its order; the whole line is searched only when that fails.
    private mutating func locate(_ here: CLLocationCoordinate2D) {
        let near = nearest(here, from: progressM - 60, to: progressM + 700)
        if near.lateral <= Self.offRouteM || !started && progressM == 0 && near.lateral < 200 {
            progressM = max(progressM - 30, near.dist); lateralM = near.lateral
            return
        }
        let any = nearest(here, from: 0, to: plan.lengthM)
        if any.lateral < 25, any.dist > progressM {          // took a shortcut and is back on the line
            progressM = any.dist; lateralM = any.lateral
            while let m = nextManeuver, m.distM < progressM, m.kind != .waypoint, m.kind != .arrive { next += 1; said = [] }
        } else {
            lateralM = near.lateral
        }
    }

    /// How far a place is from the line.
    func distance(to here: CLLocationCoordinate2D) -> Double { nearest(here, from: 0, to: plan.lengthM).lateral }

    /// Metres along the line to the place closest to `here`.
    func closest(to here: CLLocationCoordinate2D) -> Double { nearest(here, from: 0, to: plan.lengthM).dist }

    /// Where to get back on the line after leaving it: the closest place that is still ahead,
    /// a little further on so the way back does not start with a U-turn.
    func rejoinPoint(from here: CLLocationCoordinate2D, after done: Double) -> Double {
        let n = nearest(here, from: done, to: done + 5000)
        return min(plan.lengthM, max(done, n.dist) + min(400, n.lateral))
    }

    private func nearest(_ p: CLLocationCoordinate2D, from a: Double, to b: Double) -> (dist: Double, lateral: Double) {
        let i0 = plan.index(at: max(0, a)), i1 = plan.index(at: min(plan.lengthM, max(0, b)))
        let ky = 111_195.0, kx = ky * cos(p.latitude * .pi / 180)
        var best = (dist: progressM, lateral: Double.greatestFiniteMagnitude)
        for i in i0...max(i0, i1) {
            let ax = (plan.coords[i].longitude - p.longitude) * kx, ay = (plan.coords[i].latitude - p.latitude) * ky
            let bx = (plan.coords[i + 1].longitude - p.longitude) * kx, by = (plan.coords[i + 1].latitude - p.latitude) * ky
            let dx = bx - ax, dy = by - ay, l2 = dx * dx + dy * dy
            let f = l2 > 0 ? max(0, min(1, -(ax * dx + ay * dy) / l2)) : 0
            let x = ax + f * dx, y = ay + f * dy, d = (x * x + y * y).squareRoot()
            if d < best.lateral { best = (plan.cum[i] + f * (plan.cum[i + 1] - plan.cum[i]), d) }
        }
        return best
    }
}
