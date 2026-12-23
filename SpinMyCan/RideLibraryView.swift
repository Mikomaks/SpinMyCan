// RideLibraryView.swift
// The ride library: list with search and sorting, season statistics, map of all roads ridden.

import SwiftUI
import MapKit
import CoreLocation

struct RideLibraryView: View {
    @ObservedObject var storage: SessionStorage
    @ObservedObject var digests: RideDigestStore = .shared
    /// Opens the player with the chosen ride.
    let onPlay: (SessionSummary) -> Void
    var startTab = Tab.rides

    enum Tab: String, CaseIterable {
        case rides, stats, map
        var title: String {
            switch self {
            case .rides: return String(localized: "Trasy")
            case .stats: return String(localized: "Statystyki")
            case .map:   return String(localized: "Mapa")
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var tab = Tab.rides
    @State private var filter = RideDigestStore.Filter()
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var busyID: UUID?            // being read, maybe from iCloud
    @State private var working = false
    @State private var status: String?
    @State private var comparison: RidePair?
    @State private var renaming: SessionMeta?
    @State private var newName = ""
    @State private var deleting: SessionMeta?

    private var rides: [SessionMeta] { digests.apply(filter, to: storage.library) }

    var body: some View {
        NavigationStack {
            Group {
                if storage.library.isEmpty { empty } else {
                    switch tab {
                    case .rides: list
                    case .stats: SeasonStatsView(library: storage.library, digests: digests, open: open)
                    case .map:   HeatMapView(library: storage.library, digests: digests)
                    }
                }
            }
            .background(AppStyle.pageBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) { bottomBar }
        }
        .onAppear { tab = startTab; digests.refresh(storage.library) }
        .sheet(item: $comparison) { CompareRidesView(pair: $0) }
        .alert("Nazwa trasy", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nazwa", text: $newName)
            Button("Zapisz") { if let m = renaming { digests.rename(m.id, to: newName) }; renaming = nil }
            Button("Anuluj", role: .cancel) { renaming = nil }
        } message: { Text("Pusta nazwa przywraca automatyczną.") }
        .confirmationDialog("Usunąć tę trasę na zawsze?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Usuń trasę", role: .destructive) { if let m = deleting { storage.delete(id: m.id) }; deleting = nil }
            Button("Anuluj", role: .cancel) { deleting = nil }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if selecting { Button("Anuluj") { selecting = false; selected = [] } } else { BackButton { dismiss() } }
        }
        ToolbarItem(placement: .principal) {
            if selecting { Text("Wybierz trasy").font(.headline) } else {
                Picker("Widok", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented).frame(width: 240)
            }
        }
        if tab == .rides, !selecting, !storage.library.isEmpty {
            ToolbarItem(placement: .topBarTrailing) { filterMenu }
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Sortuj", selection: $filter.sort) {
                Text("Najnowsze").tag(RideDigestStore.Filter.Sort.date)
                Text("Najdłuższe").tag(RideDigestStore.Filter.Sort.distance)
                Text("Najwięcej czasu").tag(RideDigestStore.Filter.Sort.duration)
                Text("Najszybsze").tag(RideDigestStore.Filter.Sort.speed)
                Text("Największy przechył").tag(RideDigestStore.Filter.Sort.lean)
            }
            Picker("Rok", selection: $filter.year) {
                Text("Wszystkie lata").tag(Int?.none)
                ForEach(SeasonStats.years(storage.library), id: \.self) { Text(verbatim: "\($0)").tag(Int?.some($0)) }
            }
            Picker("Długość", selection: $filter.minKm) {
                Text("Każda długość").tag(0.0)
                Text("Od 50 km").tag(50.0)
                Text("Od 100 km").tag(100.0)
                Text("Od 200 km").tag(200.0)
            }
            Toggle("Tylko z danymi silnika", isOn: $filter.withEngine)
            Divider()
            Button("Wybierz kilka…", systemImage: "checkmark.circle") { selecting = true }
        } label: {
            Image(systemName: filter.isActive || filter.sort != .date ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
    }

    // MARK: List

    /// Months while sorted by date; one plain list for the other orders.
    private var groups: [(title: String, rides: [SessionMeta])] {
        let r = rides
        guard filter.sort == .date else { return r.isEmpty ? [] : [("", r)] }
        var out: [(String, [SessionMeta])] = []
        for m in r {
            let t = m.startTime.formatted(.dateTime.month(.wide).year())
            if out.last?.0 == t { out[out.count - 1].1.append(m) } else { out.append((t, [m])) }
        }
        return out
    }

    private var list: some View {
        List {
            ForEach(groups, id: \.title) { g in
                Section {
                    ForEach(g.rides) { rideRow($0) }
                } header: {
                    if !g.title.isEmpty {
                        HStack {
                            Text(g.title.capitalized)
                            Spacer()
                            Text(String(format: "%.0f km", g.rides.reduce(0) { $0 + $1.totalDistKm }))
                        }
                    }
                }
            }
            if rides.isEmpty {
                ContentUnavailableView("Nic nie pasuje", systemImage: "magnifyingglass", description: Text("Zmień szukany tekst albo filtry."))
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $filter.text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Miejsce, data, piosenka…")
    }

    private func rideRow(_ m: SessionMeta) -> some View {
        Button {
            if selecting { selected.formSymmetricDifference([m.id]) } else { open(m) }
        } label: {
            HStack(spacing: 12) {
                if selecting {
                    Image(systemName: selected.contains(m.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundColor(selected.contains(m.id) ? .purple : .secondary)
                }
                RouteThumb(lines: digests.digests[m.id]?.lines ?? []).frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text(digests.title(m)).font(.subheadline.bold()).lineLimit(1)
                    Text("\(m.startTime.formatted(.dateTime.day().month().hour().minute())) · \(RecoveryPreviewView.durationText(TimeInterval(m.durationSec)))")
                        .font(.caption).foregroundColor(.secondary)
                    HStack(spacing: 10) {
                        Text(String(format: "%.1f km", m.totalDistKm)).foregroundColor(.green)
                        Text(verbatim: "\(Int(m.maxSpeedKmh)) km/h").foregroundColor(.cyan)
                        Text(verbatim: String(format: "%.0f° / %.0f°", m.maxLeanLeft, m.maxLeanRight)).foregroundColor(.orange)
                    }
                    .font(.caption.weight(.semibold).monospacedDigit())
                }
                Spacer(minLength: 0)
                if busyID == m.id { ProgressView() }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !selecting {
                Button { deleting = m } label: { Label("Usuń", systemImage: "trash") }.tint(.red)
                Button { with(m) { SessionShareHelper.shareScreenshot($0) } } label: { Label("Udostępnij", systemImage: "square.and.arrow.up") }.tint(.purple)
            }
        }
        .contextMenu {
            Button("Zmień nazwę", systemImage: "pencil") { newName = digests.names[m.id] ?? ""; renaming = m }
            Button("Jedź tą trasą", systemImage: "location.north.line") { with(m) { rideAgain($0, title: digests.title(m)) } }
            Button("Udostępnij plakat", systemImage: "square.and.arrow.up") { with(m) { SessionShareHelper.shareScreenshot($0) } }
            Button("Eksport GPX", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { with(m) { SessionShareHelper.exportGPX($0) } }
            Button("Eksport CSV", systemImage: "doc.text") { with(m) { SessionShareHelper.exportCSV($0) } }
            if m.isMerged {
                Button("Rozdziel", systemImage: "rectangle.split.2x1") { with(m) { storage.split($0); digests.refresh(storage.library) } }
            }
            Button("Usuń", systemImage: "trash", role: .destructive) { deleting = m }
        }
    }

    // MARK: Actions

    /// Reads the full ride off the main thread (an old one may have to be fetched from iCloud).
    private func with(_ m: SessionMeta, _ body: @escaping (SessionSummary) -> Void) {
        guard busyID == nil else { return }
        busyID = m.id
        DispatchQueue.global(qos: .userInitiated).async {
            let s = storage.load(id: m.id)
            DispatchQueue.main.async {
                busyID = nil
                if let s { body(s) } else { show(String(localized: "Nie udało się wczytać trasy. Jeśli jest w iCloud, sprawdź internet.")) }
            }
        }
    }

    private func open(_ m: SessionMeta) { with(m) { onPlay($0); dismiss() } }

    private func rideAgain(_ s: SessionSummary, title: String) {
        dismiss()
        RideAgain.request(s, name: title)
    }

    private func show(_ text: String) {
        status = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if status == text { status = nil } }
    }

    private func loadSelected(_ done: @escaping ([SessionSummary]) -> Void) {
        working = true
        let ids = selected
        DispatchQueue.global(qos: .userInitiated).async {
            let s = ids.compactMap { storage.load(id: $0) }.sorted { $0.startTime < $1.startTime }
            DispatchQueue.main.async {
                working = false
                if s.count == ids.count { done(s) } else { show(String(localized: "Nie udało się wczytać trasy. Jeśli jest w iCloud, sprawdź internet.")) }
            }
        }
    }

    @ViewBuilder private var bottomBar: some View {
        if selecting {
            HStack {
                Text(selected.isEmpty ? String(localized: "Zaznacz trasy") : String(localized: "Wybrano: \(selected.count)"))
                    .font(.subheadline).foregroundColor(.secondary)
                Spacer()
                if working { ProgressView() }
                Button("Porównaj") {
                    loadSelected { s in
                        comparison = RidePair(a: s[0], b: s[1], nameA: digests.title(SessionMeta(from: s[0])), nameB: digests.title(SessionMeta(from: s[1])))
                    }
                }
                .buttonStyle(.bordered).disabled(selected.count != 2 || working)
                Button {
                    loadSelected { s in
                        let m = storage.concatenate(s)
                        show(m.map { String(localized: "✅ Połączono \(s.count) tras → \(String(format: "%.1f km", $0.totalDistKm))") } ?? String(localized: "❌ Błąd łączenia"))
                        selecting = false; selected = []
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { digests.refresh(storage.library) }
                    }
                } label: { Text(String(localized: "session.merge", defaultValue: "Połącz", comment: "Łączenie kilku tras w jedną")) }
                .buttonStyle(.borderedProminent).tint(.purple).disabled(selected.count < 2 || working)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.ultraThinMaterial)
        } else if let status {
            Text(status).font(.caption).padding(10).frame(maxWidth: .infinity).background(.ultraThinMaterial)
        } else if let n = digests.pending {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Czytam trasy — zostało \(n)") }
                .font(.caption).foregroundColor(.secondary).padding(8).frame(maxWidth: .infinity).background(.ultraThinMaterial)
        }
    }

    private var empty: some View {
        ContentUnavailableView("Brak nagranych tras", systemImage: "road.lanes",
                               description: Text("Trasa nagrywa się sama po połączeniu z motocyklem albo przyciskiem „Nagraj trasę”."))
    }
}

/// A miniature of the route: just its shape.
struct RouteThumb: View {
    let lines: [[CLLocationCoordinate2D]]
    var color = Color.red

    var body: some View {
        Canvas { ctx, size in
            for path in Self.paths(lines, in: CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8)) {
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// The lines scaled to fit the rectangle, north up, proportions kept.
    static func paths(_ lines: [[CLLocationCoordinate2D]], in r: CGRect) -> [Path] {
        let all = lines.joined()
        guard let la0 = all.map(\.latitude).min(), let la1 = all.map(\.latitude).max(),
              let lo0 = all.map(\.longitude).min(), let lo1 = all.map(\.longitude).max() else { return [] }
        let k = cos((la0 + la1) / 2 * .pi / 180)
        let w = max(1e-5, (lo1 - lo0) * k), h = max(1e-5, la1 - la0)
        let s = min(r.width / w, r.height / h)
        return lines.map { l in
            Path { p in
                p.addLines(l.map { CGPoint(x: r.midX + (($0.longitude - (lo0 + lo1) / 2) * k) * s,
                                           y: r.midY - ($0.latitude - (la0 + la1) / 2) * s) })
            }
        }
    }
}

/// "Ride this again" from the library or the player: the main screen opens the planner with the ride's line.
enum RideAgain {
    static let name = Notification.Name("rideAgain")
    static func request(_ s: SessionSummary, name title: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {          // after the sheets have closed
            NotificationCenter.default.post(name: name, object: nil, userInfo: ["ride": s, "title": title])
        }
    }
}
