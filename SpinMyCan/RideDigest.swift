// RideDigest.swift
// What the library, the statistics and the heat map need to know about a ride, without loading
// its thousands of points: a simplified line, time per gear, songs, places. Worked out once per
// ride and kept in a cache that can be rebuilt at any time (Application Support/ride_digests.json).
// Names given by the rider are not a cache: they live in Documents/ride_names.json.

import Foundation
import CoreLocation
import MapKit
import Combine

// MARK: — Digest

struct RideDigest: Codable, Equatable {
    struct Song: Codable, Equatable { var title: String; var artist: String; var sec: Double }

    static let currentVersion = 1
    var version = RideDigest.currentVersion
    var movingSec = 0
    var gearSec: [Double] = []              // index = gear, 0 = neutral; empty without the CAN board
    var songs: [Song] = []
    /// Simplified line, one piece per uninterrupted stretch: Int32 pairs, 1e-5 degree.
    var pieces: [Data] = []
    /// Town at the start, at the farthest point and at the end; nil = not looked up yet.
    var places: [String]?

    var lines: [[CLLocationCoordinate2D]] { pieces.map(Self.unpack) }

    static func pack(_ c: [CLLocationCoordinate2D]) -> Data {
        var d = Data(capacity: c.count * 8)
        for p in c { for v in [p.latitude, p.longitude] { withUnsafeBytes(of: Int32((v * 1e5).rounded()).littleEndian) { d.append(contentsOf: $0) } } }
        return d
    }
    static func unpack(_ d: Data) -> [CLLocationCoordinate2D] {
        d.withUnsafeBytes { raw in
            (0..<raw.count / 8).map { i in
                CLLocationCoordinate2D(latitude: Double(Int32(littleEndian: raw.loadUnaligned(fromByteOffset: i * 8, as: Int32.self))) / 1e5,
                                       longitude: Double(Int32(littleEndian: raw.loadUnaligned(fromByteOffset: i * 8 + 4, as: Int32.self))) / 1e5)
            }
        }
    }

    init() {}

    init(_ s: SessionSummary) {
        movingSec = s.movingSec
        gearSec = s.engineStats?.gearSeconds ?? []
        for (i, t) in (s.tracks ?? []).enumerated() {
            let end = i + 1 < s.tracks!.count ? s.tracks![i + 1].time : s.endTime
            let sec = max(0, end.timeIntervalSince(t.time))
            if let j = songs.firstIndex(where: { $0.title == t.title && $0.artist == t.artist }) { songs[j].sec += sec }
            else { songs.append(Song(title: t.title, artist: t.artist, sec: sec)) }
        }
        pieces = Self.stretches(s).map { Self.pack(Self.simplify($0, toleranceM: 15)) }
    }

