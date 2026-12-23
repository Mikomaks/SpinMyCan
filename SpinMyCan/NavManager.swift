// NavManager.swift
// Turn-by-turn navigation on Apple Maps data: finding places, working routes out, following
// them (RouteGuide), voice prompts. A route can have stops on the way or be a GPX track.

import MapKit
import CoreLocation
import AVFoundation
import Combine

// MARK: — Types

struct NavStop: Identifiable, Equatable, Codable {
    var id = UUID()
    var name: String
    var lat: Double
    var lon: Double

    var coord: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }

    init(name: String, coord: CLLocationCoordinate2D) { self.name = name; lat = coord.latitude; lon = coord.longitude }
    init(_ item: MKMapItem) { self.init(name: item.name ?? String(localized: "Cel"), coord: item.location.coordinate) }
}

/// What the dashboard needs to draw the navigation. A value copied under a lock, because the
/// frames are drawn on another thread.
struct NavSnapshot {
    var maneuver: Maneuver
    var text: String
    var toNextM: Double
    var then: Maneuver?             // the next maneuver, when it follows at once
    var remainingM: Double
    var remainingTime: TimeInterval
    var speedMS: Double = 0
    var at: TimeInterval = 0        // uptime of the GPS fix behind it

    /// Positions come once a second, frames a dozen times: count the metres down in between.
    func advanced(to now: TimeInterval) -> NavSnapshot {
        var s = self
        let d = speedMS * max(0, min(1.5, now - at))
        s.toNextM = max(0, toNextM - d)
        s.remainingM = max(0, remainingM - d)
        return s
    }
}

struct RouteOptions: Equatable {
    var avoidHighways = false
    var avoidTolls = false
}

/// Works routes out with Apple's directions service.
enum RouteMaker {
    struct Failure: LocalizedError { var errorDescription: String? }

    static func leg(from a: CLLocationCoordinate2D, to b: NavStop, options: RouteOptions) async throws -> RoutePlan {
        let r = MKDirections.Request()
        r.source = MKMapItem(location: CLLocation(latitude: a.latitude, longitude: a.longitude), address: nil)
        r.destination = MKMapItem(location: CLLocation(latitude: b.lat, longitude: b.lon), address: nil)
        r.transportType = .automobile
        r.highwayPreference = options.avoidHighways ? .avoid : .any
        r.tollPreference = options.avoidTolls ? .avoid : .any
        guard let route = try await MKDirections(request: r).calculate().routes.first else {
            throw Failure(errorDescription: String(localized: "Nie udało się policzyć trasy"))
        }
        return .fromSteps(route.steps.map { ($0.polyline.coordinatesArray(), $0.instructions) },
                          travelTime: route.expectedTravelTime, destination: b.name)
    }

    /// From here through all the stops, in order.
    static func route(from here: CLLocationCoordinate2D, stops: [NavStop], options: RouteOptions) async throws -> RoutePlan {
        var plan = RoutePlan(), at = here
        for (i, s) in stops.enumerated() {
            let l = try await leg(from: at, to: s, options: options)
            if plan.isEmpty { plan = l } else { plan.append(l, stopName: stops[i - 1].name) }
            at = s.coord
        }
        return plan
    }

    /// To the track (when it does not start here) and then along it. `join` = metres from the
    /// start of the track where we want to get on it.
    static func track(_ track: RoutePlan, join: Double, from here: CLLocationCoordinate2D, name: String,
                      options: RouteOptions) async throws -> RoutePlan {
        let rest = join > 1 ? RoutePlan.fromTrack(track.slice(from: join, to: track.lengthM), destination: name) : track
        guard let start = rest.coords.first, RoutePlan.metres(here, start) > 60 else { return rest }
        var plan = try await leg(from: here, to: NavStop(name: name, coord: start), options: options)
        plan.append(rest, stopName: nil)
        return plan
    }
}

// MARK: — Manager

