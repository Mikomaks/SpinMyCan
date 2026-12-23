// SeasonStatsView.swift
// Season statistics and the map of all the roads ridden.

import SwiftUI
import Charts
import MapKit

struct SeasonStatsView: View {
    let library: [SessionMeta]
    @ObservedObject var digests: RideDigestStore
    let open: (SessionMeta) -> Void

    @State private var year: Int? = Calendar.current.component(.year, from: Date())
    @State private var showPoster = false

    private var years: [Int] { SeasonStats.years(library) }

    var body: some View {
        let s = SeasonStats.compute(library, digests: digests.digests, year: year)
        ScrollView {
            VStack(spacing: 14) {
                yearPicker
                hero(s)
                if s.km > 0 { months(s) }
                records(s)
                if s.gearShare.contains(where: { $0 > 0 }) { gears(s) }
                if !s.songs.isEmpty { songs(s) }
                if s.rides > 0 {
                    Button { showPoster = true } label: {
                        Label("Plakat sezonu", systemImage: "sparkles").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent).tint(.purple)
                }
            }
            .padding(16)
        }
        .onAppear { if let y = year, !years.contains(y) { year = years.first } }
        .fullScreenCover(isPresented: $showPoster) { YearPosterView(stats: s, lines: lines) }
    }

    private var lines: [[[CLLocationCoordinate2D]]] {
        library.filter { year == nil || Calendar.current.component(.year, from: $0.startTime) == year }
            .compactMap { digests.digests[$0.id]?.lines }.filter { !$0.isEmpty }
    }

    private var yearPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(years.map { Int?.some($0) } + [nil], id: \.self) { y in
                    Button { year = y } label: {
                        Text(y.map { String($0) } ?? String(localized: "Wszystko")).font(.subheadline.bold())
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .background(year == y ? AppStyle.accent : AppStyle.inset, in: Capsule())
                            .foregroundColor(year == y ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func hero(_ s: SeasonStats) -> some View {
        VStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(verbatim: Int(s.km.rounded()).formatted()).font(.system(size: 56, weight: .black, design: .rounded)).minimumScaleFactor(0.5)
                Text("kilometrów").font(.subheadline).foregroundColor(.secondary)
            }
            HStack {
                tile("\(s.rides)", String(localized: "tras"))
                tile("\(s.days)", String(localized: "dni w siodle"))
                tile("\(s.movingSec / 3600) h", String(localized: "w ruchu"))
                tile(s.rides > 0 ? "\(Int(s.km / Double(s.rides)))" : "—", String(localized: "km / trasę"))
            }
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    private func tile(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: v).font(.system(.title3, design: .rounded).bold()).lineLimit(1).minimumScaleFactor(0.6)
            Text(l).font(.caption2).foregroundColor(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private func months(_ s: SeasonStats) -> some View {
        let names = Calendar.current.veryShortStandaloneMonthSymbols
        return VStack(alignment: .leading, spacing: 10) {
            CardHeader(String(localized: "Kilometry w miesiącach"), icon: "chart.bar.fill")
            Chart(0..<12, id: \.self) { i in
                BarMark(x: .value("m", i), y: .value("km", s.kmPerMonth[i]), width: .fixed(16))
                    .foregroundStyle(i == s.bestMonth ? AppStyle.accent : AppStyle.accent.opacity(0.4))
                    .cornerRadius(4)
                    .annotation(position: .top, spacing: 2) {
                        if i == s.bestMonth { Text(verbatim: "\(Int(s.kmPerMonth[i]))").font(.caption2.bold()) }
                    }
            }
            .chartXAxis {
                AxisMarks(values: Array(0..<12)) { v in
                    AxisValueLabel { Text(verbatim: names[v.as(Int.self) ?? 0]).font(.caption2) }
                }
            }
            .chartXScale(domain: -0.6...11.6)
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
            .frame(height: 150)
        }
        .card()
    }

    private func records(_ s: SeasonStats) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            CardHeader(String(localized: "Rekordy"), icon: "trophy.fill", tint: .orange)
            record(s.longest, "arrow.left.and.right", String(localized: "Najdłuższa trasa")) { String(format: "%.0f km", $0.totalDistKm) }
            record(s.deepest, "angle", String(localized: "Największy przechył")) { String(format: "%.0f°", max($0.maxLeanLeft, $0.maxLeanRight)) }
            record(s.fastest, "speedometer", String(localized: "Najszybciej")) { "\(Int($0.maxSpeedKmh)) km/h" }
        }
        .card()
    }

    @ViewBuilder private func record(_ m: SessionMeta?, _ icon: String, _ name: String, _ value: (SessionMeta) -> String) -> some View {
        if let m {
            Button { open(m) } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon).foregroundColor(.orange).frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(.subheadline)
                        Text("\(digests.title(m)) · \(m.startTime.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(verbatim: value(m)).font(.system(.headline, design: .rounded))
                    Image(systemName: "chevron.right").font(.caption2).foregroundColor(.secondary)
                }
                .padding(.vertical, 6).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func gears(_ s: SeasonStats) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(String(localized: "Czas na biegach"), icon: "gearshape.2.fill")
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(1...6, id: \.self) { g in
                    VStack(spacing: 4) {
                        Text(verbatim: "\(Int((s.gearShare[g] * 100).rounded()))%").font(.caption2).foregroundColor(.secondary)
                        RoundedRectangle(cornerRadius: 5)
                            .fill(g == s.favouriteGear ? AppStyle.accent : AppStyle.accent.opacity(0.4))
                            .frame(height: max(3, 90 * s.gearShare[g] / max(0.01, s.gearShare.max() ?? 1)))
                        Text(verbatim: "\(g)").font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 140, alignment: .bottom)
        }
        .card()
    }

    private func songs(_ s: SeasonStats) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeader(String(localized: "Ścieżka dźwiękowa sezonu"), icon: "music.note", tint: .green)
            ForEach(Array(s.songs.prefix(5).enumerated()), id: \.offset) { i, t in
                HStack(spacing: 10) {
                    Text(verbatim: "\(i + 1)").font(.headline).foregroundColor(.green).frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: t.title).font(.subheadline.bold()).lineLimit(1)
                        Text(verbatim: t.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(verbatim: "\(max(1, Int(t.sec / 60))) min").font(.caption.monospacedDigit()).foregroundColor(.secondary)
                }
            }
        }
        .card()
    }
}