    /// The GPS line cut where the recording was interrupted (over 5 minutes) or rides were joined.
    static func stretches(_ s: SessionSummary) -> [[CLLocationCoordinate2D]] {
        let joins = Set(s.mergedSegmentBoundaries ?? [])
        var out: [[CLLocationCoordinate2D]] = [], cur: [CLLocationCoordinate2D] = []
        var last: Date?
        for (i, p) in s.points.enumerated() where p.latitude != 0 || p.longitude != 0 {
            if let l = last, p.timestamp.timeIntervalSince(l) > 300 || joins.contains(i) { out.append(cur); cur = [] }
            cur.append(CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude))
            last = p.timestamp
        }
        out.append(cur)
        return out.filter { $0.count > 1 }
    }

    /// Douglas–Peucker: keeps the points farther than the tolerance from the straight line.
    static func simplify(_ c: [CLLocationCoordinate2D], toleranceM: Double) -> [CLLocationCoordinate2D] {
        guard c.count > 2 else { return c }
        let ky = 111_195.0, kx = ky * cos(c[0].latitude * .pi / 180)
        let xy = c.map { (x: ($0.longitude - c[0].longitude) * kx, y: ($0.latitude - c[0].latitude) * ky) }
        var keep = [Bool](repeating: false, count: c.count)
        keep[0] = true; keep[c.count - 1] = true
        var stack = [(0, c.count - 1)]
        while let (a, b) = stack.popLast() {
            guard b - a > 1 else { continue }
            let dx = xy[b].x - xy[a].x, dy = xy[b].y - xy[a].y, l2 = dx * dx + dy * dy
            var worst = 0.0, at = a
            for i in (a + 1)..<b {
                let px = xy[i].x - xy[a].x, py = xy[i].y - xy[a].y
                let f = l2 > 0 ? max(0, min(1, (px * dx + py * dy) / l2)) : 0
                let ex = px - f * dx, ey = py - f * dy, d = ex * ex + ey * ey
                if d > worst { worst = d; at = i }
            }
            if worst > toleranceM * toleranceM { keep[at] = true; stack += [(a, at), (at, b)] }
        }
        return c.indices.filter { keep[$0] }.map { c[$0] }
    }

    /// "Kraków → Zakopane", "Kraków ↺ Zakopane" for a loop, "Kraków" for a short one.
    var placeTitle: String? {
        guard let p = places, p.count == 3, !p[0].isEmpty else { return nil }
        let (start, far, end) = (p[0], p[1], p[2])
        if start == end { return far.isEmpty || far == start ? start : "\(start) ↺ \(far)" }
        return end.isEmpty ? start : "\(start) → \(end)"
    }

    /// Start, the point farthest from it, end.
    var keyPoints: [CLLocationCoordinate2D] {
        let all = lines.flatMap { $0 }
        guard let a = all.first, let b = all.last else { return [] }
        let far = all.max { RoutePlan.metres(a, $0) < RoutePlan.metres(a, $1) } ?? b
        return [a, far, b]
    }
}

// MARK: — Store

final class RideDigestStore: ObservableObject {
    static let shared = RideDigestStore()

    @Published private(set) var digests: [UUID: RideDigest] = [:]
    @Published private(set) var names: [UUID: String] = [:]
    /// Rides still to be read (older ones may have to come from iCloud); nil = done.
    @Published private(set) var pending: Int?

    private let cacheURL: URL, namesURL: URL
    private let q = DispatchQueue(label: "ride.digests", qos: .utility)
    private var running = false

    init(folder: URL? = nil) {
        let fm = FileManager.default
        let support = folder ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let docs = folder ?? fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        cacheURL = support.appendingPathComponent("ride_digests.json")
        namesURL = docs.appendingPathComponent("ride_names.json")
        digests = Self.read([UUID: RideDigest].self, cacheURL)?.filter { $0.value.version == RideDigest.currentVersion } ?? [:]
        names = Self.read([UUID: String].self, namesURL) ?? [:]
    }