final class NavManager: NSObject, ObservableObject {

    @Published private(set) var isActive = false
    @Published private(set) var destinationName = ""
    @Published private(set) var current: NavSnapshot?
    @Published private(set) var stops: [NavStop] = []       // still to visit, the destination last
    @Published var searchResults: [MKMapItem] = []
    @Published var statusNote = ""
    @Published var voiceEnabled = UserDefaults.standard.object(forKey: "nav.voice") as? Bool ?? true {
        didSet { UserDefaults.standard.set(voiceEnabled, forKey: "nav.voice") }
    }
    @Published private(set) var recents: [NavStop] = NavManager.loadRecents()

    var nextInstruction: String { current?.text ?? "—" }
    var distanceToNext: Double { current?.toNextM ?? 0 }
    var remainingDistance: Double { current?.remainingM ?? 0 }
    var remainingTime: Double { current?.remainingTime ?? 0 }

    private var guide: RouteGuide?
    private var track: RoutePlan?                   // set when we follow a GPX track
    private var options = RouteOptions()
    private var rerouting: Task<Void, Never>?
    private var lastRerouteAt = Date.distantPast
    private var here: CLLocationCoordinate2D?
    private var waitingForGPS: [NavStop]?
    private let synth = AVSpeechSynthesizer()

    private let lock = NSLock()
    private var shared: NavSnapshot?
    private var sharedLine: [CLLocationCoordinate2D] = []

    override init() {
        super.init()
        synth.delegate = self
    }

    // MARK: Finding places

    func search(_ query: String, near coord: CLLocationCoordinate2D?) {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        statusNote = String(localized: "Szukam…")
        Task { @MainActor in
            let items = await Self.find(query, near: coord)
            searchResults = items
            statusNote = items.isEmpty ? String(localized: "Brak wyników") : ""
        }
    }

    static func find(_ query: String, near coord: CLLocationCoordinate2D?) async -> [MKMapItem] {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = query
        if let coord {
            req.region = MKCoordinateRegion(center: coord, latitudinalMeters: 40000, longitudinalMeters: 40000)
        }
        return (try? await MKLocalSearch(request: req).start())?.mapItems ?? []
    }

    // MARK: Links from Apple Maps (share, or copy and paste)

    /// Wspólne wejście dla share sheet i „wklej link". Stare linki (?ll=…) parsujemy
    /// lokalnie; nowe krótkie (maps.apple/p/…) NIE mają współrzędnych w URL —
    /// pobieramy stronę przez sieć i wyciągamy je z przekierowania albo HTML.
    func navigateToSharedLink(_ link: String, name: String?, from coord: CLLocationCoordinate2D?) {
        if let dest = Self.parseCoordinate(from: link) {
            navigate(to: dest, name: name, from: coord)
            return
        }
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.hasPrefix("http") == true else {
            statusNote = String(localized: "Nie znalazłem współrzędnych w linku")
            return
        }
        statusNote = String(localized: "Rozwiązuję link…")
        URLSession.shared.dataTask(with: url) { [weak self] data, resp, _ in
            let finalURL = resp?.url?.absoluteString ?? ""
            let html = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let dest = Self.parseCoordinate(from: finalURL) ?? Self.extractCoordinate(fromHTML: html)
            DispatchQueue.main.async {
                guard let self else { return }
                if let dest {
                    self.navigate(to: dest, name: name, from: coord)
                } else {
                    self.statusNote = String(localized: "Link bez współrzędnych — użyj Udostępnij → SpinMyCan Nawiguj")
                }
            }
        }.resume()
    }

