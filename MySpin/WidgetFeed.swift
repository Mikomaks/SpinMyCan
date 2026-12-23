// WidgetFeed.swift
// Prepares what the home-screen widget and the "last ride" card show: numbers and a map picture
// of the last ride, light and dark. Written only when something changed.

import Combine
import MapKit
import SwiftUI
import UIKit
import WidgetKit

@MainActor
final class WidgetFeed: ObservableObject {
    static let shared = WidgetFeed()

    static let mapSize = CGSize(width: 364, height: 118)

    /// Map of the last ride; nil until it is drawn.
    @Published private(set) var light: UIImage?
    @Published private(set) var dark: UIImage?
    private var drawnFor: String?
    private var last: WidgetData?

    func refresh(library: [SessionMeta], digests: RideDigestStore, odometer: Odometer = Odometer()) {
        let data = Self.data(library: library, digests: digests, odometer: odometer)
        let lines = data.ride.flatMap { digests.digests[$0.id]?.lines } ?? []
        if last == nil { last = WidgetData.load() }
        if data != last {
            last = data
            data.save()
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetData.kind)
        }
        guard let ride = data.ride, !lines.isEmpty else {
            if data.ride == nil { light = nil; dark = nil; drawnFor = nil }
            return
        }
        let key = "\(ride.id) \(lines.reduce(0) { $0 + $1.count })"
        guard drawnFor != key else { return }
        drawnFor = key
        Task {
            // No network: just the line, and the map is tried again next time.
            let l = await Self.map(lines, dark: false), d = await Self.map(lines, dark: true)
            guard drawnFor == key else { return }
            if !l.onMap || !d.onMap { drawnFor = nil }
            light = l.image; dark = d.image
            for (img, isDark) in [(l.image, false), (d.image, true)] {
                if let u = WidgetData.mapURL(dark: isDark) { try? img.jpegData(compressionQuality: 0.85)?.write(to: u, options: .atomic) }
            }
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetData.kind)
        }
    }

    static func data(library: [SessionMeta], digests: RideDigestStore, odometer: Odometer, now: Date = Date()) -> WidgetData {
        let year = Calendar.current.component(.year, from: now)
        let season = library.filter { Calendar.current.component(.year, from: $0.startTime) == year }
        return WidgetData(odometerKm: odometer.km, seasonKm: Int(season.reduce(0) { $0 + $1.totalDistKm }), seasonRides: season.count,
                          ride: library.max { $0.startTime < $1.startTime }.map { m in
                              let moving = digests.digests[m.id].map(\.movingSec) ?? 0
                              return .init(id: m.id, title: digests.title(m), date: m.startTime, km: m.totalDistKm,
                                           minutes: (moving > 0 ? moving : m.durationSec) / 60, maxLean: Int(max(m.maxLeanLeft, m.maxLeanRight)))
                          })
    }

    private static func map(_ lines: [[CLLocationCoordinate2D]], dark: Bool) async -> (image: UIImage, onMap: Bool) {
        let o = MKMapSnapshotter.Options()
        o.size = mapSize
        o.traitCollection = UITraitCollection { $0.userInterfaceStyle = dark ? .dark : .light; $0.displayScale = 2 }
        let c = MKStandardMapConfiguration(emphasisStyle: .muted)
        c.pointOfInterestFilter = .excludingAll
        o.preferredConfiguration = c
        let box = lines.joined().reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1), size: .init(width: 1, height: 1))) }
        o.mapRect = box.insetBy(dx: -max(box.width * 0.15, 1500), dy: -max(box.height * 0.15, 1500))
        let snap = try? await MKMapSnapshotter(options: o).start()

        let f = UIGraphicsImageRendererFormat()
        f.scale = 2; f.opaque = true
        let img = UIGraphicsImageRenderer(size: mapSize, format: f).image { ctx in
            let all = CGRect(origin: .zero, size: mapSize)
            if let snap { snap.image.draw(in: all) } else {
                (dark ? UIColor(white: 0.1, alpha: 1) : UIColor(white: 0.93, alpha: 1)).setFill(); ctx.fill(all)
            }
            let paths: [CGPath] = snap.map { s in
                lines.map { l in let p = CGMutablePath(); p.addLines(between: l.map { s.point(for: $0) }); return p }
            } ?? RouteThumb.paths(lines, in: all.insetBy(dx: 40, dy: 14)).map(\.cgPath)
            ctx.cgContext.setLineCap(.round); ctx.cgContext.setLineJoin(.round)
            for (w, col) in [(6.0, UIColor(white: dark ? 0 : 1, alpha: 0.7)), (3.2, UIColor(AppStyle.accent))] {
                ctx.cgContext.setLineWidth(w); ctx.cgContext.setStrokeColor(col.cgColor)
                for p in paths { ctx.cgContext.addPath(p); ctx.cgContext.strokePath() }
            }
        }
        return (img, snap != nil)
    }
}

/// The motorcycle's mileage as last heard from the CAN board (frame 0x231).
struct Odometer {
    var defaults = UserDefaults.standard

    var km: Int? { let k = defaults.integer(forKey: "odoKm"); return k > 0 ? k : nil }

    /// Called every second while riding: writes only when the number changed.
    func note(_ new: Int) {
        if new > 0, new != km { defaults.set(new, forKey: "odoKm") }
    }
}