    private static func read<T: Decodable>(_ t: T.Type, _ url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(t, from: $0) }
    }

    func title(_ m: SessionMeta) -> String {
        names[m.id] ?? digests[m.id]?.placeTitle ?? m.startTime.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    func rename(_ id: UUID, to name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        names[id] = n.isEmpty ? nil : n
        try? JSONEncoder().encode(names).write(to: namesURL, options: .atomic)
    }

    /// Reads the rides that have no digest yet, newest first, then looks up the towns.
    func refresh(_ library: [SessionMeta], load: @escaping (UUID) -> SessionSummary? = { SessionStorage.shared.load(id: $0) }) {
        let ids = Set(library.map(\.id))
        if digests.keys.contains(where: { !ids.contains($0) }) { digests = digests.filter { ids.contains($0.key) } }
        let missing = library.map(\.id).filter { digests[$0] == nil }
        guard !running else { return }
        running = true
        pending = missing.isEmpty ? nil : missing.count
        q.async { [weak self] in
            for (i, id) in missing.enumerated() {
                autoreleasepool {
                    guard let s = load(id) else { return }
                    let d = RideDigest(s)
                    DispatchQueue.main.async { self?.digests[id] = d; self?.pending = missing.count - i - 1 }
                }
            }
            DispatchQueue.main.async {
                self?.pending = nil
                self?.write()
                Task { @MainActor in await self?.findPlaces(); self?.running = false }
            }
        }
    }

    #if DEBUG
    func debugSet(_ d: [UUID: RideDigest]) { digests = d }
    #endif

    private func write() {
        let d = digests, url = cacheURL
        q.async { try? JSONEncoder().encode(d).write(to: url, options: .atomic) }
    }

    @MainActor
    private func findPlaces() async {
        #if DEBUG
        if ProcessInfo.processInfo.environment["FEATURE_TEST"] != nil { return }
        #endif
        var changed = false
        for (id, d) in digests where d.places == nil {
            let pts = d.keyPoints
            guard pts.count == 3 else { digests[id]?.places = []; continue }
            var out: [String] = []
            for (i, p) in pts.enumerated() {
                // A loop ends where it started and a short ride has no "far" — no need to ask twice.
                if i == 2, RoutePlan.metres(p, pts[0]) < 2000 { out.append(out[0]); continue }
                if i == 1, RoutePlan.metres(p, pts[0]) < 4000 { out.append(out[0]); continue }
                guard let name = await Self.town(p) else { if changed { write() }; return }     // no network — next time
                out.append(name)
                try? await Task.sleep(for: .milliseconds(400))      // the service limits how often it can be asked
            }
            digests[id]?.places = out
            changed = true
        }
        if changed { write() }
    }

    private static func town(_ c: CLLocationCoordinate2D) async -> String? {
        guard let r = MKReverseGeocodingRequest(location: CLLocation(latitude: c.latitude, longitude: c.longitude)),
              let item = try? await r.mapItems.first else { return nil }
        return item.addressRepresentations?.cityName ?? item.name ?? ""
    }

    // MARK: Library filters

    struct Filter: Equatable {
        enum Sort: String, CaseIterable { case date, distance, duration, speed, lean }
        var text = "", sort = Sort.date, year: Int?, minKm = 0.0, withEngine = false
        var isActive: Bool { year != nil || minKm > 0 || withEngine }
    }

    func apply(_ f: Filter, to library: [SessionMeta], calendar: Calendar = .current) -> [SessionMeta] {
        let words = f.text.lowercased().split(separator: " ").map(String.init)
        let out = library.filter { m in
            if let y = f.year, calendar.component(.year, from: m.startTime) != y { return false }
            if m.totalDistKm < f.minKm { return false }
            let d = digests[m.id]
            if f.withEngine, (d?.gearSec.reduce(0, +) ?? 0) <= 0 { return false }
            guard !words.isEmpty else { return true }
            // Name, towns, date in words, songs.
            let hay = ([title(m), m.startTime.formatted(.dateTime.weekday(.wide).day().month(.wide).year()),
                        m.startTime.formatted(date: .numeric, time: .omitted)]
                       + (d?.places ?? []) + (d?.songs.flatMap { [$0.title, $0.artist] } ?? [])).joined(separator: " ").lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
        switch f.sort {
        case .date:     return out.sorted { $0.startTime > $1.startTime }
        case .distance: return out.sorted { $0.totalDistKm > $1.totalDistKm }
        case .duration: return out.sorted { $0.durationSec > $1.durationSec }
        case .speed:    return out.sorted { $0.maxSpeedKmh > $1.maxSpeedKmh }
        case .lean:     return out.sorted { max($0.maxLeanLeft, $0.maxLeanRight) > max($1.maxLeanLeft, $1.maxLeanRight) }
        }
    }
}

// MARK: — Season statistics

struct SeasonStats: Equatable {
    struct Song: Equatable { var title: String; var artist: String; var sec: Double; var rides: Int }

    var year: Int?                          // nil = all years
    var rides = 0, days = 0
    var km = 0.0, movingSec = 0
    var kmPerMonth = [Double](repeating: 0, count: 12)
    var longest: SessionMeta?, fastest: SessionMeta?, deepest: SessionMeta?
    var leanLeft = 0.0, leanRight = 0.0
    var gearShare = [Double](repeating: 0, count: 7)      // 1–6 by index; sums to 1, or all zeros
    var songs: [Song] = []                  // most played first
    var topArtist: String?

    var favouriteGear: Int? { gearShare.max().flatMap { $0 > 0 ? gearShare.firstIndex(of: $0) : nil } }
    var bestMonth: Int? { kmPerMonth.max().flatMap { $0 > 0 ? kmPerMonth.firstIndex(of: $0) : nil } }

    static func compute(_ library: [SessionMeta], digests: [UUID: RideDigest], year: Int?, calendar: Calendar = .current) -> SeasonStats {
        var s = SeasonStats(year: year)
        let mine = library.filter { year == nil || calendar.component(.year, from: $0.startTime) == year }
        s.rides = mine.count
        s.days = Set(mine.map { calendar.startOfDay(for: $0.startTime) }).count
        var gears = [Double](repeating: 0, count: 7), songs: [String: Song] = [:], artists: [String: Double] = [:]
        for m in mine {
            s.km += m.totalDistKm
            s.kmPerMonth[calendar.component(.month, from: m.startTime) - 1] += m.totalDistKm
            s.leanLeft = max(s.leanLeft, m.maxLeanLeft); s.leanRight = max(s.leanRight, m.maxLeanRight)
            guard let d = digests[m.id] else { continue }
            s.movingSec += d.movingSec
            for (g, sec) in d.gearSec.enumerated() where (1...6).contains(g) { gears[g] += sec }
            for t in d.songs {
                let key = "\(t.title)\u{1}\(t.artist)"
                var x = songs[key] ?? Song(title: t.title, artist: t.artist, sec: 0, rides: 0)
                x.sec += t.sec; x.rides += 1; songs[key] = x
                if !t.artist.isEmpty { artists[t.artist, default: 0] += t.sec }
            }
        }
        s.longest = mine.max { $0.totalDistKm < $1.totalDistKm }
        s.fastest = mine.max { $0.maxSpeedKmh < $1.maxSpeedKmh }
        s.deepest = mine.max { max($0.maxLeanLeft, $0.maxLeanRight) < max($1.maxLeanLeft, $1.maxLeanRight) }
        let total = gears.reduce(0, +)
        if total > 0 { s.gearShare = gears.map { $0 / total } }
        s.songs = songs.values.sorted { ($0.sec, $1.title) > ($1.sec, $0.title) }
        s.topArtist = artists.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        return s
    }

    static func years(_ library: [SessionMeta], calendar: Calendar = .current) -> [Int] {
        Set(library.map { calendar.component(.year, from: $0.startTime) }).sorted(by: >)
    }
}

// MARK: — Heat map

/// How many rides went along each road. The map is cut into cells; a ride warms up the cells it
/// crosses and their neighbours (two passes over the same road are never on the same metre), each
/// cell once per ride.
enum RoadHeat {
    static let cellM = 45.0
    /// Upper bounds of the levels: 1 ride, 2, up to 4, up to 9, more.
    static let steps = [1, 2, 4, 9]
    static var levels: Int { steps.count + 1 }

    struct Run { var level: Int; var line: [CLLocationCoordinate2D] }

    static func level(_ n: Int) -> Int { steps.firstIndex { n <= $0 } ?? steps.count }

    static func compute(_ rides: [[[CLLocationCoordinate2D]]]) -> [Run] {
        struct Cell: Hashable { var x: Int32; var y: Int32 }
        guard let origin = rides.first?.first?.first else { return [] }
        let ky = 111_195.0 / cellM, kx = ky * cos(origin.latitude * .pi / 180)
        func cell(_ c: CLLocationCoordinate2D) -> Cell { Cell(x: Int32((c.longitude * kx).rounded(.down)), y: Int32((c.latitude * ky).rounded(.down))) }
        func dense(_ l: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
            var out: [CLLocationCoordinate2D] = l.first.map { [$0] } ?? []
            for (a, b) in zip(l, l.dropFirst()) {
                let n = max(1, Int((RoutePlan.metres(a, b) / (cellM * 0.7)).rounded(.up)))
                for i in 1...n {
                    let f = Double(i) / Double(n)
                    out.append(.init(latitude: a.latitude + (b.latitude - a.latitude) * f, longitude: a.longitude + (b.longitude - a.longitude) * f))
                }
            }
            return out
        }
        var count: [Cell: Int] = [:], fine: [[[CLLocationCoordinate2D]]] = []
        for ride in rides {
            let d = ride.map(dense)
            fine.append(d)
            var warm = Set<Cell>()
            for c in Set(d.joined().map(cell)) {
                for dx in Int32(-1)...1 { for dy in Int32(-1)...1 { warm.insert(Cell(x: c.x + dx, y: c.y + dy)) } }
            }
            for c in warm { count[c, default: 0] += 1 }
        }
        var runs: [Run] = []
        for line in fine.joined() {
            var cur: Run?
            // A few metres of another level (a crossing, a cell border) are not worth a new colour.
            var levels = line.map { level(count[cell($0)] ?? 1) }
            var i = 0
            while i < levels.count {
                var j = i
                while j + 1 < levels.count, levels[j + 1] == levels[i] { j += 1 }
                if i > 0, j < levels.count - 1, j - i < 8 { for k in i...j { levels[k] = levels[i - 1] } }
                i = j + 1
            }
            for (p, h) in zip(line, levels) {
                if cur?.level == h { cur!.line.append(p) } else {
                    cur?.line.append(p)                     // no gap between two colours
                    if let c = cur { runs.append(c) }
                    cur = Run(level: h, line: [p])
                }
            }
            if let c = cur, c.line.count > 1 { runs.append(c) }
        }
        return runs.map { Run(level: $0.level, line: RideDigest.simplify($0.line, toleranceM: 12)) }.sorted { $0.level < $1.level }
    }
}

// MARK: — Corners

struct Corner: Identifiable, Equatable {
    var id: Int
    var from: Int, to: Int              // indices in the ride's points
    var peak: Int
    var lean: Double                    // degrees at the peak; negative = left
    var minSpeed: Double, entrySpeed: Double, exitSpeed: Double
    var seconds: Double, metres: Double

    var isLeft: Bool { lean < 0 }

    /// Stretches leaned at least `minLean` to one side, 2 s or longer, faster than walking pace.
    static func find(_ p: [SessionPoint], minLean: Double = 15) -> [Corner] {
        var out: [Corner] = [], i = 0
        while i < p.count {
            guard abs(p[i].leanDeg) >= minLean, p[i].speedKmh > 20, p[i].latitude != 0 else { i += 1; continue }
            let left = p[i].leanDeg < 0
            var j = i
            while j + 1 < p.count, p[j + 1].timestamp.timeIntervalSince(p[j].timestamp) <= 3, p[j + 1].speedKmh > 15 {
                // One weaker sample in the middle does not split a corner in two.
                func on(_ k: Int) -> Bool { k < p.count && (p[k].leanDeg < 0) == left && abs(p[k].leanDeg) >= minLean * 0.6 }
                if on(j + 1) { j += 1 } else if on(j + 2), abs(p[j + 1].leanDeg) < minLean { j += 2 } else { break }
            }
            let sec = p[j].timestamp.timeIntervalSince(p[i].timestamp)
            if sec >= 2 {
                let r = p[i...j]
                let peak = r.max { abs($0.leanDeg) < abs($1.leanDeg) }!
                let k = r.firstIndex { $0.id == peak.id } ?? i
                var m = 0.0
                for (a, b) in zip(r, r.dropFirst()) {
                    m += RoutePlan.metres(.init(latitude: a.latitude, longitude: a.longitude), .init(latitude: b.latitude, longitude: b.longitude))
                }
                out.append(Corner(id: out.count, from: i, to: j, peak: k, lean: max(-65, min(65, peak.leanDeg)),
                                  minSpeed: r.map(\.speedKmh).min() ?? 0, entrySpeed: p[i].speedKmh, exitSpeed: p[j].speedKmh,
                                  seconds: sec, metres: m))
            }
            i = j + 1
        }
        return out
    }
}