    /// Szuka pary lat,lon w HTML strony maps.apple.com (parametry snapshotów map,
    /// osadzony JSON miejsca itp.). Kolejność wzorców: od najbardziej wiarygodnych.
    static func extractCoordinate(fromHTML html: String) -> CLLocationCoordinate2D? {
        guard !html.isEmpty else { return nil }
        let patterns = [
            #"center=(-?\d+\.\d+)(?:,|%2C)(-?\d+\.\d+)"#,
            #"coordinate=(-?\d+\.\d+)(?:,|%2C)(-?\d+\.\d+)"#,
            #"[?&]ll=(-?\d+\.\d+)(?:,|%2C)(-?\d+\.\d+)"#,
            #""latitude"\s*:\s*(-?\d+\.\d+)\s*,\s*"longitude"\s*:\s*(-?\d+\.\d+)"#
        ]
        let range = NSRange(html.startIndex..., in: html)
        for pat in patterns {
            guard let re = try? NSRegularExpression(pattern: pat),
                  let m = re.firstMatch(in: html, range: range),
                  m.numberOfRanges >= 3,
                  let r1 = Range(m.range(at: 1), in: html),
                  let r2 = Range(m.range(at: 2), in: html),
                  let lat = Double(html[r1]), let lon = Double(html[r2]),
                  abs(lat) <= 90, abs(lon) <= 180, lat != 0 || lon != 0
            else { continue }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        return nil
    }

    /// Wyciąga „lat,lon" z parametrów linku Apple Maps (ll/daddr/coordinate/q/sll).
    static func parseCoordinate(from link: String) -> CLLocationCoordinate2D? {
        guard let comps = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        let items = comps.queryItems ?? []
        for key in ["ll", "daddr", "coordinate", "sll", "center", "q"] {
            guard let v = items.first(where: { $0.name.lowercased() == key })?.value else { continue }
            let p = v.split(separator: ",")
            if p.count >= 2, let lat = Double(p[0]), let lon = Double(p[1]),
               abs(lat) <= 90, abs(lon) <= 180 {
                return CLLocationCoordinate2D(latitude: lat, longitude: lon)
            }
        }
        return nil
    }

    private func navigate(to dest: CLLocationCoordinate2D, name: String?, from coord: CLLocationCoordinate2D?) {
        let stop = NavStop(name: name ?? String(localized: "Cel z Apple Maps"), coord: dest)
        if let coord { start([stop], from: coord) } else {
            waitingForGPS = [stop]                      // the app was just opened by the share sheet
            statusNote = String(localized: "Czekam na GPS…")
        }
    }

    // MARK: Starting and stopping

    /// Works the route out and sets off at once (shared link, recent place).
    func start(_ stops: [NavStop], from coord: CLLocationCoordinate2D, options: RouteOptions = .saved) {
        guard !stops.isEmpty else { return }
        statusNote = String(localized: "Liczę trasę…")
        Task { @MainActor in
            do {
                let plan = try await RouteMaker.route(from: coord, stops: stops, options: options)
                follow(plan, stops: stops, options: options)
            } catch {
                statusNote = String(localized: "Nie udało się policzyć trasy")
            }
        }
    }

    /// Sets off along a route that is ready (from the planner). `track` = the GPX line, if it is one.
    func follow(_ plan: RoutePlan, stops: [NavStop], options: RouteOptions = .saved, track: RoutePlan? = nil) {
        guard !plan.isEmpty, let last = stops.last else { return }
        rerouting?.cancel(); rerouting = nil
        guide = RouteGuide(plan)
        self.stops = stops
        self.options = options
        self.track = track
        destinationName = last.name
        searchResults = []; statusNote = ""
        isActive = true
        if track == nil { remember(last) }
        publish(speedMS: 0)
    }

    func stop() {
        rerouting?.cancel(); rerouting = nil
        isActive = false; guide = nil; track = nil; stops = []
        destinationName = ""; searchResults = []; statusNote = ""
        publish(speedMS: 0)
    }

    /// Drops the next stop and goes on to the one after it.
    func skipStop() {
        guard stops.count > 1, track == nil, let here else { return }
        stops.removeFirst()
        reroute(from: here, force: true)
    }

    // MARK: Position (from GPS, about once a second)

    func update(location: CLLocationCoordinate2D, accuracy: Double, speedKmh: Double) {
        here = location
        if let stops = waitingForGPS { waitingForGPS = nil; start(stops, from: location) }
        guard isActive, var g = guide else { return }
        let v = max(0, speedKmh / 3.6)
        let wasOff = g.isOff
        let event = g.update(location, accuracy: accuracy, speedMS: v)
        guide = g
        switch event {
        case .none: break
        case .say(let text): speak(text)
        case .stopReached(let name):
            if stops.count > 1 { stops.removeFirst() }
            speak(String(localized: "Przystanek: \(name)"))
        case .offRoute: speak(String(localized: "Przeliczam trasę"))
        case .arrived:
            speak(String(localized: "Dojechałeś do celu"))
            finishArrived()
            return
        }
        if g.isOff { reroute(from: location) }
        if wasOff, !g.isOff { rerouting?.cancel(); rerouting = nil; statusNote = "" }     // back on the line by ourselves
        publish(speedMS: v)
    }

    private func finishArrived() {
        stop()
        // The flag stays on the dash for a while, so the end of the route is not just a blank banner.
        let s = NavSnapshot(maneuver: .arrive, text: String(localized: "Dojechałeś do celu 🏁"), toNextM: 0, then: nil, remainingM: 0, remainingTime: 0)
        lock.lock(); shared = s; lock.unlock()
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, !self.isActive else { return }
            self.lock.lock(); self.shared = nil; self.lock.unlock()
        }
    }

