// RoutePlannerView.swift
// Preparing a route before setting off: stops in any order, a GPX track, roads to avoid —
// with the whole route on a map.

import SwiftUI
import MapKit
import Combine

@MainActor
final class RoutePlanner: ObservableObject, Identifiable {
    @Published var stops: [NavStop] = []
    @Published private(set) var plan: RoutePlan?
    @Published private(set) var busy = false
    @Published private(set) var note = ""
    @Published var avoidHighways = RouteOptions.saved.avoidHighways { didSet { save() } }
    @Published var avoidTolls = RouteOptions.saved.avoidTolls { didSet { save() } }
    // GPX track
    @Published private(set) var trackName: String?
    @Published var reversed = false { didSet { refresh() } }
    @Published var fromNearest = false { didSet { refresh() } }

    private var line: [CLLocationCoordinate2D] = []
    private(set) var track: RoutePlan?
    var origin: CLLocationCoordinate2D?
    private var work: Task<Void, Never>?

    var options: RouteOptions { RouteOptions(avoidHighways: avoidHighways, avoidTolls: avoidTolls) }
    var canStart: Bool { plan != nil && !busy }

    init(stops: [NavStop] = [], origin: CLLocationCoordinate2D?) {
        self.stops = stops
        self.origin = origin
        refresh()
    }

    init(gpx: GPXFile, fileName: String, origin: CLLocationCoordinate2D?) {
        self.origin = origin
        let name = gpx.name.isEmpty ? fileName : gpx.name
        if gpx.isTrack {
            trackName = name
            line = gpx.track
        } else {
            stops = gpx.stops.enumerated().map { i, s in
                NavStop(name: s.name.isEmpty ? String(localized: "Punkt \(i + 1)") : s.name, coord: .init(latitude: s.lat, longitude: s.lon))
            }
        }
        refresh()
    }

    /// A recorded ride to be ridden again.
    init(line: [CLLocationCoordinate2D], name: String, origin: CLLocationCoordinate2D?) {
        self.origin = origin; trackName = name; self.line = line
        refresh()
    }

    private func save() {
        UserDefaults.standard.set(avoidHighways, forKey: "nav.avoidHighways")
        UserDefaults.standard.set(avoidTolls, forKey: "nav.avoidTolls")
        refresh()
    }

    func add(_ s: NavStop) {
        // A new stop goes before the destination; the first one is the destination.
        stops.insert(s, at: max(0, stops.count - 1 + (stops.count == 0 ? 1 : 0)))
        refresh()
    }

    func addPoint(_ c: CLLocationCoordinate2D) {
        let s = NavStop(name: String(localized: "Punkt na mapie"), coord: c)
        add(s)
        // A nicer name when Apple knows one.
        Task {
            guard let r = MKReverseGeocodingRequest(location: CLLocation(latitude: c.latitude, longitude: c.longitude)),
                  let item = try? await r.mapItems.first, let name = item.address?.shortAddress ?? item.name,
                  let i = stops.firstIndex(where: { $0.id == s.id }) else { return }
            stops[i].name = name
        }
    }

    func refresh() {
        work?.cancel()
        note = ""
        guard trackName != nil || !stops.isEmpty else { plan = nil; busy = false; return }
        busy = true
        let stops = stops, options = options, origin = origin, line = reversed ? line.reversed() : line
        let trackName = trackName, nearest = fromNearest
        work = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(250))      // several quick changes = one request
                let plan: RoutePlan
                var track: RoutePlan?
                if let trackName {
                    let t = await Task.detached { RoutePlan.fromTrack(line, destination: trackName) }.value
                    track = t
                    let join = nearest ? origin.map { RouteGuide(t).closest(to: $0) } ?? 0 : 0
                    plan = origin == nil ? t : try await RouteMaker.track(t, join: join, from: origin!, name: trackName, options: options)
                } else {
                    guard let from = origin else { throw RouteMaker.Failure(errorDescription: String(localized: "Brak GPS — nie mogę policzyć trasy")) }
                    plan = try await RouteMaker.route(from: from, stops: stops, options: options)
                }
                guard let self, !Task.isCancelled else { return }
                self.plan = plan; self.track = track; self.busy = false
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.plan = nil; self.busy = false
                self.note = (error as? RouteMaker.Failure)?.errorDescription ?? String(localized: "Nie udało się policzyć trasy")
            }
        }
    }

    /// Hands the finished route over to navigation.
    func start(_ nav: NavManager) {
        guard let plan else { return }
        if let trackName, let track, let end = track.coords.last {
            nav.follow(plan, stops: [NavStop(name: trackName, coord: end)], options: options, track: track)
        } else {
            nav.follow(plan, stops: stops, options: options)
        }
    }
}

