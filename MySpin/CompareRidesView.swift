// CompareRidesView.swift
// Two rides side by side: both tracks on one map, speeds one under the other by distance,
// and — where they went along the same road — who was ahead and by how much.

import SwiftUI
import Charts
import MapKit

struct RidePair: Identifiable {
    let id = UUID()
    let a: SessionSummary, b: SessionSummary
    let nameA: String, nameB: String
}

/// A ride by distance instead of time.
struct RideProfile {
    struct Sample { var km: Double; var speed: Double; var lean: Double; var time: TimeInterval; var coord: CLLocationCoordinate2D }
    var samples: [Sample] = []

    var km: Double { samples.last?.km ?? 0 }

    /// Moving points only, thinned to about `target` samples; standing still does not count as time.
    init(_ s: SessionSummary, target: Int = 400) {
        var km = 0.0, t = 0.0, last: SessionPoint?, all: [Sample] = []
        for p in s.points where p.latitude != 0 || p.longitude != 0 {
            if let l = last {
                let dt = p.timestamp.timeIntervalSince(l.timestamp)
                km += RoutePlan.metres(.init(latitude: l.latitude, longitude: l.longitude), .init(latitude: p.latitude, longitude: p.longitude)) / 1000
                if p.isMoving, dt > 0, dt <= 60 { t += dt }
            }
            last = p
            all.append(Sample(km: km, speed: p.speedKmh, lean: p.leanDeg, time: t, coord: .init(latitude: p.latitude, longitude: p.longitude)))
        }
        let step = max(1, all.count / max(1, target))
        samples = stride(from: 0, to: all.count, by: step).map { all[$0] }
        if let l = all.last, all.count > 1, (all.count - 1) % step != 0 { samples.append(l) }
    }

    func at(_ km: Double) -> Sample? {
        guard !samples.isEmpty else { return nil }
        var lo = 0, hi = samples.count - 1
        while lo < hi { let m = (lo + hi) / 2; if samples[m].km < km { lo = m + 1 } else { hi = m } }
        return samples[lo]
    }

    /// Longest common stretch: seconds each ride needed for it. nil when the roads differ.
    static func common(_ a: RideProfile, _ b: RideProfile, withinM: Double = 45) -> (km: Double, timeA: TimeInterval, timeB: TimeInterval)? {
        guard a.samples.count > 2, b.samples.count > 2 else { return nil }
        var best: (km: Double, timeA: TimeInterval, timeB: TimeInterval)?
        var start: (Int, Int)?, j = 0
        func same(_ i: Int, _ k: Int) -> Bool {              // riding the same way, not towards each other
            func dir(_ p: RideProfile, _ n: Int) -> Double {
                let m = min(p.samples.count - 1, max(1, n)), a = p.samples[m - 1].coord, b = p.samples[m].coord
                return RoutePlan.bearing(a, b)
            }
            return cos((dir(a, i) - dir(b, k)) * .pi / 180) > 0.3
        }
        func close(_ i: Int) -> Int? {
            // To begin with, the first place on the other ride that fits (a ride out and back passes
            // everywhere twice); after that only forward, never jumping back.
            let lo = start == nil ? 0 : j, hi = start == nil ? b.samples.count : min(b.samples.count, j + 40)
            var found: Int?, d = withinM
            for k in lo..<hi {
                let m = RoutePlan.metres(a.samples[i].coord, b.samples[k].coord)
                if m < d, same(i, k) { d = m; found = k } else if start == nil, found != nil { break }
            }
            return found
        }
        func finish(_ i: Int) {
            guard let s = start else { return }
            let km = a.samples[i].km - a.samples[s.0].km
            let ta = a.samples[i].time - a.samples[s.0].time, tb = b.samples[j].time - b.samples[s.1].time
            if km > 1, tb > 0, km > best?.km ?? 0 { best = (km, ta, tb) }
            start = nil
        }
        var misses = 0
        for i in a.samples.indices {
            if let k = close(i) {
                if start == nil { start = (i, k) }
                j = k; misses = 0
            } else if start != nil {
                misses += 1
                if misses > 3 { finish(i - misses); misses = 0 }
            }
        }
        finish(a.samples.count - 1 - misses)
        return best
    }
}

struct CompareRidesView: View {
    let pair: RidePair
    @Environment(\.dismiss) private var dismiss
    @State private var a: RideProfile?
    @State private var b: RideProfile?
    @State private var common: (km: Double, timeA: TimeInterval, timeB: TimeInterval)?
    @State private var cursor: Double?

    private let ca = Color.blue, cb = Color.orange