    /// Off the route: a new one from here through the stops that are left; back to the line when
    /// following a track. Tries again every 10 s (no signal in the mountains is normal).
    private func reroute(from here: CLLocationCoordinate2D, force: Bool = false) {
        guard force || (rerouting == nil && Date().timeIntervalSince(lastRerouteAt) > 10) else { return }
        rerouting?.cancel()
        lastRerouteAt = Date()
        statusNote = String(localized: "Przeliczam trasę…")
        let stops = stops, options = options, track = track, name = destinationName
        rerouting = Task { @MainActor [weak self] in
            var plan: RoutePlan?
            if let track {
                let probe = RouteGuide(track)
                let join = probe.rejoinPoint(from: here, after: self?.trackProgress ?? 0)
                plan = try? await RouteMaker.track(track, join: join, from: here, name: name, options: options)
            } else {
                plan = try? await RouteMaker.route(from: here, stops: stops, options: options)
            }
            guard let self, !Task.isCancelled, self.isActive else { return }
            self.rerouting = nil
            guard let plan, !plan.isEmpty else {
                self.statusNote = String(localized: "Brak zasięgu — próbuję dalej")
                return
            }
            self.guide = RouteGuide(plan)
            self.statusNote = ""
            self.publish(speedMS: 0)
        }
    }

    /// How far along the GPX track we have got (the followed route also has the way to it).
    private var trackProgress: Double {
        guard let g = guide, let track else { return 0 }
        return max(0, track.lengthM - g.remainingM)
    }

    private func publish(speedMS: Double) {
        var s: NavSnapshot?
        var line: [CLLocationCoordinate2D] = []
        if isActive, let g = guide {
            line = g.plan.slice(from: g.progressM - 30, to: g.progressM + 5000)
            if g.isOff {
                s = NavSnapshot(maneuver: .reroute, text: Maneuver.reroute.words, toNextM: g.lateralM, then: nil,
                                remainingM: g.remainingM, remainingTime: g.remainingTime)
            } else {
                let m = g.nextManeuver
                s = NavSnapshot(maneuver: m?.kind ?? .straight, text: m?.text ?? Maneuver.straight.words, toNextM: g.toNextM,
                                then: g.thenManeuver?.kind, remainingM: g.remainingM, remainingTime: g.remainingTime,
                                speedMS: speedMS, at: ProcessInfo.processInfo.systemUptime)
            }
        }
        current = s
        lock.lock(); shared = s; sharedLine = line; lock.unlock()
    }