// MARK: — Map of all roads

struct HeatMapView: View {
    let library: [SessionMeta]
    @ObservedObject var digests: RideDigestStore
    @State private var runs: [RoadHeat.Run]?

    var body: some View {
        ZStack(alignment: .bottom) {
            HeatMapRepresentable(runs: runs ?? []).ignoresSafeArea(edges: .bottom)
            if runs == nil { ProgressView().controlSize(.large).frame(maxHeight: .infinity) }
            HStack(spacing: 10) {
                Text("raz").font(.caption)
                HStack(spacing: 3) {
                    ForEach(0..<RoadHeat.levels, id: \.self) { Capsule().fill(Color(HeatPalette.color($0))).frame(width: 26, height: 6) }
                }
                Text("10 i więcej").font(.caption)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.bottom, 24)
        }
        .task(id: digests.digests.count) {
            let lines = library.compactMap { digests.digests[$0.id]?.lines }
            runs = await Task.detached(priority: .userInitiated) { RoadHeat.compute(lines) }.value
        }
    }
}

enum HeatPalette {
    /// Dark red for a road ridden once, up to near white for the daily one.
    static func color(_ level: Int) -> UIColor {
        [UIColor(red: 0.72, green: 0.10, blue: 0.14, alpha: 1), UIColor(red: 0.93, green: 0.27, blue: 0.10, alpha: 1),
         UIColor(red: 1.00, green: 0.53, blue: 0.10, alpha: 1), UIColor(red: 1.00, green: 0.78, blue: 0.25, alpha: 1),
         UIColor(red: 1.00, green: 0.96, blue: 0.78, alpha: 1)][min(4, max(0, level))]
    }
}

private struct HeatMapRepresentable: UIViewRepresentable {
    let runs: [RoadHeat.Run]

    final class Line: MKMultiPolyline { var level = 0 }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var shown = -1
        func mapView(_ m: MKMapView, rendererFor o: MKOverlay) -> MKOverlayRenderer {
            guard let l = o as? Line else { return MKOverlayRenderer(overlay: o) }
            let r = MKMultiPolylineRenderer(multiPolyline: l)
            r.strokeColor = HeatPalette.color(l.level)
            r.lineWidth = 2.5 + CGFloat(l.level) * 0.7
            r.lineCap = .round; r.lineJoin = .round
            return r
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView()
        m.delegate = context.coordinator
        m.overrideUserInterfaceStyle = .dark            // light lines need a dark map
        let c = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        c.pointOfInterestFilter = .excludingAll
        m.preferredConfiguration = c
        m.isPitchEnabled = false
        return m
    }

    func updateUIView(_ m: MKMapView, context: Context) {
        guard context.coordinator.shown != runs.count else { return }
        context.coordinator.shown = runs.count
        m.removeOverlays(m.overlays)
        for level in 0..<RoadHeat.levels {
            let lines = runs.filter { $0.level == level }.map { MKPolyline(coordinates: $0.line, count: $0.line.count) }
            guard !lines.isEmpty else { continue }
            let o = Line(lines); o.level = level
            m.addOverlay(o, level: .aboveRoads)
        }
        let all = m.overlays.reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
        if !all.isNull { m.setVisibleMapRect(all, edgePadding: UIEdgeInsets(top: 40, left: 30, bottom: 90, right: 30), animated: false) }
    }
}