struct RoutePlannerView: View {
    @StateObject var planner: RoutePlanner
    let near: CLLocationCoordinate2D?
    let onStart: (RoutePlanner) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                map.frame(height: 270)
                summary
                List {
                    if planner.trackName != nil { trackSection } else { stopsSection }
                    Section {
                        Toggle("Omijaj autostrady i ekspresówki", isOn: $planner.avoidHighways)
                        Toggle("Omijaj drogi płatne", isOn: $planner.avoidTolls)
                    }
                    .tint(AppStyle.accent)
                }
                .listStyle(.insetGrouped)
                .environment(\.editMode, .constant(planner.trackName == nil && planner.stops.count > 1 ? .active : .inactive))
            }
            .navigationTitle(planner.trackName ?? String(localized: "Zaplanuj trasę"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    onStart(planner)
                    dismiss()
                } label: {
                    Label("Jedź", systemImage: "location.north.line.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent).tint(AppStyle.accent)
                .disabled(!planner.canStart)
                .padding()
                .background(.bar)
            }
        }
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera) {
                UserAnnotation()
                if let plan = planner.plan {
                    MapPolyline(coordinates: plan.coords).stroke(.blue, lineWidth: 5)
                }
                ForEach(Array(planner.stops.enumerated()), id: \.element.id) { i, s in
                    Annotation(s.name, coordinate: s.coord) { pin(i + 1, last: i == planner.stops.count - 1) }
                }
                if planner.trackName != nil, let end = planner.plan?.coords.last {
                    Annotation(String(localized: "Meta"), coordinate: end) { pin(nil, last: true) }
                }
            }
            .onTapGesture { p in
                guard planner.trackName == nil, let c = proxy.convert(p, from: .local) else { return }
                planner.addPoint(c)
            }
        }
        .onChange(of: planner.plan?.lengthM) { withAnimation { camera = .automatic } }
    }

    private func pin(_ n: Int?, last: Bool) -> some View {
        ZStack {
            Circle().fill(last ? Color.red : Color.blue).frame(width: 24, height: 24)
                .overlay(Circle().stroke(.white, lineWidth: 2))
            if last { Image(systemName: "flag.checkered").font(.system(size: 11, weight: .bold)).foregroundColor(.white) }
            else if let n { Text(verbatim: "\(n)").font(.system(size: 12, weight: .heavy)).foregroundColor(.white) }
        }
    }

    private var summary: some View {
        HStack(spacing: 8) {
            if planner.busy {
                ProgressView(); Text("Liczę trasę…")
            } else if let p = planner.plan {
                Text(String(format: "%.0f km", p.lengthM / 1000)).font(.title3.bold())
                Text(RecoveryPreviewView.durationText(p.travelTime)).font(.title3).foregroundColor(.secondary)
                Spacer()
                Text("na miejscu ok. \(Date().addingTimeInterval(p.travelTime).formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundColor(.secondary)
            } else {
                Text(planner.note.isEmpty ? String(localized: "Wyszukaj miejsce albo dotknij mapy, żeby dodać punkt.") : planner.note)
                    .foregroundColor(planner.note.isEmpty ? .secondary : .orange)
            }
            Spacer(minLength: 0)
        }
        .font(.subheadline)
        .padding(.horizontal).padding(.vertical, 10)
    }

    private var stopsSection: some View {
        Section {
            ForEach(Array(planner.stops.enumerated()), id: \.element.id) { i, s in
                HStack(spacing: 10) {
                    pin(i + 1, last: i == planner.stops.count - 1)
                    Text(s.name).lineLimit(1)
                }
            }
            .onDelete { planner.stops.remove(atOffsets: $0); planner.refresh() }
            .onMove { planner.stops.move(fromOffsets: $0, toOffset: $1); planner.refresh() }

            HStack {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField(planner.stops.isEmpty ? String(localized: "Dokąd jedziemy?") : String(localized: "Dodaj przystanek"), text: $query)
                    .submitLabel(.search)
                    .onSubmit(find)
                if searching { ProgressView() }
            }
            ForEach(results.prefix(6), id: \.self) { item in
                Button {
                    planner.add(NavStop(item))
                    query = ""; results = []
                } label: { PlaceRow(item: item) }
                .buttonStyle(.plain)
            }
        } footer: {
            Text("Dotknij mapy, żeby dodać punkt. Przeciągnij, żeby zmienić kolejność.")
        }
    }

    private var trackSection: some View {
        Section {
            Toggle("Zacznij od najbliższego miejsca", isOn: $planner.fromNearest)
            Toggle("Odwróć kierunek", isOn: $planner.reversed)
        } footer: {
            Text("Nawigacja prowadzi dokładnie po śladzie. Gdy z niego zjedziesz, pokaże drogę powrotną.")
        }
        .tint(AppStyle.accent)
    }

    private func find() {
        searching = true
        Task {
            results = await NavManager.find(query, near: near)
            searching = false
        }
    }
}

/// A search result: name and address.
struct PlaceRow: View {
    let item: MKMapItem
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "mappin.circle.fill").foregroundColor(.red)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name ?? "—").font(.system(size: 14, weight: .semibold)).foregroundColor(.primary).lineLimit(1)
                if let a = item.address?.shortAddress ?? item.address?.fullAddress {
                    Text(a).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                }
            }
            Spacer()
            Image(systemName: "plus.circle").foregroundColor(.secondary)
        }
        .contentShape(Rectangle())
    }
}

/// The same turn sign as on the dash, for SwiftUI.
struct ManeuverIcon: View {
    let maneuver: Maneuver
    private static let painter = FrameRenderer(width: 10, height: 10)
    var body: some View {
        GeometryReader { g in
            Image(uiImage: UIGraphicsImageRenderer(size: g.size).image { _ in
                Self.painter.drawManeuver(maneuver, in: CGRect(origin: .zero, size: g.size).insetBy(dx: g.size.width * 0.14, dy: g.size.height * 0.14), color: .white)
            })
        }
        .background(maneuver == .reroute ? Color.orange : .blue, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