    var body: some View {
        NavigationStack {
            ScrollView {
                if let a, let b {
                    VStack(spacing: 14) {
                        map(a, b).frame(height: 260).clipShape(RoundedRectangle(cornerRadius: 14))
                        HStack(alignment: .top, spacing: 10) { legend(pair.nameA, pair.a, ca); legend(pair.nameB, pair.b, cb) }
                        if let c = common { commonCard(c) }
                        table
                        chart(String(localized: "Prędkość"), a, ca, \.speed, unit: "km/h", top: max(a.samples.map(\.speed).max() ?? 0, b.samples.map(\.speed).max() ?? 0))
                        chart(nil, b, cb, \.speed, unit: "km/h", top: max(a.samples.map(\.speed).max() ?? 0, b.samples.map(\.speed).max() ?? 0))
                    }
                    .padding(16)
                } else { ProgressView().padding(80) }
            }
            .background(AppStyle.pageBackground)
            .navigationTitle("Porównanie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { dismiss() } } }
        }
        .task {
            let p = pair
            let r = await Task.detached { () -> (RideProfile, RideProfile, (km: Double, timeA: TimeInterval, timeB: TimeInterval)?) in
                let x = RideProfile(p.a), y = RideProfile(p.b)
                // Every point for the matching: thinned samples are farther apart than the road is wide.
                return (x, y, RideProfile.common(RideProfile(p.a, target: .max), RideProfile(p.b, target: .max)))
            }.value
            (a, b, common) = r
        }
    }

    private func map(_ a: RideProfile, _ b: RideProfile) -> some View {
        Map {
            MapPolyline(coordinates: a.samples.map(\.coord)).stroke(ca, lineWidth: 6)
            MapPolyline(coordinates: b.samples.map(\.coord)).stroke(cb, lineWidth: 3)
            if let k = cursor {
                if let s = a.at(k) { Annotation("", coordinate: s.coord) { dot(ca) } }
                if let s = b.at(k) { Annotation("", coordinate: s.coord) { dot(cb) } }
            }
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
    }

    private func dot(_ c: Color) -> some View {
        Circle().fill(c).frame(width: 16, height: 16).overlay(Circle().stroke(.white, lineWidth: 3))
    }

    private func legend(_ name: String, _ s: SessionSummary, _ c: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(c).frame(width: 10, height: 10).padding(.top, 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name).font(.subheadline.bold()).lineLimit(2)
                Text(s.startTime.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func commonCard(_ c: (km: Double, timeA: TimeInterval, timeB: TimeInterval)) -> some View {
        let faster = c.timeA < c.timeB
        return HStack(spacing: 12) {
            Image(systemName: "road.lanes").font(.title2).foregroundColor(faster ? ca : cb)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: String(localized: "Wspólny odcinek: %.1f km"), c.km)).font(.headline)
                Text("\((faster ? pair.a : pair.b).startTime.formatted(.dateTime.day().month(.wide))): szybciej o \(Self.clock(abs(c.timeA - c.timeB)))")
                    .font(.subheadline).foregroundColor(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(verbatim: Self.clock(c.timeA)).foregroundColor(ca)
                Text(verbatim: Self.clock(c.timeB)).foregroundColor(cb)
            }
            .font(.headline.monospacedDigit())
        }
        .card()
    }

    static func clock(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    private var table: some View {
        VStack(spacing: 8) {
            line(String(localized: "Dystans"), pair.a.totalDistKm, pair.b.totalDistKm) { String(format: "%.1f km", $0) }
            line(String(localized: "Czas w ruchu"), Double(pair.a.movingSec), Double(pair.b.movingSec)) { Self.clock($0) }
            line(String(localized: "Średnia"), pair.a.avgSpeedKmh, pair.b.avgSpeedKmh) { String(format: "%.0f km/h", $0) }
            line(String(localized: "Maks."), pair.a.maxSpeedKmh, pair.b.maxSpeedKmh) { String(format: "%.0f km/h", $0) }
            line(String(localized: "Przechył L"), pair.a.maxLeanLeft, pair.b.maxLeanLeft) { String(format: "%.0f°", $0) }
            line(String(localized: "Przechył P"), pair.a.maxLeanRight, pair.b.maxLeanRight) { String(format: "%.0f°", $0) }
        }
        .card()
    }

    private func line(_ name: String, _ x: Double, _ y: Double, _ f: (Double) -> String) -> some View {
        HStack {
            Text(verbatim: f(x)).font(.subheadline.monospacedDigit().weight(x > y ? .bold : .regular)).foregroundColor(ca).frame(maxWidth: .infinity, alignment: .leading)
            Text(name).font(.caption).foregroundColor(.secondary)
            Text(verbatim: f(y)).font(.subheadline.monospacedDigit().weight(y > x ? .bold : .regular)).foregroundColor(cb).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func chart(_ title: String?, _ p: RideProfile, _ color: Color, _ key: KeyPath<RideProfile.Sample, Double>, unit: String, top: Double) -> some View {
        let end = max(a?.km ?? 0, b?.km ?? 0, 0.1)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                if let title { Text(title).font(.subheadline.bold()) }
                Spacer()
                if let k = cursor, k <= p.km, let s = p.at(k) {
                    Text(verbatim: String(format: "%.1f km · %.0f %@", s.km, s[keyPath: key], unit)).font(.caption.monospacedDigit()).foregroundColor(color)
                }
            }
            Chart {
                ForEach(p.samples.indices, id: \.self) { i in
                    AreaMark(x: .value("km", p.samples[i].km), y: .value("v", p.samples[i][keyPath: key])).foregroundStyle(color.opacity(0.18))
                    LineMark(x: .value("km", p.samples[i].km), y: .value("v", p.samples[i][keyPath: key])).foregroundStyle(color).lineStyle(.init(lineWidth: 1.5))
                }
                if let k = cursor { RuleMark(x: .value("km", k)).foregroundStyle(.secondary) }
            }
            // The same scales in both charts, or they could not be compared.
            .chartXScale(domain: 0...end)
            .chartYScale(domain: 0...max(top * 1.05, 10))
            .chartXSelection(value: $cursor)
            .frame(height: 120)
        }
        .card(padding: 12)
    }
}
