// LayoutEditorView.swift
// Putting "My dash" together: the real screen as a preview, tiles dragged on it with a finger,
// a palette of tiles below. Saved as you go — the display shows every change at once.

import SwiftUI

struct LayoutEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var layout = CustomLayout.load()
    @State private var selected: UUID?
    @State private var drag: (id: UUID, by: CGSize)?
    @State private var note = ""
    @State private var image: UIImage?
    var theme = DashTheme.red, dark = true, font = DashFont.rounded

    private static let screen = CGSize(width: 864, height: 320)
    private var chosen: DashTile? { layout.tiles.first { $0.id == selected } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                preview.padding(.horizontal, 10).padding(.top, 10)
                toolbar.padding(12)
                palette
            }
            .background(AppStyle.pageBackground)
            .navigationTitle("Moja deska")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BackButton { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Toggle("Pasek stanu u góry", isOn: $layout.header)
                        Button("Układ początkowy", systemImage: "arrow.counterclockwise") { layout = .standard; selected = nil }
                        Button("Wyczyść", systemImage: "trash", role: .destructive) { layout.tiles = []; selected = nil }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
        }
        .onAppear { draw() }
        .onChange(of: layout) { layout.save(); draw() }
    }

    // MARK: Preview

    private var preview: some View {
        GeometryReader { g in
            let size = CGSize(width: g.size.width, height: g.size.width * Self.screen.height / Self.screen.width)
            ZStack(alignment: .topLeading) {
                if let image { Image(uiImage: image).resizable().frame(width: size.width, height: size.height) }
                ForEach(layout.tiles) { t in handle(t, size) }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.4)))
            .contentShape(Rectangle())
            .onTapGesture { selected = nil }
        }
        .aspectRatio(Self.screen.width / Self.screen.height, contentMode: .fit)
    }

    private func handle(_ t: DashTile, _ size: CGSize) -> some View {
        let r = layout.rect(t, in: size), moving = drag?.id == t.id
        return RoundedRectangle(cornerRadius: 6)
            .fill(moving ? AppStyle.accent.opacity(0.35) : Color.white.opacity(0.001))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(selected == t.id || moving ? Color.white : Color.white.opacity(0.18), lineWidth: selected == t.id || moving ? 2 : 1))
            .overlay { if moving { Image(systemName: t.kind.icon).font(.title2).foregroundColor(.white) } }
            .frame(width: r.width - 3, height: r.height - 3)
            .offset(x: r.minX + 1.5 + (moving ? drag!.by.width : 0), y: r.minY + 1.5 + (moving ? drag!.by.height : 0))
            .zIndex(moving ? 1 : 0)
            .onTapGesture { selected = selected == t.id ? nil : t.id }
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { drag = (t.id, $0.translation); selected = t.id }
                    .onEnded { v in
                        let w = size.width / CGFloat(CustomLayout.cols), h = (size.height - (layout.header ? size.height / 10 : 0)) / CGFloat(CustomLayout.rows)
                        let x = t.x + Int((v.translation.width / w).rounded()), y = t.y + Int((v.translation.height / h).rounded())
                        withAnimation(.snappy) {
                            if !layout.move(t.id, toX: x, y: y), x != t.x || y != t.y { say(String(localized: "Tam się nie zmieści.")) }
                            drag = nil
                        }
                    })
            .accessibilityLabel(t.kind.title)
    }

    // MARK: Chosen tile

    @ViewBuilder private var toolbar: some View {
        if let t = chosen {
            HStack(spacing: 10) {
                Label(t.kind.title, systemImage: t.kind.icon).font(.headline)
                Spacer()
                ForEach(t.kind.sizes.count > 1 ? t.kind.sizes : [], id: \.self) { s in
                    Button { if !layout.resize(t.id, to: s) { say(String(localized: "Za mało miejsca na ten rozmiar.")) } } label: {
                        Text(verbatim: "\(s.w)×\(s.h)").font(.subheadline.bold().monospacedDigit())
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(t.size == s ? AppStyle.accent : AppStyle.inset, in: Capsule())
                            .foregroundColor(t.size == s ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
                Button(role: .destructive) { layout.tiles.removeAll { $0.id == t.id }; selected = nil } label: { Image(systemName: "trash").font(.title3) }
            }
            .frame(minHeight: 36)
        } else {
            Text(note.isEmpty ? String(localized: "Przeciągnij kafelek, żeby go przestawić. Dotknij, żeby zmienić rozmiar albo usunąć.") : note)
                .font(.subheadline).foregroundColor(note.isEmpty ? .secondary : .orange)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        }
    }

    // MARK: Palette

    private var palette: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                ForEach(DashTile.Kind.allCases, id: \.self) { k in
                    let used = layout.tiles.contains { $0.kind == k }
                    Button { add(k) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: k.icon).font(.title3).foregroundColor(used ? .secondary : AppStyle.accent)
                            Text(k.title).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                            if k.needsBoard { Text("płytka CAN").font(.system(size: 9)).foregroundColor(.secondary) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 74)
                        .background(AppStyle.cardBackground, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(alignment: .topTrailing) { if used { Image(systemName: "checkmark.circle.fill").font(.caption).foregroundColor(.green).padding(6) } }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
    }

    private func add(_ k: DashTile.Kind) {
        if let t = layout.tiles.first(where: { $0.kind == k }) { selected = t.id; return }       // already there — show which
        guard let t = layout.place(for: k) else { selected = nil; say(String(localized: "Brak miejsca — usuń albo zmniejsz któryś kafelek.")); return }
        layout.tiles.append(t); selected = t.id
    }

    private func say(_ t: String) {
        selected = nil; note = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if note == t { note = "" } }
    }

    /// The dash itself, with sample values so every tile has something to show.
    private func draw() {
        let r = FrameRenderer.sample(.custom)
        r.customLayout = layout; r.theme = theme; r.isDarkMode = dark; r.dashFont = font
        image = r.renderImage(scale: 2)
    }
}

extension FrameRenderer {
    /// A renderer filled with believable values, for previews in the app.
    static func sample(_ screen: DashboardScreen) -> FrameRenderer {
        let r = FrameRenderer(width: 864, height: 320)
        r.activeScreen = screen.rawValue
        r.speedKmh = 87; r.maxSpeedKmh = 132; r.avgSpeedKmh = 64; r.leanAngleDeg = -18; r.maxLeanLeft = 42; r.maxLeanRight = 39
        r.gForce = 0.4; r.maxGforce = 1.1; r.headingDeg = 52; r.altitudeM = 320; r.temperatureC = 18; r.gpsAccuracy = 5
        r.tripDistKm = 42.5; r.sessionSec = 3612; r.sunsetString = "20:41"
        r.npTitle = "Neon Highway"; r.npArtist = "Demo Artist"; r.npDuration = 240; r.npElapsed = 96; r.npIsPlaying = true
        var b = BikeTelemetry()
        b.rpm = 5400; b.gear = 4; b.engineFresh = true; b.leanFresh = true; b.busFps = 1970; b.fwVersion = 12
        b.ext = true; b.envFresh = true; b.modeFresh = true; b.tcFresh = true; b.dampFresh = true
        b.rideModeRaw = 2; b.tcLevel = 3; b.dampMode = 1; b.odometerKm = 23_418; b.coolantRaw = 189; b.airRaw = 51; b.throttle10 = 235; b.throttleRaw = 58
        r.bike = b; r.leanSource = .bike
        r.tyres = TyreSnapshot(front: .init(bar: 2.5, tempC: 31, isLow: false, isStale: false), rear: .init(bar: 2.9, tempC: 34, isLow: false, isStale: false))
        return r
    }
}

/// Round swatches of the colour themes.
struct ThemePicker: View {
    @Binding var theme: DashTheme
    var body: some View {
        HStack(spacing: 12) {
            ForEach(DashTheme.allCases, id: \.self) { t in
                Button { theme = t } label: {
                    Circle().fill(t == .mono ? AnyShapeStyle(LinearGradient(colors: [.white, .black], startPoint: .topLeading, endPoint: .bottomTrailing))
                                             : AnyShapeStyle(Color(t.colors(dark: true).accent)))
                        .frame(width: 30, height: 30)
                        .overlay(Circle().stroke(Color.primary, lineWidth: theme == t ? 3 : 0).padding(-4))
                        .overlay(Circle().stroke(Color.gray.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.title)
            }
        }
        .padding(4)
    }
}
