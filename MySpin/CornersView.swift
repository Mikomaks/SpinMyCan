// CornersView.swift
// Corners of a ride: a list by lean, and a map that zooms in on the chosen one.

import SwiftUI
import MapKit

struct CornersView: View {
    let ride: SessionSummary
    let corners: [Corner]
    @State private var chosen: Corner?
    @State private var camera: MapCameraPosition = .automatic
    @State private var side = 0                 // 0 all, −1 left, 1 right
    @State private var bySpeed = false

    private var shown: [Corner] {
        corners.filter { side == 0 || (side < 0) == $0.isLeft }
            .sorted { bySpeed ? $0.minSpeed > $1.minSpeed : abs($0.lean) > abs($1.lean) }
    }

    private func coords(_ r: ClosedRange<Int>) -> [CLLocationCoordinate2D] {
        ride.points[r].filter { $0.latitude != 0 }.map { .init(latitude: $0.latitude, longitude: $0.longitude) }
    }
    private func at(_ i: Int) -> CLLocationCoordinate2D { .init(latitude: ride.points[i].latitude, longitude: ride.points[i].longitude) }

    static func color(_ c: Corner) -> Color { c.isLeft ? .blue : .red }

    var body: some View {
        VStack(spacing: 0) {
            Map(position: $camera) {
                MapPolyline(coordinates: coords(0...ride.points.count - 1)).stroke(.gray.opacity(0.7), lineWidth: 3)
                ForEach(corners) { c in
                    MapPolyline(coordinates: coords(c.from...c.to)).stroke(Self.color(c).opacity(chosen == nil || chosen == c ? 1 : 0.35), lineWidth: chosen == c ? 8 : 4)
                }
                if let c = chosen {
                    Annotation("", coordinate: at(c.peak)) {
                        Text(verbatim: String(format: "%.0f°", abs(c.lean))).font(.headline).foregroundColor(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5).background(Self.color(c), in: Capsule())
                    }
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .frame(height: 300)

            HStack {
                Picker("Strona", selection: $side) {
                    Text("Wszystkie").tag(0); Text("Lewe").tag(-1); Text("Prawe").tag(1)
                }
                .pickerStyle(.segmented)
                Menu {
                    Picker("Sortuj", selection: $bySpeed) { Text("Największy przechył").tag(false); Text("Najszybsze").tag(true) }
                } label: { Image(systemName: "arrow.up.arrow.down.circle").font(.title3) }
            }
            .padding(12)

            ScrollViewReader { proxy in
                List(shown) { c in
                    Button { choose(c) } label: { row(c) }
                        .buttonStyle(.plain)
                        .listRowBackground(chosen == c ? Self.color(c).opacity(0.18) : nil)
                }
                .listStyle(.plain)
                .onChange(of: side) { if let f = shown.first { proxy.scrollTo(f.id, anchor: .top) } }
            }
        }
        .navigationTitle("Zakręty")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choose(_ c: Corner) {
        chosen = chosen == c ? nil : c
        withAnimation(.easeInOut(duration: 0.6)) {
            camera = chosen == nil ? .automatic : .camera(MapCamera(centerCoordinate: at(c.peak), distance: max(500, c.metres * 5)))
        }
    }

    private func row(_ c: Corner) -> some View {
        HStack(spacing: 14) {
            Image(systemName: c.isLeft ? "arrow.turn.up.left" : "arrow.turn.up.right")
                .font(.title3.bold()).foregroundColor(Self.color(c)).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: String(format: "%.0f°", abs(c.lean))).font(.system(.title3, design: .rounded).bold())
                Text(ride.points[c.peak].timestamp.formatted(date: .omitted, time: .standard)).font(.caption2).foregroundColor(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: "\(Int(c.entrySpeed)) → \(Int(c.minSpeed)) → \(Int(c.exitSpeed)) km/h").font(.subheadline.monospacedDigit())
                Text(String(format: String(localized: "%.0f m · %.0f s"), c.metres, c.seconds)).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4).contentShape(Rectangle())
    }
}

/// The entry in the ride view: how many corners, the deepest one each way.
struct CornersCard: View {
    let ride: SessionSummary
    @State private var corners: [Corner]?

    var body: some View {
        Group {
            if let c = corners, !c.isEmpty {
                NavigationLink { CornersView(ride: ride, corners: c) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill").font(.title2).foregroundColor(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Zakręty: \(c.count)").font(.headline)
                            Text("lewych \(c.filter(\.isLeft).count), prawych \(c.filter { !$0.isLeft }.count)").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        best(c.filter(\.isLeft), .blue)
                        best(c.filter { !$0.isLeft }, .red)
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                    }
                    .foregroundColor(.primary)
                    .padding(14)
                    .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .task(id: ride.id) {
            let p = ride.points
            corners = await Task.detached { Corner.find(p) }.value
        }
    }

    @ViewBuilder private func best(_ c: [Corner], _ color: Color) -> some View {
        if let m = c.map({ abs($0.lean) }).max() {
            Text(verbatim: String(format: "%.0f°", m)).font(.system(.title3, design: .rounded).bold()).foregroundColor(color)
        }
    }
}