    // MARK: For other threads

    /// For the renderer: the state at this very moment.
    func snapshot() -> NavSnapshot? {
        lock.lock(); defer { lock.unlock() }
        return shared?.advanced(to: ProcessInfo.processInfo.systemUptime)
    }

    /// The part of the route worth drawing on the map: from here a few kilometres ahead.
    func lineAhead() -> [CLLocationCoordinate2D] {
        lock.lock(); defer { lock.unlock() }
        return sharedLine
    }

    // MARK: Weather along the route

    /// Speed Apple expects on this route (m/s).
    var cruiseSpeedMS: Double {
        guard let p = guide?.plan, p.travelTime > 0 else { return 12 }
        return max(3, p.lengthM / p.travelTime)
    }

    /// Points every `stepM` metres from here on; the last one is the destination when it fits.
    func pointsAhead(from here: CLLocationCoordinate2D, stepM: Double, maxCount: Int) -> (points: [RoutePoint], reachesEnd: Bool) {
        guard isActive, let g = guide, !g.plan.isEmpty else { return ([], false) }
        var out = [RoutePoint(coord: here, distM: 0)], d = stepM
        while d < g.remainingM, out.count < maxCount {
            out.append(RoutePoint(coord: g.plan.coord(at: g.progressM + d), distM: d))
            d += stepM
        }
        let reaches = d >= g.remainingM
        if reaches, out.count < maxCount + 1, let end = g.plan.coords.last, g.remainingM - (out.last?.distM ?? 0) > 500 {
            out.append(RoutePoint(coord: end, distM: g.remainingM))
        }
        return (out, reaches)
    }

    // MARK: Recent places

    private static func loadRecents() -> [NavStop] {
        UserDefaults.standard.data(forKey: "nav.recents").flatMap { try? JSONDecoder().decode([NavStop].self, from: $0) } ?? []
    }

    private func remember(_ s: NavStop) {
        recents.removeAll { RoutePlan.metres($0.coord, s.coord) < 80 || $0.name == s.name }
        recents.insert(s, at: 0)
        recents = Array(recents.prefix(5))
        UserDefaults.standard.set(try? JSONEncoder().encode(recents), forKey: "nav.recents")
    }

    func forgetRecent(_ s: NavStop) {
        recents.removeAll { $0.id == s.id }
        UserDefaults.standard.set(try? JSONEncoder().encode(recents), forKey: "nav.recents")
    }

    // MARK: Voice

    private func speak(_ text: String) {
        guard voiceEnabled, !text.isEmpty else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers, .mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: Bundle.main.preferredLocalizations.first == "pl" ? "pl-PL" : "en-US")
        u.rate = 0.5
        synth.speak(u)
    }
}

extension NavManager: AVSpeechSynthesizerDelegate {
    /// Gives the music its volume back; without this it stayed quiet after the first prompt.
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        guard !s.isSpeaking else { return }
        let audio = AVAudioSession.sharedInstance()
        try? audio.setActive(false, options: .notifyOthersOnDeactivation)
        // Back to the quiet session the now-playing readout relies on (NowPlayingManager.start).
        try? audio.setCategory(.ambient, options: .mixWithOthers)
        try? audio.setActive(true)
    }
}

extension RouteOptions {
    static var saved: RouteOptions {
        RouteOptions(avoidHighways: UserDefaults.standard.bool(forKey: "nav.avoidHighways"),
                     avoidTolls: UserDefaults.standard.bool(forKey: "nav.avoidTolls"))
    }
}

// MARK: — MKPolyline → współrzędne

extension MKPolyline {
    func coordinatesArray() -> [CLLocationCoordinate2D] {
        var coords = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&coords, range: NSRange(location: 0, length: pointCount))
        return coords
    }
}
